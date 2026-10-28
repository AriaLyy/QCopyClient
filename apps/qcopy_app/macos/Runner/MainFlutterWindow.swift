import Cocoa
import FlutterMacOS

// Compiles on macOS (the original authoring happened on a Windows host, where
// `flutter build macos` never ran). The runtime manual checklist in
// apps/qcopy_app/README.md still applies before trusting the bridge.

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // T-17: native NSPasteboard bridge (changeCount / text / image / files).
    // Dart counterpart: lib/platform/desktop/macos_pasteboard_backend.dart
    // (`com.qcopy.desktop/pasteboard`). Must be registered before/alongside
    // the generated plugins; it only touches this view controller's messenger.
    MacosPasteboardChannel.register(with: flutterViewController.engine.binaryMessenger)
    // ⌘K strip summon fallback: NSEvent global monitor for when the Carbon
    // hotkey path goes silent outside the app (see MacosGlobalHotkeyChannel).
    MacosGlobalHotkeyChannel.register(with: flutterViewController.engine.binaryMessenger)
    // 选中即自动填充: remembers the frontmost app at summon time and pastes
    // the picked clip back into it (see MacosAutoPasteChannel).
    MacosAutoPasteChannel.register(with: flutterViewController.engine.binaryMessenger)
    // 常驻的 Dock 图标开关: windows all hidden → .accessory (no Dock icon),
    // a real window reveal → .regular (see MacosDockChannel).
    MacosDockChannel.register(with: flutterViewController.engine.binaryMessenger)
    // ⌘K 条的原子隐藏：记快照 + orderOut 在主线程一次完成，主窗可见时
    // 不闪主页 (see MacosStripChannel).
    MacosStripChannel.register(with: flutterViewController.engine.binaryMessenger, window: self)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Paste 版式 (2026-10): the ⌘K strip re-frames this window with a
    // transparent background (window_manager.setBackgroundColor(.clear) from
    // Dart, see PanelWindowSession). An opaque NSWindow would paint black
    // behind the Flutter surface — every other surface paints its own opaque
    // Scaffold over the whole window, so nothing else sees the difference.
    self.isOpaque = false
    self.backgroundColor = NSColor.clear

    super.awakeFromNib()
  }
}
