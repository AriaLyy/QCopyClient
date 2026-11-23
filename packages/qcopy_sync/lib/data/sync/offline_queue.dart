// T-11 / T-F09: Offline PUSH_CLIP backlog + reconnect replay.
// Tech spec §3.10 / contract §5.2 (DUP_PUSH discard, BR-T07).
//
// While the transport is disconnected, the ClipboardWatcher cannot send
// PUSH_CLIP. Instead it enqueues each pending payload here; once the
// connection state machine returns to `online`, [OfflineQueue.drain] replays
// the backlog in ascending client_ts order so the hub receives them in the
// order the user produced them.
//
// On replay:
// - Accepted pushes and DUP_PUSH duplicates are removed from the queue (the
//   hub already has them).
// - Failures (PushClipException: QUOTA_EXCEEDED, transport error, …) remain
//   queued so the next reconnect attempt can retry them.
//
// Persistence (T-F09「待发消息持久化」): when the host wires the optional
// snapshot seams below, every queue mutation (enqueue / drain removal /
// clear) rewrites a compact JSON list of the pending payloads through the
// injected store — the kernel [LocalStore] snapshot slot in production — and
// [restore] rehydrates a fresh queue from it before the first drain. A killed
// process therefore loses nothing queued; a snapshot the queue cannot decode
// degrades to an empty backlog (BR-T07 ordering stays owned by [drain]).
// Without the seams the queue stays in-memory, exactly as before.
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:async';
import 'dart:convert';

import '../../domain/usecases/push_clip.dart';
import '../../data/models/messages/push_clip_payload.dart';

/// Push function injected into [OfflineQueue.drain]. In production this is
/// `pushClipUseCase.push`; tests pass a fake. Kept as a typedef (not a
/// PushClipUseCase reference) so the queue depends on the *contract* of
/// pushing, not the concrete use case (DIP).
typedef PushFn = Future<PushClipResult> Function(PushClipPayload payload);

/// Reads the persisted snapshot blob (compact JSON list of payloads), or
/// null when nothing was persisted. Wired to the [LocalStore] snapshot slot.
typedef QueueSnapshotLoader = Future<String?> Function();

/// Persists the snapshot blob (null clears it). Wired to the [LocalStore]
/// snapshot slot.
typedef QueueSnapshotSaver = Future<void> Function(String? json);

/// Outcome of an [OfflineQueue.drain] pass.
class OfflineDrainResult {
  const OfflineDrainResult({
    required this.drained,
    required this.failed,
  });

  /// Payloads successfully replayed (accepted OR duplicate) and removed
  /// from the queue, in the order they were sent.
  final List<PushClipPayload> drained;

  /// Payloads whose [PushFn] threw and therefore remain queued for the next
  /// reconnect attempt, in the order they were attempted.
  final List<PushClipPayload> failed;

  @override
  String toString() =>
      'OfflineDrainResult(drained: ${drained.length}, failed: '
      '${failed.length})';
}

/// In-memory backlog of PUSH_CLIP payloads produced while offline, drained
/// in ascending client_ts order on reconnect (tech spec §3.10).
///
/// The queue is single-purpose (SRP): it owns ordering, retention, and
/// discard semantics. It performs no network I/O itself — that is delegated
/// to the injected [PushFn] during [drain].
class OfflineQueue {
  /// Creates an offline queue.
  ///
  /// [loadSnapshot] / [saveSnapshot] wire the persistence seams (T-F09).
  /// When both are supplied every mutation persists the backlog and
  /// [restore] rehydrates it; when omitted (or partially — the saver alone
  /// cannot make a fresh process recover) the queue stays memory-only.
  OfflineQueue({QueueSnapshotLoader? loadSnapshot, QueueSnapshotSaver? saveSnapshot})
      : _loadSnapshot = loadSnapshot,
        _saveSnapshot = saveSnapshot;

  final QueueSnapshotLoader? _loadSnapshot;
  final QueueSnapshotSaver? _saveSnapshot;

  final List<PushClipPayload> _pending = <PushClipPayload>[];

  /// Number of payloads currently waiting to be sent.
  int get length => _pending.length;

  /// Whether the queue currently holds no pending payloads.
  bool get isEmpty => _pending.isEmpty;

  /// Whether the queue currently holds any pending payloads.
  bool get isNotEmpty => _pending.isNotEmpty;

  /// An unmodifiable snapshot of the pending payloads in insertion order.
  ///
  /// Use this to snapshot the backlog into a persistent store; mutate the
  /// queue only via [enqueue] / [drain].
  List<PushClipPayload> get pending => List.unmodifiable(_pending);

