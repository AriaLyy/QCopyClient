#include "flutter_window.h"

#include <algorithm>
#include <optional>
#include <string>
#include <vector>

#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

namespace {

// The switch the login auto-start entry (registry Run key) puts on the
// command line. Its Dart twin is kAutostartLaunchSwitch in
// lib/platform/desktop/login_launch.dart. The two must match verbatim, as
// must macos/Runner/AppDelegate.swift.
constexpr char kAutostartSwitch[] = "--autostart";

// The Windows arm of the strip summon seam. The Dart twin is StripWindow in
// lib/platform/desktop/strip_window.dart; macOS speaks the same channel from
// macos/Runner/MacosStripChannel.swift.
constexpr char kStripChannelName[] = "com.qcopy.desktop/strip";

bool HasAutostartSwitch(const std::vector<std::string>& arguments) {
  return std::find(arguments.begin(), arguments.end(), kAutostartSwitch) !=
         arguments.end();
}

// Hides the window and drops an iconified (minimized) state while invisible.
//
// SW_RESTORE / restore() would put the window ON SCREEN and steal focus to
// un-minimize it, which the summon must never do (the anti-flash rule:
// between the atomic hide and the strip reveal nothing may paint the main
// window). The working invisible sequence is ShowWindow(SW_SHOWNOACTIVATE)
// followed by ShowWindow(SW_HIDE): the first restores the window (clearing
// WS_MINIMIZE, keeping rcNormal - the real last main-window geometry) with
// no activation, the second returns it to hidden before anything can paint.
// Probed directly on Win32 (2026-12): SetWindowPlacement with showCmd SW_HIDE
// does NOT clear the iconic state on a hidden minimized window (showCmd
// reads back SW_SHOWMINIMIZED and a later SW_SHOW lands at the -32000 icon
// position), while this sequence leaves hidden + not iconic + rcNormal
// intact, so a later getBounds answers the true geometry and a later show()
// is a plain SW_SHOW at the freshly set bounds.
void HideAndClearIconic(HWND hwnd) {
  WINDOWPLACEMENT placement;
  placement.length = sizeof(WINDOWPLACEMENT);
  if (!GetWindowPlacement(hwnd, &placement)) {
    ShowWindow(hwnd, SW_HIDE);
    return;
  }
  if (placement.showCmd == SW_SHOWMINIMIZED) {
    ShowWindow(hwnd, SW_SHOWNOACTIVATE);
    ShowWindow(hwnd, SW_HIDE);
    return;
  }
  ShowWindow(hwnd, SW_HIDE);
}

// Handles the two methods the Dart seam calls:
//
//   hideAndSnapshot -> {wasVisible: bool}; hides the window atomically (and
//     clears a minimized state while hidden, so the strip summon of a
//     minimized main window cannot pop the window back at its old centered
//     placement - 2026-12 report "the hotkey summon opens a centered
//     window").
//   clearMinimized -> drops the minimized state while staying hidden; called
//     after the atomic hide, before any geometry is applied.
void HandleStripMethodCall(
    FlutterWindow* window,
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "hideAndSnapshot" || method == "clearMinimized") {
    const HWND hwnd = window->GetHandle();
    if (!hwnd) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    const bool was_visible = IsWindowVisible(hwnd) != 0;
    HideAndClearIconic(hwnd);
    if (method == "hideAndSnapshot") {
      flutter::EncodableMap snapshot;
      snapshot[flutter::EncodableValue("wasVisible")] =
          flutter::EncodableValue(was_visible);
      result->Success(flutter::EncodableValue(snapshot));
    } else {
      result->Success(flutter::EncodableValue(true));
    }
    return;
  }
  result->NotImplemented();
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

  // The Windows arm of the strip summon seam (see HandleStripMethodCall).
  // Registered while hidden at boot - every summon speaks through it.
  strip_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), kStripChannelName,
          &flutter::StandardMethodCodec::GetInstance());
  strip_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HandleStripMethodCall(this, call, std::move(result));
      });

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
  if (strip_channel_) {
    strip_channel_->SetMethodCallHandler(nullptr);
    strip_channel_ = nullptr;
  }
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
