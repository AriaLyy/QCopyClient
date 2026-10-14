import Cocoa
import FlutterMacOS

// UNVERIFIED-ON-MACOS: the MacosPasteboardChannel registration below was
// authored on a Windows host; compile + run the manual checklist in
// apps/qcopy_app/README.md on a real macOS host before trusting it.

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
    MacosPasteboardChannel.register(with: flutterViewController.binaryMessenger)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
