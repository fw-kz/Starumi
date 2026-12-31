#include "desktop_shell.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shobjidl.h>

#include <string>
#include <utility>

#include "resource.h"

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr UINT kIconMessage = WM_APP + 71;
constexpr UINT kIcon = 1;
constexpr UINT kOpen = 1;
constexpr UINT kQuit = 2;
constexpr wchar_t kRun[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kName[] = L"Starumi";
constexpr wchar_t kInBackground[] = L" --background";

NOTIFYICONDATAW Icon(HWND window) {
  NOTIFYICONDATAW icon = {};
  icon.cbSize = sizeof(icon);
  icon.hWnd = window;
  icon.uID = kIcon;
  return icon;
}

// What Windows runs when someone signs in, or nothing.
std::wstring OpenedAtLaunch() {
  wchar_t value[1024];
  DWORD size = sizeof(value);
  if (::RegGetValueW(HKEY_CURRENT_USER, kRun, kName, RRF_RT_REG_SZ, nullptr,
                     value, &size) != ERROR_SUCCESS) {
    return L"";
  }
  return value;
}

bool SetOpenedAtLaunch(bool open, bool in_background) {
  if (!open) {
    const LSTATUS result =
        ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRun, kName);
    return result == ERROR_SUCCESS || result == ERROR_FILE_NOT_FOUND;
  }
  wchar_t path[MAX_PATH * 2];
  const DWORD length = ::GetModuleFileNameW(nullptr, path, MAX_PATH * 2);
  if (length == 0 || length >= MAX_PATH * 2) return false;
  std::wstring value = L"\"" + std::wstring(path) + L"\"";
  if (in_background) value += kInBackground;
  return ::RegSetKeyValueW(
             HKEY_CURRENT_USER, kRun, kName, REG_SZ, value.c_str(),
             static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t))) ==
         ERROR_SUCCESS;
}

// Tells the taskbar that it has nothing to do on top of this window.
void MarkFullscreen(HWND window, bool fullscreen) {
  ITaskbarList2* taskbar = nullptr;
  if (SUCCEEDED(::CoCreateInstance(CLSID_TaskbarList, nullptr,
                                   CLSCTX_INPROC_SERVER,
                                   IID_PPV_ARGS(&taskbar)))) {
    if (SUCCEEDED(taskbar->HrInit())) {
      taskbar->MarkFullscreenWindow(window, fullscreen);
    }
    taskbar->Release();
  }
}

bool Flag(const EncodableValue* arguments, const char* name) {
  const auto* map = arguments ? std::get_if<EncodableMap>(arguments) : nullptr;
  if (!map) return false;
  const auto found = map->find(EncodableValue(name));
  if (found == map->end()) return false;
  const auto* value = std::get_if<bool>(&found->second);
  return value && *value;
}

}  // namespace

UINT DesktopShell::OpenMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"StarumiOpen");
  return message;
}

DesktopShell::DesktopShell(HWND window, flutter::FlutterEngine* engine,
                           bool in_background, std::string file)
    : window_(window),
      waits_(in_background),
      file_(std::move(file)),
      taskbar_created_(::RegisterWindowMessageW(L"TaskbarCreated")) {
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      engine->messenger(), "starumi/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const std::string& name = call.method_name();
    const EncodableValue* arguments = call.arguments();
    if (name == "setFullscreen") {
      SetFullscreen(Flag(arguments, "on"));
      result->Success();
    } else if (name == "waits") {
      open_maximised_ = Flag(arguments, "maximised");
      result->Success(EncodableValue(waits_));
    } else if (name == "setCloseToTray") {
      close_to_tray_ = Flag(arguments, "on");
      UpdateIcon();
      result->Success();
    } else if (name == "openedAtLaunch") {
      const std::wstring value = OpenedAtLaunch();
      EncodableMap answer;
      answer[EncodableValue("on")] = EncodableValue(!value.empty());
      answer[EncodableValue("inBackground")] =
          EncodableValue(value.find(kInBackground) != std::wstring::npos);
      result->Success(EncodableValue(answer));
    } else if (name == "setOpenedAtLaunch") {
      result->Success(EncodableValue(SetOpenedAtLaunch(
          Flag(arguments, "on"), Flag(arguments, "inBackground"))));
    } else if (name == "takeFile") {
      result->Success(file_.empty() ? EncodableValue()
                                    : EncodableValue(file_));
      file_.clear();
    } else if (name == "quit") {
      result->Success();
      Quit();
    } else {
      result->NotImplemented();
    }
  });
  UpdateIcon();
}

DesktopShell::~DesktopShell() {
  if (has_icon_) {
    NOTIFYICONDATAW icon = Icon(window_);
    ::Shell_NotifyIconW(NIM_DELETE, &icon);
  }
}

void DesktopShell::Tell(const char* what) {
  channel_->InvokeMethod(what, nullptr);
}

