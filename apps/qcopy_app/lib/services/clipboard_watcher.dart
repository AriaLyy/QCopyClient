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
//     → on success: ledger.record mirrors the clip into the local cache +
//       live feed (BR-M04)
//     → on parked failure (OFFLINE / STREAM_CLOSED — the session already
//       enqueued it): OfflineQueue owns reconnect replay AND the clip is
//       ledger-recorded immediately with its client_ts, so an offline copy
//       is visible locally right away (offline mode) and converges to the
//       hub's server_ts via the hash-keyed upsert after replay/resync
//     → content > 50 MB: rejected with onOversized callback (AC-T17-6)
//     → file content over the sync soft limit (≤ 50 MB): queued for user
//       confirmation via onNeedsConfirmation BEFORE hashing — zero content
//       reads (2026-12 size-limit iteration, AC-2)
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
import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/domain/seams/outbound_content_cache.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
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

/// Reads the current file-sync soft limit in BYTES (2026-12 size-limit
/// iteration, arch §3.3). Return value is bytes — the DI layer converts the
/// persisted MB setting. Null = the soft limit is off (mobile / legacy
/// callers stay untouched, OCP).
typedef SoftLimitBytesProvider = int Function();

/// Callback fired when a file copy is over the soft limit but under the 50 MB
/// hard cap: the file is queued for user confirmation instead of auto-syncing.
typedef NeedsConfirmationCallback = void Function(QueuedTransfer transfer);

/// Desktop clipboard sync limit (AC-T17-6 / open-question §7).
///
/// Content above this size is not auto-synced; the user is prompted to do it
/// manually.
@visibleForTesting
const int kClipboardMaxBytes = 50 * 1024 * 1024; // 50 MB

/// Default MIME type for clipboard image bytes (Windows/macOS pasteboard
/// backends normalise clipboard images to PNG).
const String _kClipboardImageMime = 'image/png';

