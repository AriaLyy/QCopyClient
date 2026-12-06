import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  /// The app is resident — ✕ hides the window (window_manager's preventClose),
  /// quitting is an explicit act (tray menu 退出 / the 「关闭时最小化到托盘」
  /// switch turned off, which exits from Dart).
  ///
  /// Returning true here used to kill the resident behaviour outright: AppKit
  /// evaluates the "last window is gone" condition when the hidden window is
  /// ordered out as well, so a plain ✕ terminated the process and no menu-bar
  /// item survived to bring it back.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// 登录项静默启动 (2026-12): a LaunchAgent launch arrives with
  /// `--autostart` (the plist is written by Dart, see
  /// platform/desktop/login_launch.dart). The main window is already on
  /// screen here — Visible At Launch in the storyboard — so it is ordered out
  /// and the app runs as tray-resident (no Dock icon): the menu-bar item is
  /// the only entry, exactly like the state after ✕. Only a flagged launch
  /// gets past the guard; a manual launch is untouched.
  ///
  /// No `super` call, like the overrides above: FlutterAppDelegate did not
  /// implement this selector in the engine's main branch when this was
  /// written (2026-12).
  ///
  /// UNVERIFIED-ON-MACOS: authored on a Windows host, never compiled or run
  /// there. The manual checklist is in apps/qcopy_app/README.md
  /// (「macOS 待真机验证（登录项静默启动，2026-12）」).
  private static let autostartSwitch = "--autostart"
  private var startsHidden = false

  override func applicationDidFinishLaunching(_ notification: Notification) {
    guard ProcessInfo.processInfo.arguments.contains(Self.autostartSwitch) else { return }
    startsHidden = true
    NSApp.setActivationPolicy(.accessory)
    for window in NSApp.windows where window.level == .normal {
      window.orderOut(nil)
    }
  }

  /// Dock click / reopen brings the hidden window back.
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    // An explicit reopen IS the user summoning: it ends a silent login start.
    startsHidden = false
    showHiddenWindows(sender)
    return true
  }

  /// Same recovery from the activation path: clicking the Dock icon or ⌘-Tab
  /// back to a resident app that has nothing on screen must not leave the
  /// user staring at an empty menu bar.
  ///
  /// Not while a silent login start is still silent: launchd starting the app
  /// can activate it, and that must not put the window back on screen.
  override func applicationDidBecomeActive(_ notification: Notification) {
    guard !startsHidden, let sender = notification.object as? NSApplication else { return }
    showHiddenWindows(sender)
  }

  /// Orders the app's own hidden window(s) back on screen when nothing of
  /// ours is visible.
  ///
  /// The filter is the window LEVEL, and that detail is load-bearing: while
  /// ordered out, the Flutter window reports `canBecomeMain == false` (so a
  /// main-capability filter matches nothing), and `NSApp.windows` also holds
  /// the status item's own `NSStatusBarWindow`, which is always visible — so
  /// a "does any window exist" guard never trips. `.normal` is exactly
  /// "windows the user thinks of as the app", and keeps the menu-bar item out.
  ///
  /// Restoring `.regular` here (not on every activation) is deliberate: the
  /// tray-resident state runs as `.accessory` (no Dock icon — 2026-10), and
  /// the ⌘K strip focusing while the main window is hidden must NOT bring the
  /// Dock icon back. Only a real window reveal does.
  ///
  /// Idempotent: with the window on screen there are no candidates and this
  /// does nothing.
  private func showHiddenWindows(_ sender: NSApplication) {
    let candidates = sender.windows.filter {
      !$0.isVisible && $0.level == .normal
    }
    if candidates.isEmpty { return }
    sender.setActivationPolicy(.regular)
    for window in candidates {
      window.makeKeyAndOrderFront(sender)
    }
    sender.activate(ignoringOtherApps: true)
  }
}
