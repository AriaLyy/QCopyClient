// T-29 / M4 (US-T03): the share/input send pipeline (tech spec §3).
//
// ClipSendService is the single funnel every mobile send entry flows through
// (share menu, instant clipboard read, assistant input bar — SRP: the pipeline
// is decoupled from its entries). Each send runs:
//
//   Sha256Hasher → DedupGuard (local 10s loop prevention, BR-T02)
//     → FileRouter.route (≤512KB inline / >512KB upload → storage_key)
//     → MobileSyncSession.push (PUSH_CLIP over the authenticated channel)
//     → offline: the session parks the payload in its OfflineQueue
//
// DIP: the session is injected as the kernel [PushFn] typedef (a fake stands
// in for it in tests); file routing goes through the kernel [FileRouter].
// Pure Dart — zero Flutter dependency.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/outbound_content_cache.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Terminal classification of one send attempt.
enum SendStatus {
  /// Hub ACKed the push (accepted).
  sent,

  /// Hub answered a benign DUP_PUSH — content is already there.
  duplicate,

  /// Locally sha256-deduped within the 10s window; nothing was sent.
  deduped,

  /// Transport offline; the session parked the payload in its offline queue
  /// and will drain it on reconnect (BR-T07).
  queuedOffline,

  /// Business rejection (QUOTA_EXCEEDED, …) or local guard failure. The
  /// caller may retry the send.
  failed,
}

/// Pipeline stages surfaced through [ClipSendService.progress].
enum SendStage {
  /// Computing the content sha256 (dedup key).
  hashing,

  /// Uploading content above the 512KB threshold to the REST endpoint.
  uploading,

  /// PUSH_CLIP in flight over the authenticated channel.
  pushing,
}

/// One progress tick for the "sending" UI (A4 发送中分区 / share feedback).
class SendProgress {
  /// Creates a progress tick.
  const SendProgress({required this.stage, this.fraction});

  /// The pipeline stage this tick reports.
  final SendStage stage;

  /// 0.0–1.0 completion when the stage knows it, else null (indeterminate).
  ///
  /// Always null today: the kernel uploader is all-or-nothing, so uploads are
  /// honestly indeterminate rather than showing an invented percentage.
  final double? fraction;

  @override
  String toString() => 'SendProgress(stage: $stage, fraction: $fraction)';
}

/// Outcome of one [ClipSendService] send call.
class SendResult {
  /// Creates a send outcome.
  const SendResult({
    required this.status,
    this.code,
    this.serverTs,
    this.storageKey,
    this.dedupHash,
    this.pushed,
  });

  /// Terminal classification of the attempt.
  final SendStatus status;

  /// Error code for [SendStatus.failed] / [SendStatus.queuedOffline]
  /// (`OFFLINE`, `QUOTA_EXCEEDED`, `OVERSIZED`, …).
  final String? code;

  /// Hub server_ts for sent / duplicate outcomes.
  final int? serverTs;

  /// Content-addressed key when the record was persisted with one.
  final String? storageKey;

  /// sha256 of the sent content, when computed.
  final String? dedupHash;

  /// The exact record that went on the wire, set whenever a PUSH_CLIP was
  /// attempted. BR-M04: the hub never re-broadcasts a clip to its source
  /// device, so a UI that shows its own sends mirrors this record itself.
  final PushClipPayload? pushed;

  @override
  String toString() =>
      'SendResult(status: $status, code: $code, serverTs: $serverTs, '
      'storageKey: $storageKey, dedupHash: $dedupHash)';
}

/// Reads the bytes of a file path (dart:io in production, fake in tests).
typedef FileBytesReader = Future<List<int>> Function(String path);

/// Reports the byte size of a file path without reading its content.
typedef FileSizeProbe = Future<int> Function(String path);

