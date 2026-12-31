#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <string>
#include <vector>

#include "desktop_shell.h"
#include "flutter_window.h"
#include "utils.h"

namespace {

// Starumi: true when the app is open already. That copy comes to the front
// then, unless Windows only wanted this one to wait in the background.
bool IsOpenAlready(bool in_background, const std::string& file) {
  // Windows lets go of it when the app ends.
  HANDLE only = ::CreateMutexW(nullptr, TRUE, L"Local\\app.starumi.player");
  if (!only || ::GetLastError() != ERROR_ALREADY_EXISTS) return false;
  HWND window = nullptr;
  for (int i = 0; i < 50 && !window; i++) {
    // The other one may be on its way out, or not have a window yet.
    const DWORD wait = ::WaitForSingleObject(only, 100);
    if (wait == WAIT_OBJECT_0 || wait == WAIT_ABANDONED) return false;
    window = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Starumi");
  }
  if (window && !in_background) {
    DWORD process = 0;
    ::GetWindowThreadProcessId(window, &process);
    ::AllowSetForegroundWindow(process);
    if (!file.empty()) {
      COPYDATASTRUCT data = {};
      data.dwData = DesktopShell::kFile;
      data.cbData = static_cast<DWORD>(file.size());
      data.lpData = const_cast<char*>(file.data());
      DWORD_PTR answer = 0;
      ::SendMessageTimeoutW(window, WM_COPYDATA, 0,
                            reinterpret_cast<LPARAM>(&data), SMTO_ABORTIFHUNG,
                            3000, &answer);
    }
    ::PostMessageW(window, DesktopShell::OpenMessage(), 0, 0);
  }
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const bool in_background =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--background") != command_line_arguments.end();
  // What Windows opens the app with after a double click.
  std::string file;
  for (const std::string& argument : command_line_arguments) {
    if (!argument.empty() && argument[0] != '-') file = argument;
  }
  if (IsOpenAlready(in_background, file)) {
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, in_background, file);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Starumi", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
