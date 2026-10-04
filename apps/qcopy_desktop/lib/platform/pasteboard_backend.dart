// Platform pasteboard access seam for macOS NSPasteboard (T-17 / D-F01).
//
// This is the DIP boundary between [PollingClipboard]'s polling/stream logic
// and the raw platform-channel calls. In production [MethodChannelPasteboardBackend]
// talks to native Swift code that wraps NSPasteboard; in tests an in-memory
// double is injected so the polling logic is exercised under FakeAsync
// without any platform channels.
//
// The backend is intentionally synchronous: NSPasteboard reads (changeCount,
// stringForType:, dataForType:) are synchronous on macOS, and the polling
// timer in [PollingClipboard] calls [changeCount] on every tick.

/// Contract for raw NSPasteboard access.
///
/// Each property is a snapshot read of the current pasteboard state. The
/// implementation must be cheap (no caching beyond what NSPasteboard itself
/// does) because [PollingClipboard] polls [changeCount] on every timer tick.
abstract class PasteboardBackend {
  /// The NSPasteboard changeCount, incremented by the OS on every write.
  ///
  /// This is the change-detection token: [PollingClipboard] polls it and emits
  /// on the [ClipboardInterface.changeCount] stream only when it increases.
  int get changeCount;

  /// Plain-text content, or null if the pasteboard holds no string.
  String? get text;

  /// Raw image bytes (TIFF/PNG), or null if the pasteboard holds no image.
  List<int>? get imageBytes;

  /// File path from a file-URL reference, or null if none.
  String? get filePath;

  /// Replaces the pasteboard contents with [value] as plain text.
  void writeText(String value);
}

/// MethodChannel-based production backend.
///
/// Talks to native Swift code registered on the `qcopy.io/clipboard` channel.
/// The native side wraps NSPasteboard.general for changeCount, read, and
/// write operations.
///
/// This class is intentionally thin — all polling/stream logic lives in
/// [PollingClipboard]. The channel methods are:
///   - `getChangeCount` → int
///   - `readText` → String?
///   - `readImageBytes` → Uint8List? (transmitted as a list)
///   - `readFilePath` → String?
///   - `writeText(String)` → void
class MethodChannelPasteboardBackend implements PasteboardBackend {
  /// Creates the production pasteboard backend.
  const MethodChannelPasteboardBackend();

  @override
  int get changeCount =>
      throw UnimplementedError('Wired by native MethodChannel (T-17 infra)');

  @override
  String? get text =>
      throw UnimplementedError('Wired by native MethodChannel (T-17 infra)');

  @override
  List<int>? get imageBytes =>
      throw UnimplementedError('Wired by native MethodChannel (T-17 infra)');

  @override
  String? get filePath =>
      throw UnimplementedError('Wired by native MethodChannel (T-17 infra)');

  @override
  void writeText(String value) =>
      throw UnimplementedError('Wired by native MethodChannel (T-17 infra)');
}
