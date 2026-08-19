/// Mobile-only share-entry seam (tech design §3, DIP boundary).
///
/// Models the Android "share to QCopy" flow: while the app runs, incoming
/// shares stream through [shared]; when the app is cold-started by a share
/// intent, [consumeColdStart] drains the pending media exactly once.
///
/// The concrete Android implementation (receive_sharing_intent, T-29) and the
/// iOS reservation (next iteration) both live behind this abstraction — the
/// send pipeline depends only on the contract.
///
/// This file is pure Dart (zero Flutter dependency).
library;

/// A single file reference delivered by the system share sheet.
class SharedFileRef {
  /// Creates a file reference.
  const SharedFileRef({required this.uri, this.name});

  /// Content URI as handed over by the platform share sheet.
  final String uri;

  /// Display name when the platform provides one, else null.
  final String? name;
}

/// Content shapes arriving from the share sheet (sealed, ISP: callers switch
/// exhaustively and new shapes cannot leak past the compiler).
sealed class SharedContent {
  /// Creates a shared-content payload.
  const SharedContent();
}

/// Plain-text share (`text/plain`).
class SharedText extends SharedContent {
  /// Creates a text share.
  const SharedText(this.text);

  /// The shared text.
  final String text;
}

/// Image share (`image/*`).
class SharedImage extends SharedContent {
  /// Creates an image share.
  const SharedImage({required this.uri, required this.bytes});

  /// Content URI of the image.
  final String uri;

  /// Decoded image bytes.
  final List<int> bytes;
}

/// Multi-file share (`application/*`, `*/*`).
class SharedFiles extends SharedContent {
  /// Creates a files share.
  const SharedFiles(this.files);

  /// The shared files.
  final List<SharedFileRef> files;
}

/// Contract for the platform share receiver (DIP seam).
abstract class ShareReceiver {
  /// Foreground stream of shares while the app is alive.
  Stream<SharedContent> get shared;

  /// Drains the one-shot share payload that cold-started the app.
  Future<List<SharedContent>> consumeColdStart();
}
