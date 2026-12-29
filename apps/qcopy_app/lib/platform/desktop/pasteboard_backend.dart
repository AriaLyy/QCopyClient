// Platform pasteboard access seam (T-17 / D-F01).
//
// This is the DIP boundary between [PollingClipboard]'s polling/stream logic
// and the raw OS clipboard calls. Production backends talk to the OS directly
// through FFI — [DarwinPasteboardBackend] messages NSPasteboard on macOS,
// [WinPasteboardBackend] calls user32 on Windows — and tests inject an
// in-memory double so the polling logic is exercised under FakeAsync without
// any platform binding.
//
// FFI rather than a MethodChannel is a contract requirement, not a preference:
// the backend is intentionally synchronous (NSPasteboard reads — changeCount,
// stringForType:, dataForType: — are synchronous, and the [PollingClipboard]
// timer calls [changeCount] on every tick), and a channel round-trip is
// asynchronous, so a channel backend cannot implement this interface without
// changing the kernel [ClipboardInterface].
//
// The Windows host has no NSPasteboard and vice versa: a backend resolves its
// native symbols lazily, so only the arm the DI layer selects is ever loaded.

/// Contract for raw OS pasteboard access.
///
/// Each property is a snapshot read of the current pasteboard state. The
/// implementation must be cheap (no caching beyond what the OS pasteboard
/// itself does) because [PollingClipboard] polls [changeCount] on every timer
/// tick.
abstract class PasteboardBackend {
  /// The OS pasteboard change token, incremented on every write.
  ///
  /// This is the change-detection token: [PollingClipboard] polls it and emits
  /// on the [ClipboardInterface.changeCount] stream only when it increases.
  int get changeCount;

  /// Plain-text content, or null if the pasteboard holds no string.
  String? get text;

  /// Raw image bytes (PNG), or null if the pasteboard holds no image.
  List<int>? get imageBytes;

  /// File path from a file-URL reference, or null if none.
  String? get filePath;

  /// Replaces the pasteboard contents with [value] as plain text.
  void writeText(String value);

  /// Replaces the pasteboard contents with [image] (encoded image bytes —
  /// PNG preferred; the Windows arm decodes by content, so JPEG/WebP/GIF
  /// cache blobs work too).
  ///
  /// Returns whether the write landed. The default answer is false — "this
  /// host has no image write arm" — so callers degrade to an explicit
  /// unsupported toast instead of guessing. [WinPasteboardBackend] overrides
  /// with CF_DIB + registered-PNG; macOS writes images through the AutoPaste
  /// channel arm (`writeImage`) rather than this seam.
  bool writeImage(List<int> image) => false;
}
