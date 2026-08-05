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
// Persistence: this first slice holds the backlog in memory. Surviving a
// process restart is the app layer's concern — it can snapshot [pending]
// into [LocalStore] and re-enqueue on startup. The in-memory implementation
// keeps the kernel framework-free and the contract focused on ordering
// semantics, which is what AC-T11-3 verifies.
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:async';

import '../../domain/usecases/push_clip.dart';
import '../../data/models/messages/push_clip_payload.dart';

/// Push function injected into [OfflineQueue.drain]. In production this is
/// `pushClipUseCase.push`; tests pass a fake. Kept as a typedef (not a
/// PushClipUseCase reference) so the queue depends on the *contract* of
/// pushing, not the concrete use case (DIP).
typedef PushFn = Future<PushClipResult> Function(PushClipPayload payload);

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
  /// Creates an empty offline queue.
  OfflineQueue();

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
  void enqueue(PushClipPayload payload) {
    _pending.add(payload);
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

    return OfflineDrainResult(drained: drained, failed: failed);
  }

  /// Removes all pending payloads from the queue (e.g. on user sign-out).
  void clear() {
    _pending.clear();
  }
}
