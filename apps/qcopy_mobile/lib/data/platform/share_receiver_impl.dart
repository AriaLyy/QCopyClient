/// Android share-entry adapter — receive_sharing_intent (T-29, US-T03 AC1).
///
/// Implements the [ShareReceiver] domain seam: while the app runs, share
/// intents stream through [shared]; a share that cold-started the app is
/// drained exactly once via [consumeColdStart] (initial media + reset).
///
/// receive_sharing_intent 1.8.x delivers every share type through ONE media
/// surface ([ReceiveSharingIntent.getMediaStream] /
/// [ReceiveSharingIntent.getInitialMedia]) as [SharedMediaFile] entries where
/// `type` discriminates the shape and, for text, `path` carries the shared
/// string itself. This adapter maps that flat model onto the sealed domain
/// shapes (SharedText / SharedImage / SharedFiles):
///   * a single text entry        → SharedText(path)
///   * a single image entry       → SharedImage(uri, bytes read from the
///                                  plugin's temp-cache copy)
///   * anything else / multi-item → SharedFiles (paths; bytes resolved by the
///                                  send pipeline when each file is sent)
///
/// iOS: the seam is reserved for the next iteration (consensus §1) — only
/// this Android implementation exists.
///
/// Testability: the plugin singleton is replaceable through the package's own
/// `ReceiveSharingIntent.setMockValues` hook, and the image-byte reader is
/// injected so tests run without file IO.
library;

import 'dart:async';
import 'dart:io';

import 'package:qcopy_mobile/domain/seams/share_receiver.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

/// Reads the bytes behind a shared file path (dart:io in production).
typedef SharedBytesReader = Future<List<int>> Function(String path);

/// Android [ShareReceiver] implementation over receive_sharing_intent.
class ShareReceiverImpl implements ShareReceiver {
  /// Creates the receiver.
  ///
  /// [plugin] defaults to the package singleton; tests replace it via
  /// `ReceiveSharingIntent.setMockValues` before constructing. [readBytes]
  /// loads image content for [SharedImage] and defaults to `File.readAsBytes`.
  ShareReceiverImpl({
    ReceiveSharingIntent? plugin,
    SharedBytesReader? readBytes,
  })  : _plugin = plugin ?? ReceiveSharingIntent.instance,
        _readBytes = readBytes ?? _defaultReadBytes;

  final ReceiveSharingIntent _plugin;
  final SharedBytesReader _readBytes;

  /// Foreground share stream, cached so every subscriber taps one chain.
  late final Stream<SharedContent> _sharedStream = _plugin
      .getMediaStream()
      .where((batch) => batch.isNotEmpty)
      .asyncMap(_mapBatch)
      .expand((items) => items);

  @override
  Stream<SharedContent> get shared => _sharedStream;

  @override
  Future<List<SharedContent>> consumeColdStart() async {
    final initial = await _plugin.getInitialMedia();
    final mapped = await _mapBatch(initial);
    // Drain the platform buffer so the same share is never handled twice.
    await _plugin.reset();
    return mapped;
  }

  // -- Mapping ---------------------------------------------------------------

  /// Maps one platform share batch to 0..1 domain payloads.
  Future<List<SharedContent>> _mapBatch(List<SharedMediaFile> batch) async {
    final usable = batch.where((f) => f.path.isNotEmpty).toList();
    if (usable.isEmpty) return const <SharedContent>[];

    if (usable.length == 1) {
      final file = usable.single;
      switch (file.type) {
        case SharedMediaType.text:
          return [SharedText(file.path)];
        case SharedMediaType.image:
          return [
            SharedImage(uri: file.path, bytes: await _readBytes(file.path)),
          ];
        case SharedMediaType.video:
        case SharedMediaType.file:
        case SharedMediaType.url:
          return [_filesBatch(usable)];
      }
    }
    return [_filesBatch(usable)];
  }

  SharedFiles _filesBatch(List<SharedMediaFile> files) {
    return SharedFiles([
      for (final f in files) SharedFileRef(uri: f.path, name: _basename(f.path)),
    ]);
  }

  static String _basename(String path) {
    final slash = path.lastIndexOf('/');
    if (slash < 0) return path;
    return path.substring(slash + 1);
  }

  static Future<List<int>> _defaultReadBytes(String path) async {
    try {
      return File(path).readAsBytes();
    } on Object {
      // Unreadable media (evicted temp cache, revoked content URI): surface
      // the share with empty bytes; the send pipeline's empty-bytes
      // validation then produces a visible failure instead of silently
      // dropping the user's share.
      return const <int>[];
    }
  }
}
