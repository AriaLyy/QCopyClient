// Platform-agnostic clipboard contract (T-17 / D-F01 / US-T01).
//
// qcopy_sync depends on this abstract interface (DIP); each app injects a
// concrete platform implementation:
//   - macOS: NSPasteboard changeCount polling — see MacosClipboard.
//   - Windows: SetClipboardViewer (future).
//   - Mobile: system clipboard (future).
//
// The contract models the three clipboard payload shapes the sync core must
// handle: plain text, raw image bytes, and a file-path reference. The
// platform implementation decides which field is populated from the OS
// pasteboard.
//
// This file is pure Dart (zero host-framework dependency) so it can be shared
// across every platform and unit-tested without Flutter.
library;

/// Snapshot of the system clipboard at a single point in time.
///
/// Exactly one of [text], [imageBytes], or [filePath] is populated for a
/// non-empty clipboard. An [isEmpty] snapshot (all three null) may be
/// produced when the pasteboard holds an unsupported type.
class ClipboardSnapshot {
  /// Creates a clipboard snapshot.
  const ClipboardSnapshot({this.text, this.imageBytes, this.filePath});

  /// Plain-text content when the pasteboard holds a string.
  final String? text;

  /// Raw image bytes (e.g. TIFF/PNG decode) when the pasteboard holds image
  /// data.
  final List<int>? imageBytes;

  /// File-system path when the pasteboard holds a file URL reference.
  final String? filePath;

  /// Whether the snapshot carries no recognized content.
  bool get isEmpty =>
      text == null && imageBytes == null && filePath == null;

  /// Whether the snapshot carries plain text.
  bool get isText => text != null;

  /// Whether the snapshot carries raw image bytes.
  bool get isImage => imageBytes != null;

  /// Whether the snapshot carries a file-path reference.
  bool get isFile => filePath != null;

  @override
  String toString() {
    if (isText) return 'ClipboardSnapshot(text: ${text!.length} chars)';
    if (isImage) return 'ClipboardSnapshot(image: ${imageBytes!.length} bytes)';
    if (isFile) return 'ClipboardSnapshot(file: $filePath)';
    return 'ClipboardSnapshot(empty)';
  }
}

/// Contract for platform-injected clipboard access (DIP boundary).
///
/// Method-level responsibility split (ISP): reading, writing, and change
/// notification are independent operations so callers depend only on what
/// they use. The [ClipboardWatcher] uses [changeCount] + [read]; the
/// [BroadcastHandler] (T-18) uses [writeText].
///
/// Declared as a plain `abstract class` (not `abstract interface class`) so
/// that concrete platform implementations in the app package can `implement`
/// it across library boundaries.
abstract class ClipboardInterface {
  /// Returns the current clipboard content as a [ClipboardSnapshot].
  ///
  /// This is a synchronous read of what the OS pasteboard currently holds.
  /// For file references the snapshot carries the path only; the caller
  /// reads the file bytes lazily (streaming for large files).
  ClipboardSnapshot read();

  /// Writes [text] to the system clipboard, replacing any prior content.
  void writeText(String text);

  /// Emits the new NSPasteboard changeCount value each time the system
  /// clipboard changes. The stream is single-subscription by convention.
  ///
  /// Implementations poll the OS change-count token and emit only on actual
  /// increments, so the watcher is not woken for spurious reads.
  Stream<int> get changeCount;
}
