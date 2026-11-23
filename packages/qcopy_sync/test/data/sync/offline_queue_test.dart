// T-11 RED: contract tests for OfflineQueue (offline PUSH_CLIP backlog +
// reconnect replay). Tech spec §3.10 / contract §5.2 (DUP_PUSH discard,
// BR-T07).
//
// Seam under test: the public `OfflineQueue` contract (enqueue / drain). We
// inject a fake push function and verify ordering, retention, and discard
// semantics — no real network, no PushClipUseCase concrete dependency.
//
// Covers:
// - AC-T11-3: payloads queued while offline are drained after reconnect in
//   ascending client_ts order; DUP_PUSH-duplicates are discarded (BR-T07);
//   failures remain queued for the next attempt.
import 'dart:async';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('OfflineQueue', () {
    late OfflineQueue queue;

    setUp(() {
      queue = OfflineQueue();
    });

    // ── AC-T11-3: enqueue while offline ─────────────────────────────────

    test('AC-T11-3: enqueue stores payloads and grows the queue length',
        () {
      expect(queue.length, 0);

      queue.enqueue(_payload(clientTs: 1000));
      queue.enqueue(_payload(clientTs: 2000));

      expect(queue.length, 2);
      expect(queue.pending, hasLength(2));
    });

    test('AC-T11-3: pending exposes an unmodifiable snapshot', () {
      queue.enqueue(_payload(clientTs: 1000));

      final snapshot = queue.pending;
      expect(() => snapshot.add(_payload(clientTs: 999)), throwsUnsupportedError);
    });

    // ── AC-T11-3: ascending client_ts drain order ──────────────────────

    test(
      'AC-T11-3: drain sends queued payloads in ascending client_ts order '
      'regardless of enqueue order',
      () async {
        final callOrder = <int>[];
        final push = _recordingPush(callOrder, outcome: _accepted());

        // Enqueue deliberately out of order.
        queue.enqueue(_payload(clientTs: 3000));
        queue.enqueue(_payload(clientTs: 1000));
        queue.enqueue(_payload(clientTs: 2000));

        await queue.drain(push: push);

        expect(callOrder, [1000, 2000, 3000]);
      },
    );

    test('AC-T11-3: drain on empty queue is a no-op', () async {
      final callOrder = <int>[];
      final result = await queue.drain(push: _recordingPush(callOrder));

      expect(callOrder, isEmpty);
      expect(result.drained, isEmpty);
      expect(result.failed, isEmpty);
      expect(queue.length, 0);
    });

    // ── AC-T11-3 + BR-T07: successful / DUP_PUSH drained & removed ─────

    test(
      'AC-T11-3: successfully pushed payloads are removed from the queue',
      () async {
        queue.enqueue(_payload(clientTs: 1000));
        queue.enqueue(_payload(clientTs: 2000));

        final result = await queue.drain(push: _alwaysAccepted);

        expect(result.drained, hasLength(2));
        expect(result.failed, isEmpty);
        expect(queue.length, 0);
      },
    );

    test(
      'AC-T11-3 / BR-T07: DUP_PUSH-duplicate payloads are discarded from '
      'the queue (counted as drained, not failed)',
      () async {
        queue.enqueue(_payload(clientTs: 1000));

        final result = await queue.drain(push: _alwaysDuplicate);

        // Duplicate is treated as "processed" — removed from queue.
        expect(result.drained, hasLength(1));
        expect(result.failed, isEmpty);
        expect(queue.length, 0);
      },
    );

    // ── AC-T11-3: failures stay queued for retry ───────────────────────

    test(
      'AC-T11-3: payloads whose push throws remain in the queue for the '
      'next reconnect attempt',
      () async {
        queue.enqueue(_payload(clientTs: 1000));
        queue.enqueue(_payload(clientTs: 2000));
        queue.enqueue(_payload(clientTs: 3000));

        // Middle payload fails (e.g. QUOTA_EXCEEDED); others succeed.
        final push = _selectivePush(failAt: 2000);

        final result = await queue.drain(push: push);

        // The two successful ones drained; the failed one stayed.
        expect(result.drained, hasLength(2));
        expect(result.failed, hasLength(1));
        expect(result.failed.first.clientTs, 2000);
        expect(queue.length, 1);
        expect(queue.pending.single.clientTs, 2000);
      },
    );

    test(
      'AC-T11-3: drain preserves ascending client_ts order across retries '
      'for the remaining backlog',
      () async {
        // First drain: 1000 succeeds, 2000 fails, 3000 succeeds.
        queue.enqueue(_payload(clientTs: 1000));
        queue.enqueue(_payload(clientTs: 2000));
        queue.enqueue(_payload(clientTs: 3000));
        await queue.drain(push: _selectivePush(failAt: 2000));
        expect(queue.pending.single.clientTs, 2000);

        // Enqueue another offline payload before the next reconnect.
        queue.enqueue(_payload(clientTs: 1500));

        final callOrder = <int>[];
        await queue.drain(push: _recordingPush(callOrder, outcome: _accepted()));

        // Remaining backlog is drained in ascending client_ts order.
        expect(callOrder, [1500, 2000]);
        expect(queue.length, 0);
      },
    );

    // ── Offline mode: enqueue identity collapse ─────────────────────────
    // The session parks OFFLINE / STREAM_CLOSED sends before throwing, and
    // the watcher's failure path enqueues every push failure — the same copy
    // legitimately reaches enqueue twice. The queue must hold it once.

    test(
      'enqueue collapses a payload the other arm already parked '
      '(same dedup_hash + client_ts identity)',
      () {
        final payload = _payload(clientTs: 1000);
        queue.enqueue(payload);
        queue.enqueue(payload); // watcher failure path re-parks the same copy

        expect(queue.length, 1);
      },
    );

    test(
      'enqueue collapse is keyed by (dedup_hash, client_ts) only — '
      'different content still queues',
      () {
        queue.enqueue(_payload(clientTs: 1000));
        queue.enqueue(
            _payload(clientTs: 1000, text: 'other', hash: 'hash-other'));

        expect(queue.length, 2);
      },
    );

    test(
      'a drained identity may be parked again (collapse follows the live '
      'backlog, not a stale set)',
      () async {
        final payload = _payload(clientTs: 1000);
        queue.enqueue(payload);
        await queue.drain(push: _alwaysAccepted);
        expect(queue.length, 0);

        queue.enqueue(payload); // re-parked after a later STREAM_CLOSED

        expect(queue.length, 1);
      },
    );
  });
}

