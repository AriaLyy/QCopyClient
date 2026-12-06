#include "flutter_window.h"

#include <algorithm>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

// The switch the login auto-start entry (registry Run key) puts on the
// command line. Its Dart twin is kAutostartLaunchSwitch in
// lib/platform/desktop/login_launch.dart. The two must match verbatim, as
// must macos/Runner/AppDelegate.swift.
constexpr char kAutostartSwitch[] = "--autostart";

bool HasAutostartSwitch(const std::vector<std::string>& arguments) {
  return std::find(arguments.begin(), arguments.end(), kAutostartSwitch) !=
         arguments.end();
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // The window opens hidden (Win32Window::Create omits WS_VISIBLE) and this
  // first-frame callback is the only thing that reveals it at boot. A login
  // auto-start launch (`--autostart`) skips the reveal: QCopy is tray
  // resident, so it starts silently in the background and the window comes up
  // only when the user summons it from the tray or a hotkey (2026-12 report:
  // "the app pops its window on every boot").
  //
  // NOTE: keep this file pure ASCII. MSVC reads a BOM-less source in the
  // host code page and turns a byte it cannot represent into C4819, which is
  // an error under /WX.
  const bool start_hidden =
      HasAutostartSwitch(project_.dart_entrypoint_arguments());
  flutter_controller_->engine()->SetNextFrameCallback([this, start_hidden]() {
    if (!start_hidden) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
