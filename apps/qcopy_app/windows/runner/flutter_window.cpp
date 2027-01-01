#include "flutter_window.h"

#include <algorithm>
#include <cmath>
#include <dwmapi.h>
#include <optional>
#include <string>
#include <vector>

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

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

bool MapBoolArg(const flutter::MethodCall<flutter::EncodableValue>& call,
                const char* key,
                bool fallback) {
  if (call.arguments() == nullptr) {
    return fallback;
  }
  const auto* map =
      std::get_if<flutter::EncodableMap>(call.arguments());
  if (!map) {
    return fallback;
  }
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) {
    return fallback;
  }
  const auto val = std::get_if<bool>(&it->second);
  return val ? *val : fallback;
}

double MapDoubleArg(const flutter::MethodCall<flutter::EncodableValue>& call,
                    const char* key,
                    double fallback) {
  if (call.arguments() == nullptr) {
    return fallback;
  }
  const auto* map =
      std::get_if<flutter::EncodableMap>(call.arguments());
  if (!map) {
    return fallback;
  }
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) {
    return fallback;
  }
  if (const auto d = std::get_if<double>(&it->second)) {
    return *d;
  }
  if (const auto i = std::get_if<int32_t>(&it->second)) {
    return static_cast<double>(*i);
  }
  return fallback;
}

// Disables DWM window show/hide fade transitions on hwnd. On Windows 11 a plain
// ShowWindow(SW_HIDE) leaves the main window's ghost fading in place for
// ~150ms (2027-01-01 user report: "the main window flashes in the middle on
// history popup launch"). With transitions disabled, hide and show are truly
// immediate on the compositor.
void DisableDwmTransitions(HWND hwnd) {
  BOOL disabled = TRUE;
  DwmSetWindowAttribute(hwnd, DWMWA_TRANSITIONS_FORCEDISABLED, &disabled,
                        sizeof(disabled));
}

// One-shot hidden preparation of the bottom-strip frame. The whole sequence
// runs synchronously on the platform thread, so Dart cannot interleave a
// concurrent setAlwaysOnTop / push / focus call halfway through:
//   1. capture wasVisible + saved main bounds (rcNormalPosition when iconic,
//      never the -32000 icon coordinate);
//   2. hide atomically (DWM transitions disabled);
//   3. clear an iconic state OFF SCREEN (park at -32000,-32000 first, then
//      SW_SHOWNOACTIVATE + SW_HIDE, so even a transient show is on no monitor);
//   4. set HWND_TOPMOST and the primary work-area strip rect with
//      SWP_NOACTIVATE on every SetWindowPos call - a hidden window must NEVER
//      become foreground/active while it still has main-window bounds.
// Leaves the window HIDDEN, strip-sized, and still inactive.
flutter::EncodableValue PrepareStripFrame(HWND hwnd,
                                          double strip_h_logical) {
  const HMONITOR monitor = MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
  double dpi_scale = static_cast<double>(
                         FlutterDesktopGetDpiForMonitor(monitor)) /
                     96.0;
  if (dpi_scale <= 0.0) {
    dpi_scale = 1.0;
  }

  MONITORINFO mi{};
  mi.cbSize = sizeof(MONITORINFO);
  RECT work_area{0, 0, 1920, 1040};
  if (GetMonitorInfoW(monitor, &mi)) {
    work_area = mi.rcWork;
  }

  RECT main_rect{0, 0, 0, 0};
  WINDOWPLACEMENT wp{};
  wp.length = sizeof(WINDOWPLACEMENT);
  const bool got_wp = GetWindowPlacement(hwnd, &wp) != 0;
  const bool iconic =
      IsIconic(hwnd) != 0 || (got_wp && wp.showCmd == SW_SHOWMINIMIZED);
  if (iconic && got_wp) {
    main_rect = wp.rcNormalPosition;
  } else {
    GetWindowRect(hwnd, &main_rect);
  }

  const bool was_visible = IsWindowVisible(hwnd) != 0;
  ShowWindow(hwnd, SW_HIDE);

  if (iconic) {
    SetWindowPos(hwnd, nullptr, -32000, -32000, 0, 0,
                 SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOACTIVATE);
    ShowWindow(hwnd, SW_SHOWNOACTIVATE);
    ShowWindow(hwnd, SW_HIDE);
  }

  SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);

  const int sh_phys =
      static_cast<int>(std::lround(strip_h_logical * dpi_scale));
  const int sx = work_area.left;
  const int sy = work_area.bottom - sh_phys;
  const int sw = work_area.right - work_area.left;
  SetWindowPos(hwnd, nullptr, sx, sy, sw, sh_phys,
               SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOACTIVATE);

  flutter::EncodableMap out;
  out[flutter::EncodableValue("wasVisible")] =
      flutter::EncodableValue(was_visible);
  out[flutter::EncodableValue("x")] =
      flutter::EncodableValue(sx / dpi_scale);
  out[flutter::EncodableValue("y")] =
      flutter::EncodableValue(sy / dpi_scale);
  out[flutter::EncodableValue("width")] =
      flutter::EncodableValue(sw / dpi_scale);
  out[flutter::EncodableValue("height")] =
      flutter::EncodableValue(sh_phys / dpi_scale);
  out[flutter::EncodableValue("savedX")] =
      flutter::EncodableValue(main_rect.left / dpi_scale);
  out[flutter::EncodableValue("savedY")] =
      flutter::EncodableValue(main_rect.top / dpi_scale);
  out[flutter::EncodableValue("savedWidth")] =
      flutter::EncodableValue((main_rect.right - main_rect.left) / dpi_scale);
  out[flutter::EncodableValue("savedHeight")] =
      flutter::EncodableValue((main_rect.bottom - main_rect.top) / dpi_scale);
  return flutter::EncodableValue(out);
}

void HandleStripMethodCall(
    FlutterWindow* window,
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  const HWND hwnd = window->GetHandle();
  if (!hwnd) {
    result->Success(flutter::EncodableValue(false));
    return;
  }
  if (method == "hideAndSnapshot" || method == "clearMinimized") {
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
  if (method == "prepareStrip") {
    DisableDwmTransitions(hwnd);
    result->Success(PrepareStripFrame(
        hwnd, MapDoubleArg(call, "stripHeight", 320.0)));
    return;
  }
  if (method == "showStrip") {
    ShowWindow(hwnd, SW_SHOW);
    SetForegroundWindow(hwnd);
    result->Success(flutter::EncodableValue(true));
    return;
  }
  if (method == "setTopmost") {
    const bool topmost = MapBoolArg(call, "value", false);
    SetWindowPos(hwnd, topmost ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    result->Success(flutter::EncodableValue(true));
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

  // Strip summon / hide-to-tray must not linger as a DWM fade ghost.
  DisableDwmTransitions(GetHandle());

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