/// Sends clipboard content through the sync kernel (tech spec §3, M4).
///
/// Construct once and keep resident; the same instance serves every entry
/// point. [progress] is a broadcast stream — subscribe at will.
class ClipSendService {
  /// Creates the send pipeline.
  ///
  /// [push] is `MobileSyncSession.push` (or the kernel [PushFn] contract in
  /// tests): it owns offline queueing and throws [PushClipException] with the
  /// session's classification. [fileRouter] is the kernel router built over a
  /// [FileUploader]. [dedupGuard] suppresses immediate re-sends of identical
  /// content (10s, BR-T02).
  ClipSendService({
    required PushFn push,
    required FileRouter fileRouter,
    required String sourceDevice,
    String sourceApp = 'share',
    Sha256Hasher hasher = const Sha256Hasher(),
    DedupGuard? dedupGuard,
    int maxBytes = kSendMaxBytes,
    FileBytesReader? readFileBytes,
    FileSizeProbe? fileSizeOf,
    OutboundContentCache? contentCache,
    void Function(String message)? onLog,
    ClipLedger? ledger,
  })  : _push = push,
        _fileRouter = fileRouter,
        _sourceDevice = sourceDevice,
        _sourceApp = sourceApp,
        _hasher = hasher,
        _dedupGuard = dedupGuard ?? DedupGuard(),
        _maxBytes = maxBytes,
        _readFileBytes = readFileBytes ?? _defaultReadFileBytes,
        _fileSizeOf = fileSizeOf ?? _defaultFileSizeOf,
        _contentCache = contentCache,
        _log = onLog,
        _ledger = ledger;

  /// Mobile send ceiling, mirroring the desktop clipboard limit
  /// (kClipboardMaxBytes, AC-T17-6): content above this is not auto-synced.
  static const int kSendMaxBytes = 50 * 1024 * 1024; // 50 MB

  /// Default MIME for image bytes. PNG stays the documented canonical
  /// container; [sendImageBytes] overrides it per-send when the bytes' magic
  /// header identifies another format (JPEG/WebP/GIF/…).
  static const String kSharedImageMime = 'image/png';

  /// Default filename for image bytes routed through [FileRouter] (shared
  /// images arrive as raw bytes without a name; the hub treats them as
  /// content-addressed blobs).
  static const String kSharedImageFilename = 'shared-image';

  /// Session codes that mean "queued, not failed" (T-28 session contract).
  static const List<String> _queuedCodes = <String>['OFFLINE', 'STREAM_CLOSED'];

  final PushFn _push;
  final FileRouter _fileRouter;
  final String _sourceDevice;
  final String _sourceApp;
  final Sha256Hasher _hasher;
  final DedupGuard _dedupGuard;
  final int _maxBytes;
  final FileBytesReader _readFileBytes;
  final FileSizeProbe _fileSizeOf;

  /// Images land here (keyed by their content hash) BEFORE the hub is
  /// contacted, so the picture exists locally even if the send fails.
  final OutboundContentCache? _contentCache;

  /// 2026-12 幻影标记免疫(与桌面 watcher 同契约): deduped 必须以内容
  /// 真正落库为前提 —— queuedOffline / 广播处理器都会在落库前 markSeen,
  /// seen-but-not-landed 的重发照常推送,否则手动发送被静默吞掉。
  final ClipLedger? _ledger;

  /// Send-boundary trace: hash → route → upload → push → ACK. Without it a
  /// send that stops half-way cannot be diagnosed from the console.
  final void Function(String message)? _log;

  final StreamController<SendProgress> _progressController =
      StreamController<SendProgress>.broadcast();

  /// Live pipeline ticks for progress UI (A4 发送中分区 / share feedback).
  Stream<SendProgress> get progress => _progressController.stream;

  /// Releases the progress stream. The service must not be used afterwards.
  void dispose() {
    unawaited(_progressController.close());
  }

  // -- Entry points ----------------------------------------------------------

