// Desktop clipboard-watcher orchestration service (T-17 / D-F01 / US-T01).
//
// This is the D-F01 resident service described in tech spec §5. It wires the
// clipboard platform layer to the sync core:
//
//   NSPasteboard changeCount change
//     → ClipboardInterface.read()
//     → Sha256Hasher computes dedup_hash
//     → DedupGuard.shouldSkip suppresses broadcast-loop duplicates
//     → FileRouter splits text vs image/file, inline vs upload (512 KB)
//     → PushClipUseCase.push sends PUSH_CLIP
//     → on failure: OfflineQueue.enqueue for reconnect replay
//     → content > 50 MB: rejected with onOversized callback (AC-T17-6)
//
// Dependencies are all abstractions (DIP/LoD): the watcher never reaches
// into Transport, the codec, or the platform layer directly. It is a pure
// orchestrator (SRP) — it decides *what* to do with a clipboard change, not
// *how* bytes reach the hub.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Reads the byte size of the file at [path].
///
/// Injected so file-size checks are testable without real I/O.
typedef FileSizeProvider = Future<int> Function(String path);

/// Computes a sha256 hex digest of the file at [path] (streaming).
///
/// Injected so the dedup hash is testable without real I/O. In production
/// this streams the file through [Sha256Hasher.hashStream]; in tests it
/// returns a deterministic value derived from the path.
typedef FileHasher = Future<String> Function(String path);

/// Reads the full byte content of the file at [path].
///
/// Injected so file-byte reads are testable without real I/O. Only called
/// after the dedup check passes (content is novel) so oversized or
/// already-seen files are never loaded into memory.
typedef FileBytesReader = Future<List<int>> Function(String path);

/// Callback fired when clipboard content exceeds the 50 MB cap (AC-T17-6).
///
/// The watcher does not push oversized content; the UI layer uses this
/// callback to prompt the user to sync manually.
typedef OversizedCallback = void Function(
  ClipboardSnapshot snapshot,
  int sizeBytes,
);

/// Desktop clipboard sync limit (AC-T17-6 / open-question §7).
///
/// Content above this size is not auto-synced; the user is prompted to do it
/// manually.
@visibleForTesting
const int kClipboardMaxBytes = 50 * 1024 * 1024; // 50 MB

/// Default MIME type for clipboard image bytes (macOS pasteboard images are
/// typically TIFF; the sync core treats them as generic image blobs).
const String _kClipboardImageMime = 'image/png';

/// Default filename for clipboard image bytes routed through [FileRouter].
const String _kClipboardImageFilename = 'clipboard-image';

/// Orchestrates the copy-to-sync pipeline (D-F01 / US-T01).
///
/// Subscribe to [ClipboardInterface.changeCount] via [start]; each change is
/// processed asynchronously through the dedup → route → push chain. Failures
/// are captured in [OfflineQueue] for reconnect replay. Call [stop] to
/// cancel the subscription.
class ClipboardWatcher {
  /// Creates a clipboard watcher.
  ///
  /// All collaborators are required (DIP): the watcher owns no state beyond
  /// the stream subscription and the push-in-flight guard.
  ClipboardWatcher({
    required ClipboardInterface clipboard,
    required Sha256Hasher hasher,
    required DedupGuard dedupGuard,
    required FileRouter fileRouter,
    required PushFn push,
    required OfflineQueue offlineQueue,
    required String sourceDevice,
    String sourceApp = 'unknown',
    int maxBytes = kClipboardMaxBytes,
    FileSizeProvider? fileSizeOf,
    FileHasher? hashFile,
    FileBytesReader? readFileBytes,
    OversizedCallback? onOversized,
  })  : _clipboard = clipboard,
        _hasher = hasher,
        _dedupGuard = dedupGuard,
        _fileRouter = fileRouter,
        _push = push,
        _offlineQueue = offlineQueue,
        _sourceDevice = sourceDevice,
        _sourceApp = sourceApp,
        _maxBytes = maxBytes,
        _fileSizeOf = fileSizeOf ?? _defaultFileSizeOf,
        _hashFile = hashFile ?? _defaultHashFile,
        _readFileBytes = readFileBytes ?? _defaultReadFileBytes,
        _onOversized = onOversized;

