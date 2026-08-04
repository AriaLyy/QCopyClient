// T-09 RED: contract tests for CursorReplay (incremental SYNC replay +
// CURSOR_OUT_OF_TTL full re-fetch). Tech spec §3.5 / contract §2.3 / §5.2.
//
// Seam under test: the public `CursorReplay.replay` contract. We mock
// [Transport] (queue SYNC_BATCH / ERROR responses per SYNC sent) and verify
// message sequencing, pagination, and TTL recovery — no real network.
//
// Covers:
// - AC-T09-2: SYNC{last_cursor} → SYNC_BATCH ascending, paged 100/batch,
//   has_more drives pagination to completion.
// - AC-T09-3: ERROR{CURSOR_OUT_OF_TTL, fatal:false} → cursor reset to 0,
//   full re-fetch.
import 'dart:async';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('CursorReplay', () {
    late FakeTransport transport;
    late CursorReplay replay;

    setUp(() {
      transport = FakeTransport();
      replay = CursorReplay();
    });

    // ── AC-T09-2: multi-batch pagination ────────────────────────────────

    test(
      'AC-T09-2: multi-batch SYNC_BATCH replayed in ascending order',
      () async {
        final batch1 = [
          _record(serverTs: 100, recordId: 'r1'),
          _record(serverTs: 200, recordId: 'r2'),
        ];
        final batch2 = [
          _record(serverTs: 300, recordId: 'r3'),
          _record(serverTs: 400, recordId: 'r4'),
        ];

        transport.enqueueSyncBatch(batch1, hasMore: true, nextCursor: 200);
        transport.enqueueSyncBatch(batch2, hasMore: false, nextCursor: 400);

        final result = await replay.replay(
          transport: transport,
          lastCursor: 50,
        );

        // All 4 records collected.
        expect(result.records, hasLength(4));

        // Ascending order preserved across batches.
        expect(
          result.records.map((r) => r['server_ts'] as int).toList(),
          [100, 200, 300, 400],
        );

        // Final cursor is the last next_cursor.
        expect(result.finalCursor, 400);

        // No TTL error occurred.
        expect(result.fullRefetchTriggered, isFalse);
      },
    );

    test(
      'AC-T09-2: two SYNC requests sent — first with last_cursor, '
      'second with next_cursor',
      () async {
        transport.enqueueSyncBatch([], hasMore: true, nextCursor: 150);
        transport.enqueueSyncBatch([], hasMore: false, nextCursor: 300);

        await replay.replay(transport: transport, lastCursor: 50);

        final syncs = transport.sentMessages
            .where((m) => m.type == MessageType.sync)
            .toList();
        expect(syncs, hasLength(2));

        final firstPayload = syncs[0].payload as SyncPayload;
        expect(firstPayload.lastCursor, 50);

        final secondPayload = syncs[1].payload as SyncPayload;
        expect(secondPayload.lastCursor, 150);
      },
    );

    test(
      'AC-T09-2: SYNC request includes limit=100 (page size)',
      () async {
        transport.enqueueSyncBatch([], hasMore: false, nextCursor: 0);

        await replay.replay(transport: transport, lastCursor: 0);

        final sync = transport.sentMessages
            .where((m) => m.type == MessageType.sync)
            .single;
        expect((sync.payload as SyncPayload).limit, 100);
      },
    );

    test(
      'AC-T09-2: single batch with has_more=false completes in one round',
      () async {
        transport.enqueueSyncBatch(
          [_record(serverTs: 100, recordId: 'r1')],
          hasMore: false,
          nextCursor: 100,
        );

        final result = await replay.replay(
          transport: transport,
          lastCursor: 0,
        );

        expect(result.records, hasLength(1));
        expect(result.finalCursor, 100);
        expect(result.fullRefetchTriggered, isFalse);

        final syncCount = transport.sentMessages
            .where((m) => m.type == MessageType.sync)
            .length;
        expect(syncCount, 1);
      },
    );

    test(
      'AC-T09-2: empty batch with has_more=false yields zero records',
      () async {
        transport.enqueueSyncBatch([], hasMore: false, nextCursor: 0);

        final result = await replay.replay(
          transport: transport,
          lastCursor: 999,
        );

        expect(result.records, isEmpty);
      },
    );

    // ── AC-T09-3: CURSOR_OUT_OF_TTL → full re-fetch ────────────────────

    test(
      'AC-T09-3: CURSOR_OUT_OF_TTL resets cursor to 0 and triggers full '
      're-fetch',
      () async {
        // First SYNC{5000} → ERROR{CURSOR_OUT_OF_TTL, fatal:false}
        transport.enqueueError('CURSOR_OUT_OF_TTL', fatal: false);
        // Second SYNC{0} → full batch
        transport.enqueueSyncBatch(
          [_record(serverTs: 100, recordId: 'r1')],
          hasMore: false,
          nextCursor: 100,
        );

        final result = await replay.replay(
          transport: transport,
          lastCursor: 5000,
        );

        expect(result.fullRefetchTriggered, isTrue);
        expect(result.records, hasLength(1));
        expect(result.records.first['record_id'], 'r1');
        expect(result.finalCursor, 100);
      },
    );

    test(
      'AC-T09-3: first SYNC uses stale cursor, second uses cursor=0',
      () async {
        transport.enqueueError('CURSOR_OUT_OF_TTL', fatal: false);
        transport.enqueueSyncBatch([], hasMore: false, nextCursor: 0);

        await replay.replay(transport: transport, lastCursor: 5000);

        final syncs = transport.sentMessages
            .where((m) => m.type == MessageType.sync)
            .toList();
        expect(syncs, hasLength(2));
        expect((syncs[0].payload as SyncPayload).lastCursor, 5000);
        expect((syncs[1].payload as SyncPayload).lastCursor, 0);
      },
    );

    test(
      'AC-T09-3: TTL error with fatal=true is not treated as cursor reset',
      () async {
        transport.enqueueError('CURSOR_OUT_OF_TTL', fatal: true);

        final result = await replay.replay(
          transport: transport,
          lastCursor: 5000,
        );

        // fatal=true should NOT trigger a silent full re-fetch.
        expect(result.fullRefetchTriggered, isFalse);
        expect(result.records, isEmpty);
        expect(result.success, isFalse);
      },
    );

    // ── Edge cases ──────────────────────────────────────────────────────

    test('transport stream closing mid-replay yields a failure result',
        () async {
      // No queued responses — emit a stream close instead.
      final f = replay.replay(transport: transport, lastCursor: 0);

      // Let the SYNC be sent and moveNext start awaiting.
      await _pump();
      await transport.closeStream();

      final result = await f;
      expect(result.success, isFalse);
    });

    test('unexpected ERROR code is surfaced as a failure', () async {
      transport.enqueueError('INTERNAL_ERROR', fatal: true);

      final result = await replay.replay(
        transport: transport,
        lastCursor: 0,
      );

      expect(result.success, isFalse);
      expect(result.fullRefetchTriggered, isFalse);
    });
  });
}

