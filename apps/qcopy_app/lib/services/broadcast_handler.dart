// Desktop broadcast-receive orchestration service (T-18 / US-T06).
//
// This is the US-T06 resident service described in tech spec §5. It wires the
// incoming transport stream to platform capabilities:
//
//   transport.incoming BROADCAST_CLIP
//     → DedupGuard.shouldSkip suppresses broadcast-loop duplicates (BR-T02)
//     → DedupGuard.markSeen prevents ClipboardWatcher re-push (breaks loop)
//     → route by ClipType:
//         text    → ClipboardInterface.writeText (silent, BR-T03)
//         image   → mark-seen + optional Toast (binary write is interface-
//                    limited; see open issue)
//         file_*  → NotificationInterface.notifyFile (BR-T03)
//
// Multiple file broadcasts arriving in a burst (online or during SYNC_BATCH
// offline recovery) are merged into a single summary notification (AC-T18-5).
//
// Dependencies are all abstractions (DIP/LoD): the handler never reaches into
// the codec, the transport implementation, or the platform layer directly. It
// is a pure orchestrator (SRP) — it decides *what* to do with a broadcast,
// not *how* bytes reach the OS notification center.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Outcome of processing a single BROADCAST_CLIP message.
enum BroadcastResult {
  /// Text content was written to the system clipboard.
  writtenToClipboard,

  /// A file notification was enqueued (will be flushed by the merge timer).
  notified,

  /// Suppressed by the dedup guard (anti-loop, BR-T02).
  skipped,

  /// Content was empty or invalid — no action taken.
  ignored,

  /// An unexpected error occurred during processing.
  error,
}

/// Optional transient toast callback fired on text/image receipt.
typedef ToastCallback = void Function(String message);

/// Default merge window for batching file notifications.
///
/// When file broadcasts arrive in quick succession (real-time burst or
/// SYNC_BATCH replay), the handler waits this long before flushing. A single
/// file arriving in isolation is shown after this short delay; multiple files
/// are merged into one summary notification (AC-T18-5).
@visibleForTesting
const Duration kDefaultFileMergeWindow = Duration(milliseconds: 300);

/// Orchestrates the receive-to-clipboard / receive-to-notification pipeline
/// (US-T06 / BR-T02 / BR-T03).
///
/// Subscribe to [incoming] via [start]; each BROADCAST_CLIP is processed
/// through the dedup → route chain. File notifications are batched within a
/// short merge window and flushed as a single notification (or a merged
/// summary for bursts). Call [stop] to cancel the subscription.
class BroadcastHandler {
  /// Creates a broadcast handler.
  ///
  /// All collaborators are required (DIP): the handler owns no state beyond
  /// the stream subscription, the pending-file list, and the merge timer.
  BroadcastHandler({
    required Stream<MessageEnvelope> incoming,
    required ClipboardInterface clipboard,
    required NotificationInterface notification,
    required DedupGuard dedupGuard,
    required Sha256Hasher hasher,
    Duration fileMergeWindow = kDefaultFileMergeWindow,
    ToastCallback? onToast,
    ClipLedger? ledger,
    Future<void> Function(RecentItem item)? autoFetchImage,
  })  : _incoming = incoming,
        _clipboard = clipboard,
        _notification = notification,
        _dedupGuard = dedupGuard,
        _hasher = hasher,
        _fileMergeWindow = fileMergeWindow,
        _onToast = onToast,
        _ledger = ledger,
        _autoFetchImage = autoFetchImage;

  final Stream<MessageEnvelope> _incoming;
  final ClipboardInterface _clipboard;
  final NotificationInterface _notification;
  final DedupGuard _dedupGuard;
  final Sha256Hasher _hasher;
  final Duration _fileMergeWindow;
  final ToastCallback? _onToast;

  /// When set, an accepted broadcast is mirrored into the local cache + live
  /// feed so open surfaces (assistant chat) show the received clip in place.
  final ClipLedger? _ledger;

  /// Pulls the content of a landed image that arrived without inline bytes
  /// (the hub keeps file content in a blob). Null leaves the handler
  /// transfer-free; the chat then shows the file card until the user pulls.
  final Future<void> Function(RecentItem item)? _autoFetchImage;