  final ClipboardInterface _clipboard;
  final Sha256Hasher _hasher;
  final DedupGuard _dedupGuard;
  final FileRouter _fileRouter;
  final PushFn _push;
  final OfflineQueue _offlineQueue;
  final String _sourceDevice;
  final String _sourceApp;
  final int _maxBytes;
  final FileSizeProvider _fileSizeOf;
  final FileHasher _hashFile;
  final FileBytesReader _readFileBytes;
  final OversizedCallback? _onOversized;

  StreamSubscription<int>? _subscription;
  bool _running = false;

  /// Whether the watcher is currently subscribed to clipboard changes.
  bool get isRunning => _running;

  /// Starts watching clipboard changes.
  ///
  /// Idempotent: calling [start] while already running is a no-op.
  void start() {
    if (_running) return;
    _running = true;
    _subscription = _clipboard.changeCount.listen(_handleChange);
  }

  /// Stops watching clipboard changes.
  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _running = false;
  }

  /// Handles a single changeCount event.
  ///
  /// The entire pipeline is fire-and-forget: exceptions in any stage are
  /// caught and routed to [OfflineQueue] (for push failures) or swallowed
  /// (for hashing/routing errors, which are non-retryable infrastructure
  /// failures). This method never throws into the stream subscription.
  void _handleChange(int changeCount) {
    // Fire-and-forget: process asynchronously without blocking the stream.
    _processChange().catchError((Object _) {
      // Swallowed: hashing/routing errors are infrastructure failures that
      // are not retryable via the offline queue. They are logged at the UI
      // layer if needed; the watcher stays alive for the next change.
    });
  }

  /// Processes the current clipboard snapshot through the full pipeline.
  Future<void> _processChange() async {
    final snapshot = _clipboard.read();
    if (snapshot.isEmpty) return;

    final now = DateTime.now().millisecondsSinceEpoch;

    switch (snapshot._kind) {
      case _ClipKind.text:
        await _processBytes(
          utf8.encode(snapshot.text!),
          now,
          snapshot,
          buildPayload: (bytes, hash) async => PushClipPayload(
            type: ClipType.text,
            body: ClipBody(text: snapshot.text!),
            sourceDevice: _sourceDevice,
            sourceApp: _sourceApp,
            clientTs: now,
            dedupHash: hash,
          ),
        );
      case _ClipKind.image:
        await _processBytes(
          snapshot.imageBytes!,
          now,
          snapshot,
          buildPayload: (bytes, hash) => _fileRouter.route(
            filename: _kClipboardImageFilename,
            mime: _kClipboardImageMime,
            bytes: bytes,
            sourceDevice: _sourceDevice,
            sourceApp: _sourceApp,
            clientTs: now,
          ),
        );
      case _ClipKind.file:
        await _processFile(snapshot, now);
      case _ClipKind.empty:
        return;
    }
  }

  /// Processes in-memory bytes (text or image) through the pipeline.
  ///
  /// [buildPayload] receives the content bytes and sha256 hash, returning the
  /// final [PushClipPayload]. For text this builds a text payload directly;
  /// for images it delegates to [FileRouter] (inline vs upload).
  Future<void> _processBytes(
    List<int> bytes,
    int clientTs,
    ClipboardSnapshot snapshot, {
    required Future<PushClipPayload> Function(
      List<int> bytes,
      String hash,
    ) buildPayload,
  }) async {
    final size = bytes.length;
    if (size > _maxBytes) {
      _onOversized?.call(snapshot, size);
      return;
    }

    final hash = await _hasher.hashBytes(bytes);
    if (_dedupGuard.shouldSkip(hash)) return;
    // Arm the dedup window immediately so a rapid second copy of the same
    // content is suppressed before the push ACK arrives. This is idempotent
    // with the markSeen PushClipUseCase does after ACK (BR-T02).
    _dedupGuard.markSeen(hash);

    final payload = await buildPayload(bytes, hash);
    await _tryPush(payload);
  }

  /// Processes a file-path snapshot through the pipeline.
  ///
  /// File size is checked via [_fileSizeOf] *before* any bytes are read, so
  /// oversized files are rejected without loading content into memory. The
  /// sha256 is computed via streaming ([_hasher.hashStream]) so large-but-
  /// under-cap files are hashed without buffering. Only after the dedup
  /// check passes are the bytes loaded for routing.
  Future<void> _processFile(ClipboardSnapshot snapshot, int clientTs) async {
    final path = snapshot.filePath!;
    final size = await _fileSizeOf(path);
    if (size > _maxBytes) {
      _onOversized?.call(snapshot, size);
      return;
    }

    // Streaming hash so the full file is never buffered just for dedup.
    final hash = await _hashFile(path);
    if (_dedupGuard.shouldSkip(hash)) return;
    _dedupGuard.markSeen(hash);

    final bytes = await _readFileBytes(path);
    final payload = await _fileRouter.route(
      filename: _basename(path),
      mime: _sniffMime(path),
      bytes: bytes,
      sourceDevice: _sourceDevice,
      sourceApp: _sourceApp,
      clientTs: clientTs,
    );
    await _tryPush(payload);
  }

  /// Attempts to push [payload]; on failure enqueues it for later replay.
  Future<void> _tryPush(PushClipPayload payload) async {
    try {
      await _push(payload);
    } catch (_) {
      // AC-T17-4: transport/push failure → offline queue for reconnect
      // replay. The queue preserves client_ts ascending order.
      _offlineQueue.enqueue(payload);
    }
  }

  /// Extracts the file name from a path (cross-platform basename).
  static String _basename(String path) {
    final sep = path.lastIndexOf(Platform.pathSeparator);
    if (sep < 0) return path;
    return path.substring(sep + 1);
  }

  /// Best-effort MIME sniff from file extension.
  ///
  /// Returns a generic octet-stream type when the extension is unknown — the
  /// hub sniffs magic bytes regardless (contract §4.3.1).
  static String _sniffMime(String path) {
    final lower = path.toLowerCase();
    for (final entry in _mimeTable) {
      if (lower.endsWith(entry.key)) return entry.value;
    }
    return 'application/octet-stream';
  }
}

