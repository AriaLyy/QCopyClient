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

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