std::optional<LRESULT> DesktopShell::HandleMessage(UINT message, WPARAM wparam,
                                                   LPARAM lparam) {
  if (message == OpenMessage()) {
    Open();
    return 0;
  }
  if (message == taskbar_created_) {
    // Explorer has started again and forgotten the icon.
    has_icon_ = false;
    UpdateIcon();
    return std::nullopt;
  }
  switch (message) {
    case kIconMessage:
      if (LOWORD(lparam) == WM_LBUTTONUP) Open();
      if (LOWORD(lparam) == WM_RBUTTONUP) ShowMenu();
      return 0;

    case WM_COPYDATA: {
      const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
      if (!data || data->dwData != kFile) break;
      // Any program can send this. It is only ever read as a small file.
      if (data->cbData > 0 && data->cbData < 32768 && data->lpData) {
        file_.assign(static_cast<const char*>(data->lpData), data->cbData);
        Tell("fileOpened");
      }
      return TRUE;
    }

    case WM_CLOSE:
      if (close_to_tray_ && !quitting_) {
        Hide();
        return 0;
      }
      break;

    // Windows shuts down, or an installer wants to replace the app.
    case WM_QUERYENDSESSION:
      return TRUE;
    case WM_ENDSESSION:
      if (wparam) Quit();
      return 0;

    // Without a frame, the whole window is there for the picture.
    case WM_NCCALCSIZE:
      if (fullscreen_) return 0;
      break;
    case WM_NCHITTEST:
      if (fullscreen_) return HTCLIENT;
      break;
    case WM_DISPLAYCHANGE:
      if (fullscreen_) FillScreen();
      break;
    case WM_DPICHANGED:
      if (fullscreen_) {
        FillScreen();
        // The size that Windows suggests is meant for a window.
        return 0;
      }
      break;
  }
  return std::nullopt;
}

void DesktopShell::SetFullscreen(bool fullscreen) {
  if (fullscreen == fullscreen_) return;
  if (fullscreen) {
    style_before_ = ::GetWindowLongPtrW(window_, GWL_STYLE);
    placement_before_ = {};
    placement_before_.length = sizeof(placement_before_);
    ::GetWindowPlacement(window_, &placement_before_);
    fullscreen_ = true;
    // A window that counts as maximised keeps the size of one.
    ::SetWindowLongPtrW(
        window_, GWL_STYLE,
        (style_before_ & ~(WS_OVERLAPPEDWINDOW | WS_MAXIMIZE)) | WS_POPUP);
    FillScreen();
    MarkFullscreen(window_, true);
    return;
  }
  fullscreen_ = false;
  MarkFullscreen(window_, false);
  LONG_PTR style = style_before_ & ~static_cast<LONG_PTR>(WS_MAXIMIZE);
  const bool visible = ::IsWindowVisible(window_) != FALSE;
  style = visible ? style | WS_VISIBLE : style & ~WS_VISIBLE;
  ::SetWindowLongPtrW(window_, GWL_STYLE, style);
  if (visible) {
    ::SetWindowPlacement(window_, &placement_before_);
  }
  ::SetWindowPos(window_, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                     SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

void DesktopShell::FillScreen() {
  MONITORINFO monitor = {};
  monitor.cbSize = sizeof(monitor);
  if (!::GetMonitorInfoW(::MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST),
                         &monitor)) {
    return;
  }
  const RECT& all = monitor.rcMonitor;
  ::SetWindowPos(window_, HWND_TOP, all.left, all.top, all.right - all.left,
                 all.bottom - all.top, SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
}

void DesktopShell::Open() {
  waits_ = false;
  hidden_ = false;
  if (::IsIconic(window_)) {
    ::ShowWindow(window_, SW_RESTORE);
  } else if (!::IsWindowVisible(window_)) {
    ::ShowWindow(window_, open_maximised_ ? SW_SHOWMAXIMIZED : SW_SHOW);
    Tell("shown");
  }
  open_maximised_ = false;
  ::SetForegroundWindow(window_);
  UpdateIcon();
}

void DesktopShell::Hide() {
  hidden_ = true;
  ::ShowWindow(window_, SW_HIDE);
  UpdateIcon();
  Tell("hidden");
}

void DesktopShell::Quit() {
  quitting_ = true;
  ::PostMessageW(window_, WM_CLOSE, 0, 0);
}

void DesktopShell::UpdateIcon() {
  // A window that nobody can see would otherwise be lost.
  const bool wanted = close_to_tray_ || waits_ || hidden_;
  if (wanted == has_icon_) return;
  NOTIFYICONDATAW icon = Icon(window_);
  if (wanted) {
    icon.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    icon.uCallbackMessage = kIconMessage;
    icon.hIcon = static_cast<HICON>(::LoadImageW(
        ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
        ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON),
        LR_SHARED));
    wcscpy_s(icon.szTip, kName);
    has_icon_ = ::Shell_NotifyIconW(NIM_ADD, &icon) != FALSE;
  } else {
    ::Shell_NotifyIconW(NIM_DELETE, &icon);
    has_icon_ = false;
  }
}

void DesktopShell::ShowMenu() {
  HMENU menu = ::CreatePopupMenu();
  if (!menu) return;
  ::AppendMenuW(menu, MF_STRING, kOpen, L"Open Starumi");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kQuit, L"Quit");
  ::SetMenuDefaultItem(menu, kOpen, FALSE);
  POINT at;
  ::GetCursorPos(&at);
  // Or the menu would stay when someone clicks elsewhere.
  ::SetForegroundWindow(window_);
  const UINT chosen = ::TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, at.x, at.y, 0,
      window_, nullptr);
  ::PostMessageW(window_, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  if (chosen == kOpen) Open();
  if (chosen == kQuit) Quit();
}
