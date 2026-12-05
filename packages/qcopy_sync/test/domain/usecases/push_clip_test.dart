// T-11 RED: contract tests for PushClipUseCase (send PUSH_CLIP + ACK handling).
// Tech spec §8 T-11 / contract §2.5 (ACK) / §5.2 (DUP_PUSH / QUOTA_EXCEEDED).
//
// Seam under test: the public `PushClipUseCase.push` contract. We mock
// [Transport] (queue ACK / ERROR responses per PUSH_CLIP sent) and verify
// message emission + cursor/dedup side-effects — no real network.
//
// Covers:
// - AC-T11-1: ACK accepted=true advances cursor + marks dedup;
//             ACK accepted=false code=DUP_PUSH discards (keeps original
//             server_ts, still advances cursor, still marks dedup).
// - AC-T11-2: ACK accepted=false code=QUOTA_EXCEEDED propagates an error.
import 'dart:async';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('PushClipUseCase', () {
    late FakeTransport transport;
    late DedupGuard dedupGuard;
    late List<int> cursorAdvances;
    late PushClipUseCase useCase;

    setUp(() {
      transport = FakeTransport();
      dedupGuard = DedupGuard();
      cursorAdvances = <int>[];
      useCase = PushClipUseCase(
        transport: transport,
        dedupGuard: dedupGuard,
        advanceCursor: cursorAdvances.add,
      );
    });

    // ── AC-T11-1: accepted=true ──────────────────────────────────────────

    test(
      'AC-T11-1: ACK accepted=true sends PUSH_CLIP, advances cursor to '
      'server_ts, and marks dedup',
      () async {
        const hash = 'sha256-aaa';
        transport.enqueueAck(
          serverTs: 5000,
          accepted: true,
          storageKey: 'storage-abc',
        );

        final result = await useCase.push(_textPayload(dedupHash: hash));

        // A PUSH_CLIP envelope was sent.
        final pushed = transport.sentMessages
            .where((m) => m.type == MessageType.pushClip)
            .single;
        expect(pushed.proto, 'v1');
        expect(pushed.payload, isA<PushClipPayload>());

        // Cursor advanced to the ACK server_ts.
        expect(cursorAdvances, [5000]);

        // Dedup guard recorded the hash.
        expect(dedupGuard.shouldSkip(hash), isTrue);

        // Result reflects acceptance.
        expect(result.accepted, isTrue);
        expect(result.duplicate, isFalse);
        expect(result.serverTs, 5000);
        expect(result.storageKey, 'storage-abc');
        expect(result.code, isNull);
      },
    );

    test('AC-T11-1: PUSH_CLIP envelope carries the supplied payload fields',
        () async {
      transport.enqueueAck(serverTs: 100, accepted: true);
      final payload = PushClipPayload(
        type: ClipType.fileSmall,
        body: const ClipBody(
          filename: 'report.pdf',
          mime: 'application/pdf',
          size: 2048,
          dataB64: 'AAAA',
        ),
        sourceDevice: 'dev-1',
        sourceApp: 'com.qcopy.desktop',
        clientTs: 9999,
        dedupHash: 'hash-xyz',
      );

      await useCase.push(payload);

      final sent = transport.sentMessages
          .where((m) => m.type == MessageType.pushClip)
          .single;
      final sentPayload = sent.payload as PushClipPayload;
      expect(sentPayload.type, ClipType.fileSmall);
      expect(sentPayload.sourceDevice, 'dev-1');
      expect(sentPayload.sourceApp, 'com.qcopy.desktop');
      expect(sentPayload.clientTs, 9999);
      expect(sentPayload.dedupHash, 'hash-xyz');
      expect(sentPayload.body.filename, 'report.pdf');
    });

    // ── AC-T11-1: DUP_PUSH ───────────────────────────────────────────────

    test(
      'AC-T11-1: ACK accepted=false code=DUP_PUSH advances cursor with the '
      'original server_ts and does NOT throw',
      () async {
        const hash = 'sha256-dup';
        transport.enqueueAck(
          serverTs: 7777,
          accepted: false,
          code: 'DUP_PUSH',
        );

        final result = await useCase.push(_textPayload(dedupHash: hash));

        // Cursor STILL advanced to the (original) server_ts.
        expect(cursorAdvances, [7777]);

        // Dedup still marked so the broadcast loop is suppressed.
        expect(dedupGuard.shouldSkip(hash), isTrue);

        // Result signals a duplicate, not an error.
        expect(result.accepted, isFalse);
        expect(result.duplicate, isTrue);
        expect(result.serverTs, 7777);
        expect(result.code, 'DUP_PUSH');
      },
    );

    // ── AC-T11-2: QUOTA_EXCEEDED ─────────────────────────────────────────

    test(
      'AC-T11-2: ACK accepted=false code=QUOTA_EXCEEDED throws '
      'PushClipException (error propagation)',
      () async {
        transport.enqueueAck(
          serverTs: 0,
          accepted: false,
          code: 'QUOTA_EXCEEDED',
        );

        await expectLater(
          useCase.push(_textPayload()),
          throwsA(
            isA<PushClipException>()
                .having((e) => e.code, 'code', 'QUOTA_EXCEEDED'),
          ),
        );

        // Cursor must NOT advance on a quota failure.
        expect(cursorAdvances, isEmpty);
      },
    );

    test(
      'AC-T11-2: ACK accepted=false code=SCHEMA_INVALID throws '
      'PushClipException',
      () async {
        transport.enqueueAck(
          serverTs: 0,
          accepted: false,
          code: 'SCHEMA_INVALID',
        );

        await expectLater(
          useCase.push(_textPayload()),
          throwsA(
            isA<PushClipException>()
                .having((e) => e.code, 'code', 'SCHEMA_INVALID'),
          ),
        );
      },
    );

    // ── Edge cases: non-ACK responses ────────────────────────────────────

    test('ERROR message instead of ACK surfaces a failure', () async {
      transport.enqueueError('MSG_TOO_LARGE', fatal: true);

      await expectLater(
        useCase.push(_textPayload()),
        throwsA(isA<PushClipException>()),
      );

      expect(cursorAdvances, isEmpty);
    });

    test('transport stream closing mid-await yields a failure', () async {
      final future = useCase.push(_textPayload());
      await _pump();
      await transport.closeStream();

      await expectLater(future, throwsA(isA<PushClipException>()));
      expect(cursorAdvances, isEmpty);
    });

    test('a silent hub surfaces as ACK_TIMEOUT instead of hanging forever',
        () async {
      // The unbounded ACK await was the "sending a large file freezes the UI"
      // root cause: no answer ever, so the caller's future never settled.
      final impatient = PushClipUseCase(
        transport: FakeTransport(),
        dedupGuard: DedupGuard(),
        advanceCursor: (_) {},
        ackTimeout: const Duration(milliseconds: 40),
      );

      await expectLater(
        impatient.push(_textPayload(dedupHash: 'sha-timeout')),
        throwsA(isA<PushClipException>()
            .having((e) => e.code, 'code', 'ACK_TIMEOUT')),
      );
    });

    // ── AC-T6-1: the reply is claimed by its echoed ts ───────────────────
    //
    // The hub answers every request with its ts echoed (protocol addendum
    // §1) and never echoes msg_id. Once favorites actually reach the hub, a
    // favorite's ACK can land while a push is waiting.

    test('push_ignores_an_ack_that_answers_another_request', () async {
      // A favorite's ACK: server_ts is 0 because it is no clock authority.
      // Taken as the push's own reply it would fake a success AND reset the
      // sync cursor to 0.
      transport.enqueueAck(
        serverTs: 0,
        accepted: true,
        foreignTs: 1700000000000,
      );
      transport.enqueueAck(serverTs: 5000, accepted: true);

      final result = await useCase.push(_textPayload(dedupHash: 'sha256-aaa'));

      expect(result.accepted, isTrue);
      expect(result.serverTs, 5000);
      expect(cursorAdvances, [5000]);
      expect(dedupGuard.shouldSkip('sha256-aaa'), isTrue);
    });

    test('push_ignores_a_non_fatal_error_that_answers_another_request',
        () async {
      transport.enqueueError(
        'INTERNAL',
        fatal: false,
        foreignTs: 1700000000000,
      );
      transport.enqueueAck(serverTs: 5000, accepted: true);

      final result = await useCase.push(_textPayload());

      expect(result.accepted, isTrue);
      expect(result.serverTs, 5000);
      expect(cursorAdvances, [5000]);
    });

    test('a_fatal_error_is_claimed_whatever_ts_it_carries', () async {
      // Fatal ends the session whichever request it answers; waiting for a
      // better-matched reply would only turn it into an ACK_TIMEOUT.
      transport.enqueueError(
        'MSG_TOO_LARGE',
        fatal: true,
        foreignTs: 1700000000000,
      );

      await expectLater(
        useCase.push(_textPayload()),
        throwsA(isA<PushClipException>()
            .having((e) => e.code, 'code', 'MSG_TOO_LARGE')),
      );
      expect(cursorAdvances, isEmpty);
    });
  });
}