/// Default filename base for clipboard image bytes routed through [FileRouter].
const String _kClipboardImageBasename = 'clipboard-image';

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
    SoftLimitBytesProvider? softLimitBytesOf,
    NeedsConfirmationCallback? onNeedsConfirmation,
    ClipLedger? ledger,
    OutboundContentCache? contentCache,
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
        _onOversized = onOversized,
        _softLimitBytesOf = softLimitBytesOf,
        _onNeedsConfirmation = onNeedsConfirmation,
        _ledger = ledger,
        _contentCache = contentCache;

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

  /// Soft-limit plumbing (both must be wired to arm the intercept — a limit
  /// without a sink would silently drop the file, so it stays off then).
  final SoftLimitBytesProvider? _softLimitBytesOf;
  final NeedsConfirmationCallback? _onNeedsConfirmation;

  /// Monotonic suffix so ids minted within the same microsecond stay unique.
  static int _transferIdCounter = 0;

  /// Mints a unique queue-row id. The project carries no uuid dependency
  /// (zero-new-deps constraint), so this is a timestamp+counter string.
  static String _nextTransferId() {
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return 'q-$stamp-${(_transferIdCounter++).toRadixString(36)}';
  }

  /// When set, an accepted push is mirrored into the local cache + live feed
  /// (BR-M04: the hub never re-broadcasts a clip to its source device, so
  /// without this the chat never shows what this device copied).
  final ClipLedger? _ledger;

  /// Image content is written here BEFORE the push, so a copied picture is
  /// cached locally even when the hub never answers.
  final OutboundContentCache? _contentCache;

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
    logPipeline('clipboard.watch', 'sequence change detected ($changeCount)');
    // Fire-and-forget: process asynchronously without blocking the stream.
    _processChange().catchError((Object e, StackTrace st) {
      // Swallowed: hashing/routing errors are infrastructure failures that
      // are not retryable via the offline queue. They used to vanish here —
      // now they reach the pipeline log.
      logPipelineError('clipboard.watch', e, st);
    });
  }

  /// Processes the current clipboard snapshot through the full pipeline.
  Future<void> _processChange() async {
    final snapshot = _clipboard.read();
    if (snapshot.isEmpty) {
      // The sequence number moved but nothing readable came out (e.g. a
      // non-text/image/file format, or an FFI read failure) — say so, this
      // branch used to swallow copies silently.
      logPipeline('clipboard.watch',
          'change detected but snapshot is empty/unreadable — skipped');
      return;
    }
    logPipeline('clipboard.watch',
        'change detected: kind=${snapshot._kind.name} '
        'text=${snapshot.text?.length ?? 0}ch '
        'image=${snapshot.imageBytes?.length ?? 0}B '
        'file=${snapshot.filePath ?? '-'}');

    final now = DateTime.now().millisecondsSinceEpoch;

    switch (snapshot._kind) {
      case _ClipKind.text:
        await _processBytes(
          utf8.encode(snapshot.text!),
          now,
          snapshot,
          textContent: snapshot.text,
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
        final imageBytes = snapshot.imageBytes!;
        final sniffed = sniffImageFormat(imageBytes);
        final imageMime = sniffed?.mime ?? _kClipboardImageMime;
        final imageFilename = ensureFilenameExtension(
          _kClipboardImageBasename,
          mime: imageMime,
          headerBytes: imageBytes,
          isImage: true,
        );
        await _processBytes(
          imageBytes,
          now,
          snapshot,
          preview: imageBytes,
          buildPayload: (bytes, hash) => _fileRouter.route(
            filename: imageFilename,
            mime: imageMime,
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
  /// for images it delegates to [FileRouter] (inline vs upload). [preview]
  /// rides along to the ledger so the chat bubble can show the real image.
  /// [textContent] carries the text kind's exact content so the ledger can
  /// prove "already landed" by CONTENT — see the note inside.
  Future<void> _processBytes(
    List<int> bytes,
    int clientTs,
    ClipboardSnapshot snapshot, {
    required Future<PushClipPayload> Function(
      List<int> bytes,
      String hash,
    ) buildPayload,
    List<int>? preview,
    String? textContent,
  }) async {
    final size = bytes.length;
    if (size > _maxBytes) {
      logPipeline('clipboard.watch',
          'oversized ${_kindName(snapshot)} ($size B > $_maxBytes) — skipped');
      _onOversized?.call(snapshot, size);
      return;
    }

    // 2026-12 hub 异 key 落地免疫(19:37 不不不/求e 双气泡实证): hub 端
    // dedup_hash 是 sha256(device|client_ts|content) 的组合摘要,入站行以
    // 组合 hash 落库;本端回读剪贴板只能算出 sha256(content) —— hash 路径
    // 的 shouldSkip+landed 两把锁都开不开,远端每条内容都被回显重推成第二
    // 行,hub 还会把它当新记录广播回发送端。按内容原文查已落地行: 查到即
    // 吞 + 抬行(反环,且同文再复制提到最新的契约同时成立)。内容查证是
    // store 实证,天然满足幻影标记免疫(没有落库行就不拦)。
    final content = textContent;
    if (content != null) {
      final landedRow = await _ledger?.findLandedText(content);
      if (landedRow != null) {
        await _ledger?.touch(landedRow.dedupHash, clientTs);
        logPipeline('clipboard.watch',
            'dedup skip text by content — row '
            '${_shortHash(landedRow.dedupHash)} bumped to newest');
        return;
      }
    }

    final hash = await _hasher.hashBytes(bytes);
    // 2026-12 幻影标记免疫: shouldSkip 只说明「窗口内见过」,而广播处理器
    // 先 markSeen 后落地 —— 落地一旦失败(writeText 静默失败 / ledger 吞掉
    // 的 upsert 异常),守卫里留下从未落库的标记,用户复制同文会被静默吞掉,
    // 内容在任何设备上都不存在(15:07:20 的 21c2c93e:skip + 库里无行 +
    // 全天无推送日志)。seen 还必须 ledger 确认已落库才允许吞。
    if (_dedupGuard.shouldSkip(hash) && await _landed(hash)) {
      // 2026-12 用户要求「同文再复制提到最新」: 库里已有的同文,再复制不
      // 推送(反广播环)但必须把行抬到列表最新 —— 静默拦截让用户以为
      // 复制失效(列表里明明有这条,位置却纹丝不动)。
      await _ledger?.touch(hash, clientTs);
      logPipeline('clipboard.watch',
          'dedup skip ${_shortHash(hash)} (landed — row bumped to newest)');
      return;
    }
    _dedupGuard.markSeen(hash);
    logPipeline('clipboard.watch',
        'pushing ${_kindName(snapshot)} ${_shortHash(hash)} ($size B)');

    final payload = await buildPayload(bytes, hash);
    await _tryPush(payload, preview: preview);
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

    // Soft-limit intercept (2026-12 size-limit iteration, arch §3.3): a file
    // over the configured soft limit (but under the hard cap above) is queued
    // for user confirmation INSTEAD of auto-syncing. This sits before the
    // hash — zero content reads, zero hashing (AC-2). Exactly at the limit is
    // inclusive and stays on the auto path (AC-20).
    final softLimitBytesOf = _softLimitBytesOf;
    final onNeedsConfirmation = _onNeedsConfirmation;
    if (softLimitBytesOf != null && onNeedsConfirmation != null) {
      final softLimitBytes = softLimitBytesOf();
      if (size > softLimitBytes) {
        logPipeline('clipboard.watch',
            'file ${_basename(path)} ($size B) is over the sync soft limit '
            '($softLimitBytes B) — queued for confirmation');
        onNeedsConfirmation(QueuedTransfer(
          id: _nextTransferId(),
          path: path,
          name: _basename(path),
          sizeBytes: size,
          capturedAtMs: clientTs,
          status: QueuedTransferStatus.pending,
        ));
        return;
      }
    }

    // Streaming hash so the full file is never buffered just for dedup.
    final hash = await _hashFile(path);
    // 2026-12 幻影标记免疫(同 _processBytes):seen 必须已落库才允许吞。
    if (_dedupGuard.shouldSkip(hash) && await _landed(hash)) {
      // 2026-12 同文再复制提到最新(同 _processBytes)。
      await _ledger?.touch(hash, clientTs);
      logPipeline('clipboard.watch',
          'dedup skip file ${_shortHash(hash)} (landed — row bumped to newest)');
      return;
    }
    _dedupGuard.markSeen(hash);
    logPipeline('clipboard.watch',
        'pushing file ${_shortHash(hash)} ($size B) path=$path');

    final bytes = await _readFileBytes(path);
    final mime = _sniffMime(path);
    final payload = await _fileRouter.route(
      filename: _basename(path),
      mime: mime,
      bytes: bytes,
      sourceDevice: _sourceDevice,
      sourceApp: _sourceApp,
      clientTs: clientTs,
    );
    // Image files double as their own chat preview (the store caps size).
    await _tryPush(
      payload,
      preview: mime.startsWith('image/') ? bytes : null,
    );
  }

  /// Attempts to push [payload]; on failure enqueues it for later replay.
  ///
  /// Offline mode: when the session parked the payload (OFFLINE /
  /// STREAM_CLOSED — the codes [MobileSyncSession.push] enqueues before
  /// throwing, mirroring [ClipSendService]'s queued classification), the clip
  /// is ALSO ledger-recorded immediately with its client_ts as the ordering
  /// fallback. The copy therefore shows up in the chat/live feed/history the
  /// moment it happens, hub or no hub; once the backlog drains, the
  /// hash-keyed upsert (and the next resync) collapses the row onto the
  /// hub's authoritative record. Business rejections are NOT recorded — the
  /// content never landed anywhere and must not look sent.
  Future<void> _tryPush(PushClipPayload payload, {List<int>? preview}) async {
    final hash = payload.dedupHash;
    // Persist-before-send: the picture is cached locally before the hub is
    // contacted, so a failed push still leaves it visible and retryable.
    final cache = _contentCache;
    if (cache != null && preview != null && hash != null && hash.isNotEmpty) {
      await cache.write(hash, preview);
    }
    try {
      final result = await _push(payload);
      logPipeline('clipboard.watch',
          'pushed ${payload.type.name} ${_shortHash(payload.dedupHash ?? '')}');
      await _recordLedger(payload, result.serverTs, preview);
    } catch (e, st) {
      // AC-T17-4: transport/push failure → offline queue for reconnect
      // replay. The queue preserves client_ts ascending order. Enqueue is
      // identity-idempotent (dedup_hash + client_ts), so a payload the
      // session already parked is not double-counted.
      logPipelineError('clipboard.watch', e, st);
      logPipeline('clipboard.watch',
          'push failed — queued for replay (${payload.type.name})');
      _offlineQueue.enqueue(payload);
      if (e is PushClipException && _sessionParkedCodes.contains(e.code)) {
        logPipeline('clipboard.watch',
            'offline copy recorded locally (serverTs falls back to clientTs)');
        await _recordLedger(payload, payload.clientTs, preview);
      }
    }
  }

  /// Session contract: [MobileSyncSession.push] parks the payload in its
  /// offline queue for exactly these codes before rethrowing (mirrors
  /// [ClipSendService._queuedCodes] — "queued, not failed").
  static const List<String> _sessionParkedCodes = <String>[
    'OFFLINE',
    'STREAM_CLOSED',
  ];

  /// Whether [hash] actually landed on this device. No ledger (or no store
  /// yet) answers true — the pre-2026-12 behaviour, where seen alone was
  /// trusted, stays the fallback.
  Future<bool> _landed(String hash) =>
      _ledger?.hasLanded(hash) ?? Future<bool>.value(true);

  /// Mirrors an accepted/parked push into the local cache + live feed.
  ///
  /// [serverTs] is the hub's authoritative timestamp for accepted pushes and
  /// the payload's client_ts for offline-parked copies (clock-skew-tolerant
  /// ordering fallback until replay/resync converges the row).
  Future<void> _recordLedger(
    PushClipPayload payload,
    int serverTs,
    List<int>? preview,
  ) async {
    final ledger = _ledger;
    final hash = payload.dedupHash;
    if (ledger == null || hash == null || hash.isEmpty) return;
    await ledger.record(
      RecentItem(
        dedupHash: hash,
        type: _ledgerType(payload.type),
        payload: FileMetadata.encodeClipPayload(payload.type, payload.body),
        serverTs: serverTs,
        clientTs: payload.clientTs,
        sourceDevice: payload.sourceDevice,
        sourceApp: payload.sourceApp,
      ),
      preview: preview,
    );
  }

  static ClipItemType _ledgerType(ClipType type) => switch (type) {
        ClipType.text => ClipItemType.text,
        ClipType.image => ClipItemType.image,
        ClipType.fileSmall => ClipItemType.fileSmall,
        ClipType.fileLarge => ClipItemType.fileLarge,
      };

  /// Extracts the file name from a path (cross-platform basename).
  ///
  /// Handles BOTH separator styles: clipboard file paths arrive either way
  /// depending on the source app (Windows apps emit `\`, others emit `/` —
  /// the queue row's `name` and the upload filename must be the bare name in
  /// both cases).
  static String _basename(String path) {
    final win = path.lastIndexOf(Platform.pathSeparator);
    final unix = path.lastIndexOf('/');
    final cut = win > unix ? win : unix;
    if (cut < 0) return path;
    return path.substring(cut + 1);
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

/// Short kind name for pipeline logs.
String _kindName(ClipboardSnapshot snapshot) => snapshot._kind.name;

/// First 8 hex chars of a sha256 hash (log-friendly correlation id).
String _shortHash(String hash) =>
    hash.length <= 8 ? hash : hash.substring(0, 8);

/// Extension on [ClipboardSnapshot] to resolve the routing kind.
extension _ClipKindResolver on ClipboardSnapshot {
  _ClipKind get _kind {
    if (isText) return _ClipKind.text;
    if (isImage) return _ClipKind.image;
    if (isFile) return _ClipKind.file;
    return _ClipKind.empty;
  }
}