  /// Records [payload] for later replay while the transport is offline.
  ///
  /// Identity-collapse: a payload whose (dedup_hash, client_ts) identity is
  /// already pending is dropped. Both the session (which parks OFFLINE /
  /// STREAM_CLOSED sends before throwing) and the desktop watcher's failure
  /// path (which enqueues every push failure) legitimately enqueue the SAME
  /// copy — without the collapse the backlog counted it twice and [drain]
  /// pushed it twice (the hub answered the second with DUP_PUSH). Same
  /// identity as [restore]'s merge key, so runtime and rehydration agree.
  void enqueue(PushClipPayload payload) {
    final id = _identity(payload);
    for (final pending in _pending) {
      if (_identity(pending) == id) return; // already parked by the other arm
    }
    _pending.add(payload);
    _persist();
  }

  /// Rehydrates the backlog from the persisted snapshot (T-F09).
  ///
  /// Merge semantics: snapshot entries are appended unless an entry with the
  /// same (dedup_hash, client_ts) identity is already queued — so sends
  /// enqueued while a restore was in flight are never lost and a repeated
  /// [restore] cannot duplicate entries. [drain] owns replay ordering
  /// (ascending client_ts), so queue position is irrelevant. A null blob
  /// adds nothing; a blob the queue cannot decode degrades to a no-op
  /// (fail-open: a corrupt backlog must never wedge the session start).
  Future<void> restore() async {
    final loader = _loadSnapshot;
    if (loader == null) return;
    final String? raw;
    try {
      raw = await loader();
    } on Object {
      return; // store unreadable → nothing to add
    }
    if (raw == null) return;
    List<PushClipPayload> decoded;
    try {
      decoded = (jsonDecode(raw) as List<Object?>)
          .map((entry) =>
              PushClipPayload.fromJson((entry! as Map).cast<String, dynamic>()))
          .toList();
    } on Object {
      return; // corrupt / foreign snapshot: drop it (the next persist overwrites)
    }
    final knownIdentities = {
      for (final payload in _pending) _identity(payload),
    };
    for (final payload in decoded) {
      if (knownIdentities.add(_identity(payload))) {
        _pending.add(payload);
      }
    }
  }

  /// Content identity used to keep restore idempotent (dedup hash + client
  /// timestamp — the hub addresses the same clip by the same pair).
  static String _identity(PushClipPayload payload) =>
      '${payload.dedupHash ?? ''}|${payload.clientTs}';

  /// Rewrites the persisted snapshot after a queue mutation (best-effort:
  /// a store failure must not break the send path — the in-memory list stays
  /// authoritative for the running process and the next mutation retries).
  void _persist() {
    final saver = _saveSnapshot;
    if (saver == null) return;
    // Insertion order is the snapshot order; drain sorts its own copy. The
    // blob is frozen synchronously at mutation time so concurrent saves can
    // never write a newer list under an older blob.
    final blob = jsonEncode(
        [for (final payload in _pending) payload.toJson()]);
    unawaited(_persistBlob(saver, blob));
  }

  static Future<void> _persistBlob(
    QueueSnapshotSaver saver,
    String blob,
  ) async {
    try {
      await saver(blob);
    } on Object {
      // Persistence is best-effort (see _persist doc comment).
    }
  }

  /// Replays the backlog in ascending client_ts order via [push].
  ///
  /// For each payload (in sorted order): if [push] returns normally the
  /// payload is removed from the queue (accepted pushes and DUP_PUSH
  /// duplicates are both "processed" per BR-T07); if [push] throws the
  /// payload remains queued for the next reconnect. Iteration continues
  /// across failures so one bad payload does not block the rest of the
  /// backlog.
  Future<OfflineDrainResult> drain({required PushFn push}) async {
    // Sort a copy (not the underlying list) so a mid-drain failure leaves
    // the still-pending backlog in its original insertion order.
    final sorted = List<PushClipPayload>.from(_pending)
      ..sort((a, b) => a.clientTs.compareTo(b.clientTs));

    final drained = <PushClipPayload>[];
    final failed = <PushClipPayload>[];

    for (final payload in sorted) {
      try {
        await push(payload);
        drained.add(payload);
      } catch (_) {
        // Remains in _pending; surfaced in `failed` for telemetry.
        failed.add(payload);
      }
    }

    // Remove the successfully replayed payloads (identity equality — each
    // entry in `sorted` is the same instance held in `_pending`).
    for (final payload in drained) {
      _pending.remove(payload);
    }
    if (drained.isNotEmpty) _persist();

    return OfflineDrainResult(drained: drained, failed: failed);
  }

  /// Removes all pending payloads from the queue (e.g. on user sign-out).
  void clear() {
    _pending.clear();
    _persist();
  }
}
