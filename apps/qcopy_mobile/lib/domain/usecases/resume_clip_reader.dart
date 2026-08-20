/// US-T04 instant-read use case ("开 App 即读") — T-30 / M4.
///
/// When the app returns to the foreground the lifecycle observer (see
/// `services/app_lifecycle_observer.dart`) calls [ResumeClipReader
/// .readAndPush]. This use case:
///
///   1. reads the system clipboard asynchronously (text only in v1.1,
///      assumption A-ARCH-3 — images/files enter through the share menu);
///   2. hashes the text (contract §4.3.1 sha256) and dedups against
///      * the kernel [DedupGuard] window (BR-T02 anti-loop), and
///      * the server latest, proxied by the local most-recent item
///        (AC-T30-2);
///   3. pushes a `PUSH_CLIP` text payload through the sync session
///      ([MobileSyncSession.push], T-28 seam);
///   4. on an accepted ACK inserts the item into the local recent list
///      ("入列") and returns it as [ResumeReadResult.newItem] — the signal
///      the assistant list consumes for its staggered entrance animation
///      (A10: list animation only, never a Toast).
///
/// Every failure mode is a value, never a thrown exception: the caller
/// (lifecycle observer) has no user-facing recovery path, so outcomes like
/// an empty clipboard, an offline queueing or a hub rejection are surfaced
/// through [ResumeReadOutcome] instead.
///
/// Depends only on abstractions (DIP): the async clipboard read, the kernel
/// [LocalStore], the push function and [DedupGuard] are all injected, which
/// keeps this class framework-free and unit-testable with fakes.
library;

import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';

/// Async clipboard read seam (bound to `AndroidClipboard.readLatest`, T-26).
///
/// Returns null when the system clipboard holds no usable text.
typedef ReadLatestClipboard = Future<ClipboardSnapshot?> Function();

/// Push seam (bound to `MobileSyncSession.push`, T-28).
typedef PushClip = Future<PushClipResult> Function(PushClipPayload payload);

/// How one instant-read attempt ended.
enum ResumeReadOutcome {
  /// New content was pushed and the hub accepted it; the result's
  /// [ResumeReadResult.newItem] carries the inserted item for the
  /// staggered entrance (A10).
  pushed,

  /// The content hash matches the server latest (or the dedup window / a
  /// hub DUP_PUSH): nothing new, nothing animated.
  duplicate,

  /// The clipboard holds no text at all (AC-T30-2 "空剪贴板不动").
  emptyClipboard,

  /// The clipboard holds non-text content — out of v1.1 scope (A-ARCH-3).
  unsupportedContent,

  /// The clipboard read itself failed (platform channel error).
  readFailed,

  /// The push hit an offline / dead-stream session; the payload is parked
  /// in the session's offline queue for the next drain (BR-T07).
  queuedOffline,

  /// The hub rejected the push for a business reason (e.g. QUOTA_EXCEEDED).
  pushRejected,
}

/// Result of one [ResumeClipReader.readAndPush] attempt.
class ResumeReadResult {
  const ResumeReadResult({
    required this.outcome,
    this.sha256,
    this.reason,
    this.pushResult,
    this.newItem,
  });

  /// How the attempt ended.
  final ResumeReadOutcome outcome;

  /// sha256 hex of the read text (null when nothing was read).
  final String? sha256;

  /// PushClipException code for [ResumeReadOutcome.queuedOffline] /
  /// [ResumeReadOutcome.pushRejected], or the read error description for
  /// [ResumeReadOutcome.readFailed].
  final String? reason;

  /// Hub ACK details when a push was actually sent.
  final PushClipResult? pushResult;

  /// The locally inserted item for an accepted push — the assistant-list
  /// staggered-entrance signal (A10: animate the list, never a Toast).
  final RecentItem? newItem;

  @override
  String toString() =>
      'ResumeReadResult(outcome: $outcome, sha256: $sha256, reason: '
      '$reason, newItem: $newItem)';
}

/// Instant-read use-case contract (task interface).
///
/// Implemented by [ResumeClipReaderImpl]; the lifecycle observer depends on
/// this abstraction only (LoD).
abstract class ResumeClipReader {
  /// Reads the system clipboard once, dedups against the server latest and
  /// pushes when the content is new. Never throws.
  Future<ResumeReadResult> readAndPush();
}

