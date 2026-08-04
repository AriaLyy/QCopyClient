// WebSocketTransport tests: AC-T05-1 (frame guard on send), AC-T05-2 (incoming
// stream decoding), AC-T05-3 (connect/close state machine).
//
// Covers mandatory engineer-protocol categories: normal path, input validation,
// network exception, business exception, and boundary conditions.
//
// A hand-rolled [_FakeChannel] implementing [TransportChannel] is injected via
// the channel factory so tests never touch the real network.
import 'dart:async';
import 'dart:convert';

import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  late _FakeChannel fakeChannel;
  late WebSocketTransport transport;

  setUp(() {
    fakeChannel = _FakeChannel();
    transport = WebSocketTransport(
      codec: const JsonMessageCodec(),
      channelFactory: (_) => fakeChannel,
    );
  });

  tearDown(() async {
    await transport.close();
  });

  /// Helper: a minimal PING envelope.
  MessageEnvelope pingEnvelope({String msgId = 'm1'}) => MessageEnvelope(
        proto: 'v1',
        type: MessageType.ping,
        msgId: msgId,
        ts: 1690000000000,
        payload: const PingPongPayload(),
      );

  // ─────────────────────────────────────────────────────────────────────────
  // AC-T05-3: connect / close state machine (idle → connected → closing → closed)
  // ─────────────────────────────────────────────────────────────────────────
  group('AC-T05-3 state machine', () {
    test('initial status is idle', () {
      expect(transport.status, TransportStatus.idle);
    });

    test('status becomes connected after connect completes', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));
      expect(transport.status, TransportStatus.connected);
    });

    test('status transitions through closing to closed on close', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));
      await transport.close();
      expect(transport.status, TransportStatus.closed);
    });

    test('close from idle sets status to closed without touching channel',
        () async {
      // No connect() call — close from idle.
      await transport.close();
      expect(transport.status, TransportStatus.closed);
      expect(fakeChannel.closeCalled, isFalse);
    });

    test('close is idempotent — calling twice does not throw', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));
      await transport.close();
      await transport.close(); // second close is a no-op
      expect(transport.status, TransportStatus.closed);
    });

    test('connect when already connected throws StateError', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));
      expect(
        () => transport.connect(Uri.parse('ws://localhost:8443/ws')),
        throwsA(isA<StateError>()),
      );
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // AC-T05-2: incoming stream decodes WS frames into MessageEnvelope
  // ─────────────────────────────────────────────────────────────────────────
  group('AC-T05-2 incoming stream', () {
    test('decodes a WS text frame JSON into MessageEnvelope', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      final received = <MessageEnvelope>[];
      transport.incoming.listen(received.add);

      final codec = const JsonMessageCodec();
      final pong = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pong,
        msgId: 'p1',
        ts: 1690000000001,
        payload: const PingPongPayload(),
      );
      fakeChannel.inject(codec.encode(pong));
      await pumpEventQueue();

      expect(received, hasLength(1));
      expect(received.first.type, MessageType.pong);
      expect(received.first.msgId, 'p1');
      expect(received.first.ts, 1690000000001);
    });

    test('decodes multiple messages preserving order', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      final received = <MessageEnvelope>[];
      transport.incoming.listen(received.add);

      final codec = const JsonMessageCodec();
      fakeChannel.inject(codec.encode(pingEnvelope(msgId: 'first')));
      fakeChannel.inject(codec.encode(pingEnvelope(msgId: 'second')));
      fakeChannel.inject(codec.encode(pingEnvelope(msgId: 'third')));
      await pumpEventQueue();

      expect(received.map((e) => e.msgId), ['first', 'second', 'third']);
    });

    test('malformed JSON emits error on incoming stream', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      final errors = <Object>[];
      transport.incoming.listen(null, onError: errors.add);

      fakeChannel.inject('{not valid json');
      await pumpEventQueue();

      expect(errors, hasLength(1));
      expect(errors.first, isA<FormatException>());
    });

    test('proto mismatch emits ProtoMismatchException on incoming stream',
        () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      final errors = <Object>[];
      transport.incoming.listen(null, onError: errors.add);

      // Wrong proto version.
      fakeChannel.inject(
        '{"proto":"v2","type":"PONG","msg_id":"x","ts":1,"payload":{}}',
      );
      await pumpEventQueue();

      expect(errors, hasLength(1));
      expect(errors.first, isA<ProtoMismatchException>());
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // AC-T05-1: frame guard rejects > 4MB on send
  // ─────────────────────────────────────────────────────────────────────────
  group('AC-T05-1 send frame guard', () {
    test('send a small message writes encoded JSON to the sink', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      transport.send(pingEnvelope(msgId: 'small'));

      expect(fakeChannel.sentRaw, hasLength(1));
      // The data written should be the JSON-encoded string.
      final decoded =
          jsonDecode(fakeChannel.sentRaw.first as String) as Map<String, dynamic>;
      expect(decoded['type'], 'PING');
      expect(decoded['msg_id'], 'small');
    });

    test('send a message exceeding 4MB throws FrameTooLargeException',
        () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      // Construct a payload that encodes to > 4MB.
      final hugeText = 'x' * (FrameGuard.maxFrameBytes + 1000);
      final hugeMsg = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pushClip,
        msgId: 'huge-1',
        ts: 1690000000000,
        payload: PushClipPayload(
          type: ClipType.text,
          body: ClipBody(text: hugeText),
          sourceDevice: 'dev1',
          sourceApp: 'app1',
          clientTs: 1690000000000,
        ),
      );

      expect(
        () => transport.send(hugeMsg),
        throwsA(isA<FrameTooLargeException>()),
      );
    });

    test('frame-too-large send does not write anything to the sink', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      final hugeText = 'y' * (FrameGuard.maxFrameBytes + 500);
      final hugeMsg = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pushClip,
        msgId: 'huge-2',
        ts: 1690000000000,
        payload: PushClipPayload(
          type: ClipType.text,
          body: ClipBody(text: hugeText),
          sourceDevice: 'dev1',
          sourceApp: 'app1',
          clientTs: 1690000000000,
        ),
      );

      try {
        transport.send(hugeMsg);
      } on FrameTooLargeException {
        // expected
      }

      expect(fakeChannel.sentRaw, isEmpty);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // Business exceptions: send in wrong state
  // ─────────────────────────────────────────────────────────────────────────
  group('send validation (business exception)', () {
    test('send when idle throws StateError', () {
      expect(
        () => transport.send(pingEnvelope()),
        throwsA(isA<StateError>()),
      );
    });

    test('send when closed throws StateError', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));
      await transport.close();
      expect(
        () => transport.send(pingEnvelope()),
        throwsA(isA<StateError>()),
      );
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // Network exception propagation
  // ─────────────────────────────────────────────────────────────────────────
  group('network exception', () {
    test('WS stream error propagates to incoming stream', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      final errors = <Object>[];
      transport.incoming.listen(null, onError: errors.add);

      fakeChannel.injectError(WebSocketChannelException('connection reset'));
      await pumpEventQueue();

      expect(errors, hasLength(1));
    });

    test('connection failure during ready propagates error', () async {
      final failingChannel = _FakeChannel()
        ..readyError = WebSocketChannelException('refused');
      final failTransport = WebSocketTransport(
        codec: const JsonMessageCodec(),
        channelFactory: (_) => failingChannel,
      );

      expect(
        () => failTransport.connect(Uri.parse('ws://localhost:8443/ws')),
        throwsA(isA<WebSocketChannelException>()),
      );

      await failTransport.close();
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  // Boundary conditions
  // ─────────────────────────────────────────────────────────────────────────
  group('boundary conditions', () {
    test('incoming stream closes when WS connection closes', () async {
      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      bool streamDone = false;
      transport.incoming.listen(null, onDone: () => streamDone = true);

      fakeChannel.simulateRemoteClose();
      await pumpEventQueue();

      expect(streamDone, isTrue);
    });

    test('custom codec and frame guard are respected', () async {
      // Small custom threshold to verify integration.
      final strictTransport = WebSocketTransport(
        codec: const JsonMessageCodec(),
        frameGuard: const FrameGuard(maxBytes: 100),
        channelFactory: (_) => fakeChannel,
      );
      await strictTransport.connect(Uri.parse('ws://localhost:8443/ws'));

      // PING JSON is ~80 bytes — passes.
      strictTransport.send(pingEnvelope(msgId: 'ok'));

      // Large message — rejected.
      final bigText = 'z' * 200;
      expect(
        () => strictTransport.send(MessageEnvelope(
          proto: 'v1',
          type: MessageType.pushClip,
          msgId: 'big',
          ts: 1690000000000,
          payload: PushClipPayload(
            type: ClipType.text,
            body: ClipBody(text: bigText),
            sourceDevice: 'd',
            sourceApp: 'a',
            clientTs: 1690000000000,
          ),
        )),
        throwsA(isA<FrameTooLargeException>()),
      );

      await strictTransport.close();
    });

    test('incoming stream available before connect for early subscription',
        () async {
      // Subscribe before connecting.
      final received = <MessageEnvelope>[];
      transport.incoming.listen(received.add);

      await transport.connect(Uri.parse('ws://localhost:8443/ws'));

      final codec = const JsonMessageCodec();
      fakeChannel.inject(codec.encode(pingEnvelope()));
      await pumpEventQueue();

      expect(received, hasLength(1));
    });
  });
}

// ───────────────────────────────────────────────────────────────────────────
// Test double — hand-rolled fake [TransportChannel].
// Follows the existing project pattern (no mocktail dependency).
// ───────────────────────────────────────────────────────────────────────────

/// A controllable fake [TransportChannel] for unit tests.
///
/// Inject raw JSON strings via [inject], simulate errors via [injectError],
/// and close the remote via [simulateRemoteClose]. Inspect outgoing data via
/// [sentRaw] and check [closeCalled] to verify lifecycle.
class _FakeChannel implements TransportChannel {
  final StreamController<dynamic> _incoming =
      StreamController<dynamic>(sync: true);
  final List<Object> sentRaw = <Object>[];
  bool closeCalled = false;

  /// When non-null, [ready] completes with this error.
  Object? readyError;

  /// Pushes a raw WS text frame into the incoming stream.
  void inject(String data) => _incoming.add(data);

  /// Pushes an error into the incoming stream.
  void injectError(Object error) =>
      _incoming.addError(error, StackTrace.current);

  /// Simulates the remote peer closing the connection.
  void simulateRemoteClose() => _incoming.close();

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  void add(Object data) {
    if (closeCalled) return;
    sentRaw.add(data);
  }

  @override
  Future<void> get ready {
    if (readyError != null) {
      return Future<void>.error(readyError!);
    }
    return Future<void>.value();
  }

  @override
  Future<void> close() async {
    closeCalled = true;
    await _incoming.close();
  }
}