// ── Helpers ────────────────────────────────────────────────────────────────

PushClipPayload _payload({
  required int clientTs,
  String? text,
  String? hash,
}) {
  return PushClipPayload(
    type: ClipType.text,
    body: ClipBody(text: text ?? 'msg-$clientTs'),
    sourceDevice: 'device-A',
    sourceApp: 'com.qcopy.desktop',
    clientTs: clientTs,
    dedupHash: hash ?? 'hash-$clientTs',
  );
}

PushClipResult _accepted({int serverTs = 9999}) =>
    PushClipResult(accepted: true, duplicate: false, serverTs: serverTs);

PushClipResult _duplicate({int serverTs = 9999}) => PushClipResult(
      accepted: false,
      duplicate: true,
      serverTs: serverTs,
      code: 'DUP_PUSH',
    );

Future<PushClipResult> Function(PushClipPayload) _recordingPush(
  List<int> callOrder, {
  PushClipResult? outcome,
}) {
  return (p) async {
    callOrder.add(p.clientTs);
    return outcome ?? _accepted();
  };
}

Future<PushClipResult> Function(PushClipPayload) get _alwaysAccepted =>
    (p) async => _accepted();

Future<PushClipResult> Function(PushClipPayload) get _alwaysDuplicate =>
    (p) async => _duplicate();

Future<PushClipResult> Function(PushClipPayload) _selectivePush(
        {required int failAt}) =>
    (p) async {
      if (p.clientTs == failAt) {
        throw PushClipException(code: 'QUOTA_EXCEEDED');
      }
      return _accepted();
    };