/// Production [ResumeClipReader] assembled from kernel parts and the T-26 /
/// T-28 seams.
class ResumeClipReaderImpl implements ResumeClipReader {
  /// Creates the use case.
  ///
  /// [readLatest] is the async Android clipboard read; [localStore] both
  /// proxies the server latest (most recent item) and receives the insert
  /// for accepted pushes; [push] sends the PUSH_CLIP (offline queueing is
  /// owned by the session behind that seam); [dedupGuard] suppresses
  /// broadcast loops (BR-T02); [nowEpochMs] is the injectable wall clock
  /// behind `client_ts`.
  ResumeClipReaderImpl({
    required ReadLatestClipboard readLatest,
    required LocalStore localStore,
    required PushClip push,
    required DedupGuard dedupGuard,
    required String deviceId,
    required String sourceApp,
    int Function()? nowEpochMs,
  })  : _readLatest = readLatest,
        _localStore = localStore,
        _push = push,
        _dedupGuard = dedupGuard,
        _deviceId = deviceId,
        _sourceApp = sourceApp,
        _nowEpochMs = nowEpochMs ??
            (() => DateTime.now().millisecondsSinceEpoch);

  final ReadLatestClipboard _readLatest;
  final LocalStore _localStore;
  final PushClip _push;
  final DedupGuard _dedupGuard;
  final String _deviceId;
  final String _sourceApp;
  final int Function() _nowEpochMs;

  /// Transport-level codes that mean "parked in the offline queue" rather
  /// than "rejected" (mirrors MobileSyncSession.push semantics).
  static const _queuedCodes = {'OFFLINE', 'STREAM_CLOSED'};

  @override
  Future<ResumeReadResult> readAndPush() async {
    // 1. Read (text only — A-ARCH-3).
    final ClipboardSnapshot? snapshot;
    try {
      snapshot = await _readLatest();
    } catch (e) {
      return ResumeReadResult(
        outcome: ResumeReadOutcome.readFailed,
        reason: e.toString(),
      );
    }
    if (snapshot == null || snapshot.isEmpty) {
      return const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);
    }
    final text = snapshot.text;
    if (text == null) {
      // Image / file snapshots never surface via AndroidClipboard.readLatest
      // in v1.1; guard the seam anyway so the scope rule holds structurally.
      return const ResumeReadResult(
        outcome: ResumeReadOutcome.unsupportedContent,
      );
    }
    if (text.isEmpty) {
      return const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);
    }

    // 2. Hash + dedup (guard window first — cheapest, then server latest).
    final sha256 = await const Sha256Hasher().hashBytes(utf8.encode(text));
    if (_dedupGuard.shouldSkip(sha256)) {
      return ResumeReadResult(
        outcome: ResumeReadOutcome.duplicate,
        sha256: sha256,
      );
    }
    final latest = await _localStore.getRecent(1);
    if (latest.isNotEmpty && latest.first.dedupHash == sha256) {
      return ResumeReadResult(
        outcome: ResumeReadOutcome.duplicate,
        sha256: sha256,
      );
    }

    // 3. Push through the session (offline → the session enqueues).
    final clientTs = _nowEpochMs();
    final payload = PushClipPayload(
      type: ClipType.text,
      body: ClipBody(text: text),
      sourceDevice: _deviceId,
      sourceApp: _sourceApp,
      clientTs: clientTs,
      dedupHash: sha256,
    );
    final PushClipResult pushResult;
    try {
      pushResult = await _push(payload);
    } on PushClipException catch (e) {
      if (_queuedCodes.contains(e.code)) {
        // BR-T07: the session parked the payload; suppress an immediate
        // re-read of the same text for the guard window so rapid
        // foreground toggles cannot pile duplicates into the queue.
        _dedupGuard.markSeen(sha256);
        return ResumeReadResult(
          outcome: ResumeReadOutcome.queuedOffline,
          sha256: sha256,
          reason: e.code,
        );
      }
      return ResumeReadResult(
        outcome: ResumeReadOutcome.pushRejected,
        sha256: sha256,
        reason: e.code,
      );
    }

    _dedupGuard.markSeen(sha256);

    final item = RecentItem(
      dedupHash: sha256,
      type: ClipItemType.text,
      payload: text,
      serverTs: pushResult.serverTs,
      clientTs: clientTs,
      sourceDevice: _deviceId,
      sourceApp: _sourceApp,
    );
    // 入列: persist locally so the next resume (even after a restart)
    // dedups against this item, and the assistant list shows it.
    await _localStore.upsert(item);

    if (pushResult.duplicate) {
      // Hub DUP_PUSH: the content is already there — persist for local
      // consistency, but no new-item hint (A10 animates only new content).
      return ResumeReadResult(
        outcome: ResumeReadOutcome.duplicate,
        sha256: sha256,
        pushResult: pushResult,
      );
    }
    return ResumeReadResult(
      outcome: ResumeReadOutcome.pushed,
      sha256: sha256,
      pushResult: pushResult,
      newItem: item,
    );
  }
}