// ── Helpers ────────────────────────────────────────────────────────────────

Map<String, dynamic> _record({
  required int serverTs,
  required String recordId,
}) {
  return <String, dynamic>{
    'record_id': recordId,
    'server_ts': serverTs,
    'pinned': false,
    'payload': <String, dynamic>{'text': 'content-$recordId'},
  };
}

MessageEnvelope _pingEnvelope() {
  return MessageEnvelope(
    proto: 'v1',
    type: MessageType.ping,
    msgId: 'ping-1',
    ts: DateTime.now().millisecondsSinceEpoch,
    payload: const PingPongPayload(),
  );
}

Future<void> _pump({int iterations = 3}) async {
  for (var i = 0; i < iterations; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Fake [Transport] that auto-emits queued responses whenever a SYNC is sent.
///
/// Responses are dequeued in FIFO order, one per SYNC request.
class FakeTransport implements Transport {
  FakeTransport();

  final StreamController<MessageEnvelope> _controller =
      StreamController<MessageEnvelope>.broadcast();

  final List<MessageEnvelope> sentMessages = [];
  final List<MessageEnvelope> _responseQueue = [];

  /// Queues a SYNC_BATCH response to be emitted when the next SYNC is sent.
  void enqueueSyncBatch(
    List<Map<String, dynamic>> records, {
    required bool hasMore,
    required int nextCursor,
  }) {
    _responseQueue.add(MessageEnvelope(
      proto: 'v1',
      type: MessageType.syncBatch,
      msgId: _syntheticMsgId(),
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: SyncBatchPayload(
        records: records,
        hasMore: hasMore,
        nextCursor: nextCursor,
      ),
    ));
  }

  /// Queues an ERROR response.
  void enqueueError(String code, {required bool fatal}) {
    _responseQueue.add(MessageEnvelope(
      proto: 'v1',
      type: MessageType.error,
      msgId: _syntheticMsgId(),
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: ErrorPayload(
        code: code,
        reason: 'test reason',
        fatal: fatal,
      ),
    ));
  }

  /// Closes the incoming stream (simulates transport disconnect).
  Future<void> closeStream() async {
    await _controller.close();
  }

  @override
  Stream<MessageEnvelope> get incoming => _controller.stream;

  @override
  void send(MessageEnvelope msg) {
    sentMessages.add(msg);
    if (msg.type == MessageType.sync && _responseQueue.isNotEmpty) {
      final response = _responseQueue.removeAt(0);
      // Defer the add() to a microtask so it fires AFTER the caller has
      // reached `await iter.moveNext()`. Broadcast streams do not buffer
      // events — without this deferral, the event would be delivered while
      // StreamIterator has no pending moveNext() and would be lost.
      scheduleMicrotask(() => _controller.add(response));
    }
  }

  @override
  TransportStatus status = TransportStatus.connected;

  @override
  Future<void> connect(Uri uri) async {}

  @override
  Future<void> close() async {
    await _controller.close();
  }

  String _syntheticMsgId() => 'resp-${DateTime.now().microsecondsSinceEpoch}';
}
