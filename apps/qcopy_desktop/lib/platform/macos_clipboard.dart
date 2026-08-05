/// macOS clipboard platform stub (T-16 scaffold).
///
/// This is a COMPILE-ONLY placeholder injected via [clipboardProvider] so the
/// DI graph is complete. The real implementation — NSPasteboard changeCount
/// polling, read/write text/image/file, change notifications — lands in T-17
/// (D-F01 / US-T01).
///
/// All methods throw [UnimplementedError] until T-17 replaces this class with
/// a full `MacosClipboard implements ClipboardInterface`.
library;

/// Stub macOS clipboard adapter.
///
/// TODO(T-17): implement ClipboardInterface (qcopy_sync platform interface)
/// once it is added. Replace every method with NSPasteboard-backed logic.
class MacosClipboard {
  /// Constructs the stub. Production code never calls methods before T-17
  /// wires the real implementation.
  const MacosClipboard();

  /// Reads the current plain-text content of the pasteboard.
  ///
  /// TODO(T-17): wrap NSPasteboard stringForType:.
  Future<String?> readText() {
    throw UnimplementedError('MacosClipboard.readText — implement in T-17');
  }

  /// Writes [text] to the pasteboard.
  ///
  /// TODO(T-17): wrap NSPasteboard clearContents + setString:forType:.
  Future<void> writeText(String text) {
    throw UnimplementedError('MacosClipboard.writeText — implement in T-17');
  }
}
