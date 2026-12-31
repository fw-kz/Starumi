#ifndef RUNNER_DESKTOP_SHELL_H_
#define RUNNER_DESKTOP_SHELL_H_

#include <flutter/encodable_value.h>
#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>
#include <string>

// Starumi: what the window does that Windows has no switch for. It fills the
// whole screen, waits as an icon beside the clock, and opens with Windows. See
// lib/services/platform/app_window.dart.
class DesktopShell {
 public:
  // |file| is one that the app was opened with, or empty.
  DesktopShell(HWND window, flutter::FlutterEngine* engine, bool in_background,
               std::string file);
  ~DesktopShell();

  // Looks at each message before the plugins do. Without a result they get it.
  std::optional<LRESULT> HandleMessage(UINT message, WPARAM wparam,
                                       LPARAM lparam);

  // The app was started by Windows and is to wait beside the clock.
  bool waits() const { return waits_; }

  // What a second copy of the app sends to the first one instead of opening.
  static UINT OpenMessage();

  // How such a copy passes on the file it was opened with, in WM_COPYDATA.
  static constexpr ULONG_PTR kFile = 0x57A2;

 private:
  void SetFullscreen(bool fullscreen);
  void FillScreen();
  void Open();
  void Hide();
  void Quit();
  void UpdateIcon();
  void ShowMenu();
  void Tell(const char* what);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  bool fullscreen_ = false;
  LONG_PTR style_before_ = 0;
  WINDOWPLACEMENT placement_before_ = {};

  bool waits_ = false;
  bool hidden_ = false;
  bool open_maximised_ = false;
  bool close_to_tray_ = false;
  bool has_icon_ = false;
  bool quitting_ = false;
  // In UTF-8, until the app asks for it.
  std::string file_;
  UINT taskbar_created_;
};

#endif  // RUNNER_DESKTOP_SHELL_H_