// ── Helpers ────────────────────────────────────────────────────────────────

PushClipPayload _textPayload({String? dedupHash}) {
  return PushClipPayload(
    type: ClipType.text,
    body: const ClipBody(text: 'hello'),
    sourceDevice: 'device-A',
    sourceApp: 'com.qcopy.desktop',
    clientTs: 1000,
    dedupHash: dedupHash,
  );
}

Future<void> _pump({int iterations = 3}) async {
  for (var i = 0; i < iterations; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Fake [Transport] that auto-emits queued responses whenever a PUSH_CLIP is
/// sent. Mirrors the pattern in cursor_replay_test.dart.
///
/// Like the hub, a queued response echoes the request's `ts` unless it is
/// queued with [foreignTs] — a reply to some other request.
class FakeTransport implements Transport {
  FakeTransport();

  final StreamController<MessageEnvelope> _controller =
      StreamController<MessageEnvelope>.broadcast();

  final List<MessageEnvelope> sentMessages = [];
  final List<({MessageType type, MessagePayload payload, int? foreignTs})>
      _responseQueue = [];

  /// Queues an ACK response to be emitted when the next PUSH_CLIP is sent.
  void enqueueAck({
    required int serverTs,
    required bool accepted,
    String? storageKey,
    String? code,
    int? foreignTs,
  }) {
    _responseQueue.add((
      type: MessageType.ack,
      payload: AckPayload(
        serverTs: serverTs,
        accepted: accepted,
        storageKey: storageKey,
        code: code,
      ),
      foreignTs: foreignTs,
    ));
  }

  /// Queues an ERROR response.
  void enqueueError(String code, {required bool fatal, int? foreignTs}) {
    _responseQueue.add((
      type: MessageType.error,
      payload: ErrorPayload(
        code: code,
        reason: 'test reason',
        fatal: fatal,
      ),
      foreignTs: foreignTs,
    ));
  }

  /// Closes the incoming stream (simulates transport disconnect).
  Future<void> closeStream() async => _controller.close();

  @override
  Stream<MessageEnvelope> get incoming => _controller.stream;

  @override
  void send(MessageEnvelope msg) {
    sentMessages.add(msg);
    // Every queued reply comes out, in order, so a test can make a foreign
    // reply land before the push's own.
    if (msg.type == MessageType.pushClip) {
      while (_responseQueue.isNotEmpty) {
        final response = _responseQueue.removeAt(0);
        final envelope = MessageEnvelope(
          proto: 'v1',
          type: response.type,
          msgId: _syntheticMsgId(),
          ts: response.foreignTs ?? msg.ts,
          payload: response.payload,
        );
        scheduleMicrotask(() => _controller.add(envelope));
      }
    }
  }

  @override
  TransportStatus status = TransportStatus.connected;

  @override
  Future<void> connect(Uri uri) async {}

  @override
  Future<void> close() async => _controller.close();

  String _syntheticMsgId() =>
      'resp-${DateTime.now().microsecondsSinceEpoch}';
}