  /// Sends plain text (input bar / instant read / text share, US-T03 AC2).
  ///
  /// dedup_hash = `sha256(utf8(text))`, matching the desktop watcher so the
  /// hub-side and local dedup keys agree across clients.
  Future<SendResult> sendText(String text) async {
    if (text.isEmpty) {
      throw ArgumentError.value(text, 'text', 'must not be empty');
    }
    final bytes = utf8.encode(text);
    _emit(const SendProgress(stage: SendStage.hashing));
    final hash = await _hasher.hashBytes(bytes);
    final guarded = await _guard(hash);
    if (guarded != null) return guarded;

    final payload = PushClipPayload(
      type: ClipType.text,
      body: ClipBody(text: text),
      sourceDevice: _sourceDevice,
      sourceApp: _sourceApp,
      clientTs: DateTime.now().millisecondsSinceEpoch,
      dedupHash: hash,
    );
    return _pushPayload(payload);
  }

  /// Sends raw image bytes (image share, US-T03 AC2).
  ///
  /// Routed through the kernel [FileRouter] — the same 512KB shunt as files
  /// (inline `data_b64` vs upload + `storage_key`), mirroring the desktop
  /// clipboard-image path so both clients emit identical clip shapes.
  ///
  /// The bytes' magic header is sniffed first: an unrecognised header keeps the
  /// documented defaults (`shared-image` / `image/png`), a recognised one names
  /// the clip `shared-image.<ext>` with the matching MIME. The receiver (and
  /// every share-sheet hand-off) resolves the file type from the NAME, so an
  /// extension-less default would land as an unopenable blob (2026-12 WeChat
  /// report).
  Future<SendResult> sendImageBytes(
    List<int> bytes, {
    String filename = kSharedImageFilename,
    String? mime,
  }) async {
    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes, 'bytes', 'must not be empty');
    }
    final oversize = _guardMaxBytes(bytes.length);
    if (oversize != null) return oversize;
    final sniffed = sniffImageFormat(bytes);
    final effectiveMime = sniffed?.mime ??
        (mime != null && mime.isNotEmpty ? mime : null) ??
        imageMimeForFilename(filename) ??
        kSharedImageMime;
    final effectiveFilename = ensureFilenameExtension(
      filename,
      mime: effectiveMime,
      headerBytes: bytes,
      isImage: true,
    );
    return _sendRoutedBytes(
      filename: effectiveFilename,
      mime: effectiveMime,
      bytes: bytes,
    );
  }

  /// Sends a picked/shared file (file share / attachment, US-T03 AC2).
  ///
  /// The size guard probes the file length BEFORE any content is read, so
  /// oversized shares never load bytes into memory.
  Future<SendResult> sendFile(PickedFile file) async {
    final size = file.size ?? await _fileSizeOf(file.path);
    final oversize = _guardMaxBytes(size);
    if (oversize != null) return oversize;

    _emit(const SendProgress(stage: SendStage.hashing));
    _log?.call('reading ${_resolveFilename(file)} ($size B) from ${file.path}');
    final bytes = await _readFileBytes(file.path);
    return _sendRoutedBytes(
      filename: _resolveFilename(file),
      mime: _sniffMime(file),
      bytes: bytes,
    );
  }

  // -- Pipeline --------------------------------------------------------------

  /// Shared tail for byte-shaped content: dedup → 512KB route → push.
  Future<SendResult> _sendRoutedBytes({
    required String filename,
    required String mime,
    required List<int> bytes,
  }) async {
    _emit(const SendProgress(stage: SendStage.hashing));
    final hash = await _hasher.hashBytes(bytes);
    final guarded = await _guard(hash);
    if (guarded != null) return guarded;
    _log?.call('routed $filename ${bytes.length}B mime=$mime '
        'path=${bytes.length > kFileSmallInlineThreshold ? 'upload' : 'inline'} '
        'hash=${_short(hash)}');

    // Persist first, send second: an image is on this device (chat preview,
    // retry, restart) before the hub sees it. Non-image files are not cached
    // here — they have no preview to render.
    final cache = _contentCache;
    if (cache != null && mime.startsWith('image/')) {
      await cache.write(hash, bytes);
      _log?.call('cached $filename (${bytes.length}B) for preview');
    }

    if (bytes.length > kFileSmallInlineThreshold) {
      _emit(const SendProgress(stage: SendStage.uploading));
    }
    // Progress is reported per HTTP chunk; a whole-percent gate keeps the
    // UI's rebuild rate at ≤100 ticks per upload instead of one per chunk.
    var lastPercent = -1;
    final payload = await _fileRouter.route(
      filename: filename,
      mime: mime,
      bytes: bytes,
      sourceDevice: _sourceDevice,
      sourceApp: _sourceApp,
      clientTs: DateTime.now().millisecondsSinceEpoch,
      // One SHA-256 pass per send: the router/uploader reuse this digest
      // (both the dedup hash and the REST body hash are sha256(bytes)).
      dedupHash: hash,
      onUploadProgress: (sent, total) {
        if (total <= 0) return;
        final percent = (sent * 100 / total).floor().clamp(0, 100);
        if (percent == lastPercent) return;
        lastPercent = percent;
        _emit(SendProgress(
          stage: SendStage.uploading,
          fraction: percent / 100,
        ));
      },
    );
    return _pushPayload(payload);
  }

  /// Local dedup gate. Returns a [SendStatus.deduped] result when [hash] was
  /// seen inside the window AND the ledger confirms it landed locally, else
  /// null (caller continues). The mark itself is applied in [_pushPayload]
  /// AFTER a non-failed outcome so a hub-rejected send stays retryable
  /// (AC-T29-4) — unlike the desktop watcher, whose failures go to a queue
  /// rather than a user-facing retry.
  ///
  /// 2026-12: seen alone no longer dedupes. queuedOffline marks before
  /// anything landed, and the broadcast handler marks before its own
  /// materialization — a seen-but-not-landed hash must send for real, or the
  /// user's manual re-send vanishes silently (「手动上传文字失败」).
  Future<SendResult?> _guard(String hash) async {
    if (!_dedupGuard.shouldSkip(hash)) {
      return null;
    }
    final landed = await _ledger?.hasLanded(hash) ?? true;
    if (!landed) {
      return null;
    }
    return SendResult(status: SendStatus.deduped, dedupHash: hash);
  }

  /// Sends [payload] and classifies the session outcome.
  Future<SendResult> _pushPayload(PushClipPayload payload) async {
    _emit(const SendProgress(stage: SendStage.pushing));
    _log?.call('push begin ${payload.type.wireName} '
        'hash=${_short(payload.dedupHash ?? '')} (awaiting ACK)');
    try {
      final result = await _push(payload);
      final status =
          result.duplicate ? SendStatus.duplicate : SendStatus.sent;
      _markDedup(payload);
      await _recordOwnSend(payload, result.serverTs);
      _log?.call('push $status serverTs=${result.serverTs} '
          'key=${result.storageKey ?? '-'}');
      return SendResult(
        status: status,
        serverTs: result.serverTs,
        storageKey: result.storageKey,
        dedupHash: payload.dedupHash,
        pushed: payload,
      );
    } on PushClipException catch (e) {
      _log?.call('push failed code=${e.code}');
      if (_queuedCodes.contains(e.code)) {
        // The session already parked the payload in its offline queue.
        // Deliberately NOT recorded: the mobile queue can be swapped out
        // mid-run (config-slot rebuild) and the phantom-mark immunity gate
        // (send_clip_test, 2026-12 「手动上传文字失败」) requires a seen-but-
        // not-landed hash to re-send for real — landing a parked payload
        // here would swallow the user's retry for the whole 10s window.
        _markDedup(payload);
        return SendResult(
          status: SendStatus.queuedOffline,
          code: e.code,
          dedupHash: payload.dedupHash,
          pushed: payload,
        );
      }
      return SendResult(
        status: SendStatus.failed,
        code: e.code,
        dedupHash: payload.dedupHash,
        pushed: payload,
      );
    }
  }

  /// Lands an ACCEPTED own send (sent / DUP_PUSH duplicate) into the ledger —
  /// chat input bar, system share, files: every funnel entry.
  ///
  /// 2026-12 分享链路发送记录缺口: BR-M04 keeps the hub from echoing a clip
  /// back to its source device, and only the assistant composer path mirrored
  /// its own sends ([AssistantNotifier._mirrorSend]) — the system-share path
  /// ([ShareEntryService]) reaches this funnel directly with no mirror, so a
  /// shared image was delivered while THIS device's chat/recent list stayed
  /// empty until a manual resync. The funnel records itself now.
  ///
  /// Mobile asymmetry with the desktop watcher, deliberate: the watcher also
  /// lands its offline-parked copies (its queue + replay is the recovery
  /// path), but HERE a parked push records nothing — the mobile queue can be
  /// swapped out mid-run and the phantom-mark immunity contract demands a
  /// seen-but-not-landed hash re-send for real (see [_pushPayload]'s queued
  /// branch). A FAILED send records nothing too — it stays retryable and must
  /// not fake a record. Image preview bytes are already persisted under the
  /// same hash by the persist-before-send content cache.
  Future<void> _recordOwnSend(PushClipPayload payload, int? serverTs) async {
    final ledger = _ledger;
    final hash = payload.dedupHash;
    if (ledger == null || hash == null || hash.isEmpty) return;
    await ledger.record(RecentItem(
      dedupHash: hash,
      type: switch (payload.type) {
        ClipType.text => ClipItemType.text,
        ClipType.image => ClipItemType.image,
        ClipType.fileSmall => ClipItemType.fileSmall,
        ClipType.fileLarge => ClipItemType.fileLarge,
      },
      payload: FileMetadata.encodeClipPayload(payload.type, payload.body),
      serverTs: serverTs ?? payload.clientTs,
      clientTs: payload.clientTs,
      sourceDevice: payload.sourceDevice,
      sourceApp: payload.sourceApp,
    ));
  }

  void _markDedup(PushClipPayload payload) {
    final hash = payload.dedupHash;
    if (hash != null && hash.isNotEmpty) {
      _dedupGuard.markSeen(hash);
    }
  }

  SendResult? _guardMaxBytes(int size) {
    if (size > _maxBytes) {
      return const SendResult(status: SendStatus.failed, code: 'OVERSIZED');
    }
    return null;
  }

  void _emit(SendProgress event) {
    if (!_progressController.isClosed) _progressController.add(event);
  }

  static String _short(String hash) =>
      hash.length <= 8 ? hash : hash.substring(0, 8);

  // -- File helpers ----------------------------------------------------------

  String _resolveFilename(PickedFile file) =>
      file.name ?? _basename(file.path);

  /// Best-effort MIME sniff from the file extension; the hub sniffs magic
  /// bytes regardless (contract §4.3.1), so unknown types degrade to a
  /// generic octet-stream rather than blocking the send.
  String _sniffMime(PickedFile file) {
    final source = (file.name ?? file.path).toLowerCase();
    for (final entry in _mimeTable) {
      if (source.endsWith(entry.$1)) return entry.$2;
    }
    return 'application/octet-stream';
  }

  static const List<(String, String)> _mimeTable = <(String, String)>[
    ('.png', 'image/png'),
    ('.jpg', 'image/jpeg'),
    ('.jpeg', 'image/jpeg'),
    ('.gif', 'image/gif'),
    ('.webp', 'image/webp'),
    ('.pdf', 'application/pdf'),
    ('.zip', 'application/zip'),
    ('.mp4', 'video/mp4'),
    ('.mp3', 'audio/mpeg'),
    ('.txt', 'text/plain'),
    ('.json', 'application/json'),
  ];

  static String _basename(String path) {
    final slash = path.lastIndexOf('/');
    if (slash < 0) return path;
    return path.substring(slash + 1);
  }

  static Future<List<int>> _defaultReadFileBytes(String path) =>
      File(path).readAsBytes();

  static Future<int> _defaultFileSizeOf(String path) => File(path).length();
}