/// Default [FileSizeProvider] using dart:io File.length().
Future<int> _defaultFileSizeOf(String path) => File(path).length();

/// Default [FileHasher] streaming the file through [Sha256Hasher].
Future<String> _defaultHashFile(String path) =>
    const Sha256Hasher().hashStream(File(path).openRead());

/// Default [FileBytesReader] using dart:io File.readAsBytes().
Future<List<int>> _defaultReadFileBytes(String path) =>
    File(path).readAsBytes();

/// Extension → MIME lookup table for [_sniffMime].
const MapEntry<String, String> _pngPair = MapEntry('.png', 'image/png');
const List<MapEntry<String, String>> _mimeTable = [
  MapEntry('.txt', 'text/plain'),
  MapEntry('.json', 'application/json'),
  MapEntry('.png', 'image/png'),
  MapEntry('.jpg', 'image/jpeg'),
  MapEntry('.jpeg', 'image/jpeg'),
  MapEntry('.gif', 'image/gif'),
  MapEntry('.pdf', 'application/pdf'),
  MapEntry('.zip', 'application/zip'),
];

/// Internal discriminator for clipboard content routing.
enum _ClipKind { text, image, file, empty }

/// Extension on [ClipboardSnapshot] to resolve the routing kind.
extension _ClipKindResolver on ClipboardSnapshot {
  _ClipKind get _kind {
    if (isText) return _ClipKind.text;
    if (isImage) return _ClipKind.image;
    if (isFile) return _ClipKind.file;
    return _ClipKind.empty;
  }
}