  StreamSubscription<MessageEnvelope>? _subscription;
  bool _running = false;

  /// Result of the most recently processed broadcast (visible for testing).
  BroadcastResult? lastResult;

  /// Pending file notifications awaiting merge flush.
  final List<_PendingFile> _pendingFiles = [];
  Timer? _mergeTimer;

  /// Whether the handler is currently subscribed to the incoming stream.
  bool get isRunning => _running;

  /// Number of file notifications awaiting merge flush.
  int get pendingFileCount => _pendingFiles.length;

  /// Starts processing incoming BROADCAST_CLIP messages.
  ///
  /// Idempotent: calling [start] while already running is a no-op.
  void start() {
    if (_running) return;
    _running = true;
    _subscription = _incoming.listen(_handleEnvelope);
  }

  /// Stops processing incoming messages and cancels any pending merge timer.
  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _mergeTimer?.cancel();
    _mergeTimer = null;
    _running = false;
  }

  /// Handles a single incoming envelope, filtering for BROADCAST_CLIP.
  ///
  /// Non-BROADCAST_CLIP messages are silently ignored. Decode errors in the
  /// stream layer appear as typed envelopes only when the type is known;
  /// unknown types never reach this handler.
  void _handleEnvelope(MessageEnvelope env) {
    if (env.type != MessageType.broadcastClip) return;

    final payload = env.payload;
    if (payload is! BroadcastClipPayload) return;

    // Fire-and-forget: process asynchronously without blocking the stream.
    handleBroadcast(payload).catchError((Object _) {
      // Swallowed: infrastructure errors (hashing, clipboard I/O) are
      // non-retryable here. The handler stays alive for the next broadcast.
      lastResult = BroadcastResult.error;
      return BroadcastResult.error;
    });
  }

  /// Processes a single BROADCAST_CLIP payload through the full pipeline.
  ///
  /// Public so batch-replay callers (SYNC_BATCH) can feed records directly
  /// without going through the stream.
  Future<BroadcastResult> handleBroadcast(
      BroadcastClipPayload payload) async {
    final hash = await _resolveHash(payload);

    // Anti-loop: skip if this hash was recently seen (BR-T02 / BR-M04).
    if (_dedupGuard.shouldSkip(hash)) {
      lastResult = BroadcastResult.skipped;
      return BroadcastResult.skipped;
    }

    // Contract §2.6 掉线补推: the hub replays offline-period records as
    // plain BROADCAST_CLIP frames (at-least-once). A record already landed
    // here must stay fully silent — no clipboard write, toast, notification
    // or image fetch. Text also checks the content hash so a receipt stored
    // under the fallback key still matches a replay carrying the wire hint.
    final contentHashForLanded = payload.type == ClipType.text
        ? await _hasher.hashBytes(utf8.encode(payload.body.text ?? ''))
        : null;
    var landedKey = (await _ledger?.hasLanded(hash) ?? false) ? hash : null;
    if (landedKey == null &&
        payload.type == ClipType.text &&
        contentHashForLanded != null &&
        contentHashForLanded != hash) {
      if (await _ledger?.hasLanded(contentHashForLanded) ?? false) {
        landedKey = contentHashForLanded;
      }
    }
    if (landedKey != null) {
      // 2026-12 用户报告「本地存在 001,远端重新发送 001,左侧看不到」:
      // 已落库内容也可能是对端的实时重发 —— payload.clientTs 比已落库行
      // 新,就是一条新消息,必须重新落地(写剪贴板 + 抬行喂页面)。原样
      // 重放(掉线补推,clientTs 与行相同)仍保持静默,否则重连回放会
      // 刷屏改剪贴板。时间戳缺读不出 → 保守静默(旧行为)。
      final recordedAt = await _ledger?.landedClientTs(landedKey);
      final freshResend = recordedAt != null && payload.clientTs > recordedAt;
      if (!freshResend) {
        lastResult = BroadcastResult.skipped;
        return BroadcastResult.skipped;
      }
      // Fall through: the fresh re-send materializes like any new message —
      // but re-lands under the LANDED key (markSeen below keeps the watcher
      // from re-pushing what we write; landing under the wire hint instead
      // would duplicate the row — the 异 key 两条 trap).
    }

    // Mark seen so the ClipboardWatcher detecting the new clipboard content
    // does not re-push it (breaks the broadcast loop). Both keys: the
    // watcher hashes the CONTENT, the wire hint may differ — an unmarked
    // content key would let the watcher re-push what we just wrote.
    _dedupGuard.markSeen(hash);
    if (contentHashForLanded != null && contentHashForLanded != hash) {
      _dedupGuard.markSeen(contentHashForLanded);
    }
    // A fresh re-send of landed content re-lands under the LANDED key, so
    // the row updates in place (bumped) instead of duplicating under the
    // wire hint (the 异 key 两条 trap).
    final recordHash = landedKey ?? hash;

    switch (payload.type) {
      case ClipType.text:
        final result = await _handleText(payload);
        await _ledgerRecord(payload, recordHash, result);
        return result;
      case ClipType.image:
        final result = await _handleImage(payload);
        await _ledgerRecord(payload, recordHash, result);
        return result;
      case ClipType.fileSmall:
      case ClipType.fileLarge:
        _enqueueFileNotification(payload);
        lastResult = BroadcastResult.notified;
        await _ledgerRecord(payload, recordHash, BroadcastResult.notified);
        return BroadcastResult.notified;
    }
  }

  /// Mirrors an accepted broadcast into the ledger (cache + live feed).
  ///
  /// Skipped / ignored / failed receipts are not recorded — only content
  /// that actually materialized on this device. Image clips carry their
  /// preview bytes (wire thumbnail, or the inline payload of an image/*)
  /// so the chat bubble can render the real picture.
  Future<void> _ledgerRecord(
    BroadcastClipPayload payload,
    String hash,
    BroadcastResult result,
  ) async {
    final ledger = _ledger;
    if (ledger == null) return;
    if (result != BroadcastResult.writtenToClipboard &&
        result != BroadcastResult.notified) {
      return;
    }
    final item = RecentItem(
      dedupHash: hash,
      type: switch (payload.type) {
        ClipType.text => ClipItemType.text,
        ClipType.image => ClipItemType.image,
        ClipType.fileSmall => ClipItemType.fileSmall,
        ClipType.fileLarge => ClipItemType.fileLarge,
      },
      payload: FileMetadata.encodeClipPayload(payload.type, payload.body),
      serverTs: payload.serverTs,
      clientTs: payload.clientTs,
      sourceDevice: payload.sourceDevice,
      sourceApp: payload.sourceApp,
      // T-12: a clip the hub already favorited lands favorited (E16).
      pinned: payload.pinned,
      // Hub-authoritative: pinned → synced; unpinned → no difference.
    );
    final preview = imagePreviewOfClip(payload);
    await ledger.record(item, preview: preview);

    // Same rule as the mobile pipeline: a picture that arrived as a storage
    // key is pulled, so the chat shows the image instead of a download row.
    final pull = _autoFetchImage;
    if (pull != null && preview == null && isImageShapedClip(item)) {
      unawaited(pull(item).catchError((Object error) {
        logPipeline('broadcast.in',
            'image auto-fetch failed hash=$hash: $error');
      }));
    }
  }

  /// Processes a batch of records from SYNC_BATCH replay (AC-T18-5).
  ///
  /// Each record is processed through [handleBroadcast]; after all records
  /// are processed, pending file notifications are flushed as a single merged
  /// summary. This avoids spamming the user with N individual notifications
  /// when recovering from an offline period.
  Future<List<BroadcastResult>> handleSyncBatchRecords(
      List<BroadcastClipPayload> records) async {
    final results = <BroadcastResult>[];
    for (final record in records) {
      results.add(await handleBroadcast(record));
    }
    // Force-flush any accumulated file notifications as a merged summary.
    await flushMergedFileNotifications();
    return results;
  }

  /// Handles a text broadcast: silent clipboard write (BR-T03).
  Future<BroadcastResult> _handleText(BroadcastClipPayload payload) async {
    final text = payload.body.text;
    if (text == null || text.isEmpty) {
      lastResult = BroadcastResult.ignored;
      return BroadcastResult.ignored;
    }
    _clipboard.writeText(text);
    _onToast?.call(text);
    lastResult = BroadcastResult.writtenToClipboard;
    return BroadcastResult.writtenToClipboard;
  }

  /// Handles an image broadcast.
  ///
  /// The current [ClipboardInterface] only supports [writeText] (T-17), so
  /// binary image data cannot be written to the clipboard. The handler still
  /// marks the hash seen (preventing the ClipboardWatcher re-push loop) and
  /// fires an optional toast. A future interface extension (writeImage) will
  /// enable silent clipboard writes for images — see open issue.
  Future<BroadcastResult> _handleImage(BroadcastClipPayload payload) async {
    _onToast?.call('image');
    lastResult = BroadcastResult.writtenToClipboard;
    return BroadcastResult.writtenToClipboard;
  }

  /// Enqueues a file notification, starting or extending the merge window.
  void _enqueueFileNotification(BroadcastClipPayload payload) {
    final filename = payload.body.filename ?? 'file';
    final storageKey = payload.body.storageKey;

    _pendingFiles.add(_PendingFile(
      title: filename,
      body: filename,
      storageKey: storageKey,
    ));

    // Reset the merge timer: if more file broadcasts arrive within the
    // window they are added to the pending list. When the timer finally
    // fires, all pending files are flushed as one (merged) notification.
    _mergeTimer?.cancel();
    _mergeTimer = Timer(_fileMergeWindow, () {
      // Fire-and-forget flush; errors are non-retryable.
      flushMergedFileNotifications().catchError((Object _) {});
    });
  }

  /// Flushes all pending file notifications.
  ///
  /// If a single file is pending, shows one individual notification. If
  /// multiple files accumulated during the merge window, shows a single
  /// merged summary notification (AC-T18-5).
  Future<void> flushMergedFileNotifications() async {
    _mergeTimer?.cancel();
    _mergeTimer = null;

    if (_pendingFiles.isEmpty) return;

    if (_pendingFiles.length == 1) {
      final f = _pendingFiles.single;
      await _notification.notifyFile(
        title: f.title,
        body: f.body,
        storageKey: f.storageKey,
      );
    } else {
      final count = _pendingFiles.length;
      final names = _pendingFiles.map((f) => f.title).join(', ');
      await _notification.notifyFile(
        title: '$count',
        body: names,
      );
    }

    _pendingFiles.clear();
  }

  /// Resolves the dedup hash for [payload].
  ///
  /// Prefers the [BroadcastClipPayload.dedupHash] from the wire (set by the
  /// source device). Falls back to computing sha256 from the inline content
  /// so the anti-loop guard works even when the source omits the hint.
  Future<String> _resolveHash(BroadcastClipPayload payload) async {
    if (payload.dedupHash != null && payload.dedupHash!.isNotEmpty) {
      return payload.dedupHash!;
    }

    switch (payload.type) {
      case ClipType.text:
        return _hasher.hashBytes(utf8.encode(payload.body.text ?? ''));
      case ClipType.image:
        final thumb = payload.body.thumbnailB64;
        if (thumb != null && thumb.isNotEmpty) {
          return _hasher.hashBytes(base64Decode(thumb));
        }
        return payload.body.fullStorageKey ?? payload.recordId;
      case ClipType.fileSmall:
        final data = payload.body.dataB64;
        if (data != null && data.isNotEmpty) {
          return _hasher.hashBytes(base64Decode(data));
        }
        return payload.recordId;
      case ClipType.fileLarge:
        return payload.body.storageKey ?? payload.recordId;
    }
  }
}

/// A pending file notification awaiting merge flush.
class _PendingFile {
  _PendingFile({
    required this.title,
    required this.body,
    this.storageKey,
  });

  final String title;
  final String body;
  final String? storageKey;
}
