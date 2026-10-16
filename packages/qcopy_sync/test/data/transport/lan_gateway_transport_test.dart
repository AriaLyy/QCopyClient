// LanGatewayTransport tests — driven against a fake hub that re-implements the
// hub's gateway semantics (`connection.rs` + `auth.rs` + `bridge.rs` +
// `crypto.rs`) over an in-process loopback ServerSocket, so a real TCP wire runs
// end to end without the real hub.
//
// Pinned down here:
//   * the full reconnect AUTH sequence for an already-paired device;
//   * the plaintext → sealed switchover boundary at AUTH_OK — the LAST plaintext
//     frame, with the hub installing its codec before emitting it
//     (connection.rs:385-407);
//   * fingerprint pinning BEFORE any trust, and the refusal paths;
//   * sealed PING/PONG, PUSH_CLIP flattening, BROADCAST_CLIP decoding;
//   * AUTH_FAIL{REVOKED} surfacing as a fatal auth result (no KICKED path);
//   * framing / decrypt failures becoming stream errors plus teardown.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

// ── Fixtures ───────────────────────────────────────────────────────────────

/// Device ed25519 seed (the V4 vector seed), shared so the fake hub can verify
/// the AUTH_PROOF signature for real.
final List<int> kDeviceSeed = <int>[...List<int>.filled(31, 0xe0), 0xe1];

const String kHubCertPem =
    '-----BEGIN CERTIFICATE-----\nQUNNRS1URVNULUNFUlQ=\n-----END CERTIFICATE-----';

const String kDeviceId = 'dev-lan-1';

void main() {
  late _FakeHub hub;
  late _InMemoryKeystore keystore;
  late _InMemoryFingerprintStore fingerprints;

  setUp(() async {
    keystore = _InMemoryKeystore(kDeviceSeed);
    fingerprints = _InMemoryFingerprintStore();
    hub = _FakeHub(
      certPem: kHubCertPem,
      devicePublicKey: await keystore.publicKeyBytes(),
    );
    await hub.start();
  });

  tearDown(() async {
    await hub.stop();
  });

  LanGatewayTransport makeTransport({
    MessageCodec? codec,
    String deviceId = kDeviceId,
    Duration? handshakeTimeout,
  }) =>
      LanGatewayTransport(
        deviceId: deviceId,
        keystore: keystore,
        fingerprintStore: fingerprints,
        codec: codec,
        handshakeTimeout: handshakeTimeout,
      );

  Uri endpoint() => Uri.parse('qcopy-lan://127.0.0.1:${hub.port}');

  group('AUTH sequence and the sealed session', () {
    test('connect() runs AUTH → AUTH_CHALLENGE → AUTH_PROOF → AUTH_OK sealed',
        () async {
      final transport = makeTransport();
      addTearDown(transport.close);

      await transport.connect(endpoint());

      expect(transport.status, TransportStatus.connected);
      expect(hub.authFrames, hasLength(1));

      final envelope = hub.authFrames.single;
      // All five envelope fields are required by the hub (messages.rs:14-22).
      expect(envelope['proto'], 'v1');
      expect(envelope['type'], 'AUTH');
      expect(envelope['msg_id'], isA<String>());
      expect(envelope['ts'], isA<int>());

      final authPayload = envelope['payload'] as Map<String, dynamic>;
      expect(authPayload['device_id'], kDeviceId);
      // auth.rs:156 — the value is unused, the LENGTH is checked: 64 hex chars.
      final clientChallenge = authPayload['client_challenge'] as String;
      expect(clientChallenge, hasLength(64));
      expect(clientChallenge, matches(RegExp(r'^[0-9a-f]{64}$')));

      // The hub verified the proof over the RAW 32 challenge bytes.
      expect(hub.proofVerified, isTrue);
      expect(hub.proofPayload!['client_ephemeral_x25519_pub'], isNotNull);
      expect(base64Decode(hub.proofPayload!['client_ephemeral_x25519_pub'] as String),
          hasLength(32));

      // TOFU pin persisted for the next session; session facts exposed.
      expect(fingerprints.value, hub.fingerprint);
      expect(transport.serverFingerprint, hub.fingerprint);
      expect(transport.authServerTs, hub.authOkServerTs);
      expect(transport.deviceId, kDeviceId);
    });

    test('the business stream never carries handshake frames', () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      final seen = <MessageEnvelope>[];
      transport.incoming.listen(seen.add);

      await transport.connect(endpoint());
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(seen, isEmpty);
      expect(seen.map((e) => e.type), isNot(contains(MessageType.authOk)));
    });

    test('sealed PING gets a sealed PONG', () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());

      final pong = transport.incoming
          .firstWhere((e) => e.type == MessageType.pong)
          .timeout(const Duration(seconds: 5));
      transport.send(const MessageEnvelope(
        proto: 'v1',
        type: MessageType.ping,
        msgId: 'p-1',
        ts: 1700000000000,
        payload: PingPongPayload(),
      ));

      await pong;
      expect(hub.activeFramesReceived, contains('PING'));
      // The hub opened it as a sealed frame, so both halves switched over.
      expect(hub.framesSeenEncrypted, isTrue);
    });

    test('a hub-sent BROADCAST_CLIP decodes with its snake_case record fields',
        () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());

      final received = transport.incoming
          .firstWhere((e) => e.type == MessageType.broadcastClip)
          .timeout(const Duration(seconds: 5));
      hub.broadcastRecord({
        'id': 'rec-42',
        'server_ts': 1700000002000,
        'source_device': 'dev-other',
        'client_ts': 1700000001900,
        'type': 'web_url',
        'payload': 'https://example.com/x',
        'blob_storage_key': null,
        'dedup_hash': 'dedup-1',
        'pinned': false,
        'expires_at': 1700086402000,
      });

      final clip = (await received).payload as BroadcastClipPayload;
      expect(clip.recordId, 'rec-42');
      expect(clip.serverTs, 1700000002000);
      expect(clip.clientTs, 1700000001900);
      expect(clip.sourceDevice, 'dev-other');
      expect(clip.type, ClipType.text); // web_url has no contract slot
      expect(clip.body.text, 'https://example.com/x');
      expect(clip.dedupHash, 'dedup-1');
    });

    test('a sealed broadcast queued BEFORE AUTH_OK is held, not corrupted',
        () async {
      // connection.rs registers the broadcast mailbox and installs the writer
      // codec before it writes the plaintext AUTH_OK, so a sealed frame can
      // legally precede AUTH_OK on the wire.
      hub.sealBroadcastBeforeAuthOk = true;
      final transport = makeTransport();
      addTearDown(transport.close);

      await transport.connect(endpoint());

      final received = await transport.incoming
          .firstWhere((e) => e.type == MessageType.broadcastClip)
          .timeout(const Duration(seconds: 5));
      final clip = received.payload as BroadcastClipPayload;
      expect(clip.recordId, 'early-1');
      expect(clip.body.text, 'queued before AUTH_OK');
      // AUTH_OK itself stayed plaintext, i.e. the switchover is at AUTH_OK.
      expect(hub.authOkWasPlaintext, isTrue);
    });

    test('PUSH_CLIP is sealed, flattened, and its ACK decodes', () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());

      final acks = transport.incoming
          .firstWhere((e) => e.type == MessageType.ack)
          .timeout(const Duration(seconds: 5));
      transport.send(const MessageEnvelope(
        proto: 'v1',
        type: MessageType.pushClip,
        msgId: 'push-1',
        ts: 1700000003000,
        payload: PushClipPayload(
          type: ClipType.text,
          body: ClipBody(text: 'clipboard text'),
          sourceDevice: kDeviceId,
          sourceApp: 'terminal',
          clientTs: 1700000002999,
        ),
      ));

      final ack = (await acks).payload as AckPayload;
      expect(ack.accepted, isTrue);
      expect(ack.serverTs, 1700000004000);
      // The hub's reader saw the FLAT gateway dialect (bridge.rs:170-191).
      expect(hub.lastPushPayload!['payload'], 'clipboard text');
      expect(hub.lastPushPayload!['type'], 'text');
      expect(hub.lastPushPayload!['client_ts'], 1700000002999);
    });

    test('replies are correlated by type, never by msg_id (hub mints a new one)',
        () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());

      final pong = transport.incoming
          .firstWhere((e) => e.type == MessageType.pong)
          .timeout(const Duration(seconds: 5));
      transport.send(const MessageEnvelope(
        proto: 'v1',
        type: MessageType.ping,
        msgId: 'my-request-id',
        ts: 1700000000000,
        payload: PingPongPayload(),
      ));

      final reply = await pong;
      expect(reply.msgId, isNot('my-request-id'));
      // …and its ts echoes the REQUEST ts, so time must come from ACK.server_ts.
      expect(reply.ts, 1700000000000);
    });
  });

  group('refusal paths', () {
    test('AUTH_FAIL{REVOKED} surfaces as a fatal auth result, no KICKED',
        () async {
      hub.authFailAtStart = {'code': 'REVOKED', 'reason': 'device revoked by hub'};
      final transport = makeTransport();
      addTearDown(transport.close);

      await expectLater(
        transport.connect(endpoint()),
        throwsA(isA<LanAuthFailedException>()
            .having((e) => e.result.failCode, 'failCode', 'REVOKED')
            .having((e) => e.result.fatal, 'fatal', isTrue)
            .having((e) => e.result.success, 'success', isFalse)),
      );
      expect(transport.status, TransportStatus.closed);
      expect(hub.proofPayload, isNull);
      // No KICKED is invented on this transport.
      await expectLater(
        transport.incoming.first.timeout(const Duration(milliseconds: 100)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('AUTH_FAIL{DEVICE_NOT_FOUND} stays non-fatal (retryable)', () async {
      hub.authFailAtStart = {'code': 'DEVICE_NOT_FOUND', 'reason': 'unknown'};
      final transport = makeTransport();
      addTearDown(transport.close);

      await expectLater(
        transport.connect(endpoint()),
        throwsA(isA<LanAuthFailedException>()
            .having((e) => e.result.failCode, 'failCode', 'DEVICE_NOT_FOUND')
            .having((e) => e.result.fatal, 'fatal', isFalse)),
      );
    });

    test('AUTH_FAIL after AUTH_PROOF (bad signature) surfaces too', () async {
      hub.rejectProof = true;
      final transport = makeTransport();
      addTearDown(transport.close);

      await expectLater(
        transport.connect(endpoint()),
        throwsA(isA<LanAuthFailedException>()
            .having((e) => e.result.failCode, 'failCode', 'SIG_INVALID')),
      );
    });

    test('fingerprint mismatch refuses BEFORE any proof leaves', () async {
      fingerprints.value = 'ffffffffffffffff'; // a different pinned hub
      final transport = makeTransport();
      addTearDown(transport.close);

      await expectLater(
        transport.connect(endpoint()),
        throwsA(isA<LanAuthFailedException>()
            .having((e) => e.result.fingerprintMismatch, 'fingerprintMismatch', isTrue)
            .having((e) => e.result.fatal, 'fatal', isTrue)),
      );
      expect(hub.proofPayload, isNull,
          reason: 'a mismatching hub must never get a proof');
      expect(fingerprints.value, 'ffffffffffffffff', reason: 'pin untouched');
    });

    test('a hub that closes during the handshake is a network error', () async {
      hub.dropAfterChallenge = true;
      final transport = makeTransport();
      addTearDown(transport.close);

      await expectLater(
        transport.connect(endpoint()),
        throwsA(isA<LanTransportException>()
            .having((e) => e.kind, 'kind', LanTransportErrorKind.network)),
      );
      expect(transport.status, TransportStatus.closed);
    });

    test('an unexpected handshake frame is a protocol error', () async {
      hub.replyBogusHandshakeFrame = true;
      final transport = makeTransport();
      addTearDown(transport.close);

      await expectLater(
        transport.connect(endpoint()),
        throwsA(isA<LanTransportException>()
            .having((e) => e.kind, 'kind', LanTransportErrorKind.protocol)),
      );
    });

    test('connect() against a dead port reports network, not auth', () async {
      final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = dead.port;
      await dead.close();

      final transport = makeTransport();
      addTearDown(transport.close);
      await expectLater(
        transport.connect(Uri.parse('qcopy-lan://127.0.0.1:$deadPort')),
        throwsA(isA<LanTransportException>()
            .having((e) => e.kind, 'kind', LanTransportErrorKind.network)),
      );
      expect(transport.status, TransportStatus.closed);
    });
  });

  group('Transport contract behaviour', () {
    test('send() before connect() throws StateError', () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      expect(
        () => transport.send(const MessageEnvelope(
          proto: 'v1',
          type: MessageType.ping,
          msgId: 'x',
          ts: 1,
          payload: PingPongPayload(),
        )),
        throwsStateError,
      );
    });

    test('connect() is one-shot per instance', () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());
      await expectLater(transport.connect(endpoint()), throwsA(isA<StateError>()));
    });

    test('the Uri convention is qcopy-lan://host[:port], defaulting to 9443',
        () async {
      expect(LanGatewayEndpoint.defaultPort, 9443);

      final noPort = LanGatewayEndpoint.parse(Uri.parse('qcopy-lan://nas.local'));
      expect(noPort.host, 'nas.local');
      expect(noPort.port, 9443);

      final withPort =
          LanGatewayEndpoint.parse(Uri.parse('qcopy-lan://10.0.0.5:9500'));
      expect(withPort.host, '10.0.0.5');
      expect(withPort.port, 9500);

      expect(() => LanGatewayEndpoint.parse(Uri.parse('wss://host:443/ws')),
          throwsA(isA<ArgumentError>()));
      expect(() => LanGatewayEndpoint.parse(Uri.parse('qcopy-lan://')),
          throwsA(isA<ArgumentError>()));
    });

    test('send() guards the SEALED plaintext budget: 4 MiB minus 40 bytes',
        () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());

      final big = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pushClip,
        msgId: 'big',
        ts: 1,
        payload: PushClipPayload(
          type: ClipType.text,
          // Just over the plaintext budget once the codec adds nonce + tag.
          body: ClipBody(text: 'x' * (kLanMaxFrameBytes - kLanSealedOverhead + 1)),
          sourceDevice: kDeviceId,
          sourceApp: 'terminal',
          clientTs: 1,
        ),
      );
      expect(() => transport.send(big), throwsA(isA<FrameTooLargeException>()));
      // The connection survives a locally-refused frame.
      expect(transport.status, TransportStatus.connected);
    });

    test('close() is idempotent and terminal', () async {
      final transport = makeTransport();
      await transport.connect(endpoint());
      await transport.close();
      expect(transport.status, TransportStatus.closed);
      await transport.close();
      expect(transport.status, TransportStatus.closed);
      expect(
        () => transport.send(const MessageEnvelope(
          proto: 'v1',
          type: MessageType.ping,
          msgId: 'x',
          ts: 1,
          payload: PingPongPayload(),
        )),
        throwsStateError,
      );
    });

    test('close() from idle settles on closed', () async {
      final transport = makeTransport();
      await transport.close();
      expect(transport.status, TransportStatus.closed);
    });

    test('hub-side socket loss ends the stream and closes the transport',
        () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());

      final done = Completer<void>();
      transport.incoming.listen(null, onDone: () {
        if (!done.isCompleted) done.complete();
      });
      hub.hangUp();

      await done.future.timeout(const Duration(seconds: 5));
      expect(transport.status, TransportStatus.closed);
    });

    test('a frame that fails authentication is a stream error, then teardown',
        () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());

      final errors = <Object>[];
      final done = Completer<void>();
      transport.incoming.listen(null, onError: (Object e) {
        errors.add(e);
      }, onDone: () {
        if (!done.isCompleted) done.complete();
      });

      hub.sendGarbageFrame();
      await done.future.timeout(const Duration(seconds: 5));

      expect(errors, isNotEmpty);
      expect(errors.first, isA<LanSessionDecryptException>());
      expect(transport.status, TransportStatus.closed);
    });

    test('a zero-length frame from the hub is a hard framing error', () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());

      final errors = <Object>[];
      final done = Completer<void>();
      transport.incoming.listen(null, onError: (Object e) => errors.add(e),
          onDone: () {
        if (!done.isCompleted) done.complete();
      });

      hub.sendRawBytes([0, 0, 0, 0]);
      await done.future.timeout(const Duration(seconds: 5));

      expect(errors, isNotEmpty);
      expect(transport.status, TransportStatus.closed);
    });

    test('Heartbeat and CursorReplay drive it unchanged', () async {
      final transport = makeTransport();
      addTearDown(transport.close);
      await transport.connect(endpoint());

      final heartbeat = Heartbeat(
        interval: const Duration(milliseconds: 20),
        maxMissed: 3,
      );
      var pongs = 0;
      transport.incoming.where((e) => e.type == MessageType.pong).listen((_) {
        pongs++;
        heartbeat.onPong();
        // This listener carries no onError: an error event (e.g. a
        // load-induced loopback reset mid-window) would otherwise surface as
        // an unhandled zone error instead of the assertion failures below,
        // which still catch a hub that genuinely stopped answering.
      }, onError: (Object _) {});
      heartbeat.start(
        sendPing: transport.send,
        onTimeout: () => fail('heartbeat must not time out against a live hub'),
      );

      final result = await CursorReplay()
          .replay(transport: transport, lastCursor: 0)
          .timeout(const Duration(seconds: 5));

      await Future<void>.delayed(const Duration(milliseconds: 60));
      heartbeat.stop();

      expect(result.success, isTrue);
      expect(result.records, isNotEmpty);
      // Records stay raw snake_case maps, so the hub-only fields survive.
      expect(result.records.first['id'], 'rec-1');
      expect(result.finalCursor, 1700000005000);
      expect(pongs, greaterThan(0));
      expect(hub.activeFramesReceived, containsAll(<String>['PING', 'SYNC']));
    });
  });
}

// ── Fake hub: a Dart restatement of the gateway's semantics ────────────────

class _FakeHub {
  _FakeHub({required this.certPem, required this.devicePublicKey});

  final String certPem;
  final List<int> devicePublicKey;
  String get fingerprint => _fingerprint!;
  String? _fingerprint;

  ServerSocket? _server;
  Socket? _client;
  final LanFrameDecoder _decoder = LanFrameDecoder();
  Future<void> _tail = Future<void>.value();

  // Scripted deviations.
  Map<String, String>? authFailAtStart;
  bool rejectProof = false;
  bool dropAfterChallenge = false;
  bool sealBroadcastBeforeAuthOk = false;
  bool replyBogusHandshakeFrame = false;

  // Observations.
  final List<Map<String, dynamic>> authFrames = [];
  final List<String> activeFramesReceived = [];
  Map<String, dynamic>? proofPayload;
  bool proofVerified = false;
  bool framesSeenEncrypted = false;
  bool authOkWasPlaintext = false;
  int? authOkServerTs;
  Map<String, dynamic>? lastPushPayload;

  int get port => _server!.port;

  // Session state, mirroring the hub's reader/writer codec pair.
  List<int>? _serverChallenge;
  KeyPair? _serverEphemeral;
  LanSessionCodec? _codec; // server side: seals s2c, opens c2s

  Future<void> start() async {
    // Computed with the transport's own helper so a transcription slip in either
    // direction still fails loudly rather than silently agreeing.
    _fingerprint = await lanServerFingerprint16(certPem);
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_onConnection);
  }

  Future<void> stop() async {
    _client?.destroy();
    await _server?.close();
    _server = null;
  }

  void hangUp() => _client?.destroy();

  /// Injects bytes the client cannot authenticate (framing/MAC failure paths).
  void sendGarbageFrame() => sendRawBytes(encodeLanFrame(List<int>.filled(64, 0x5a)));

  void sendRawBytes(List<int> bytes) => _client?.add(bytes);

  void broadcastRecord(Map<String, dynamic> record) =>
      _sealAndSend('BROADCAST_CLIP', record);

  void _onConnection(Socket socket) {
    _client = socket;
    socket.listen(
      (chunk) {
        _decoder.add(chunk);
        final List<Uint8List> frames;
        try {
          frames = _decoder.takeFrames();
        } on LanFrameException {
          socket.destroy();
          return;
        }
        for (final frame in frames) {
          // Serialised: the hub reader handles one frame at a time.
          _tail = _tail.then((_) => _onFrame(frame)).catchError((_) {});
        }
      },
      onError: (_) => socket.destroy(),
      onDone: () => socket.destroy(),
      cancelOnError: true,
    );
  }

  Future<void> _onFrame(Uint8List frame) async {
    final codec = _codec;
    if (codec == null) {
      await _onHandshakeFrame(frame);
      return;
    }
    // Active phase (connection.rs:161-197): open, dispatch, seal the reply.
    framesSeenEncrypted = true;
    final List<int> plain;
    try {
      plain = await codec.open(frame);
    } on Object {
      hangUp(); // MAC failure is a hard close on the hub as well.
      return;
    }
    final envelope = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    final type = envelope['type'] as String;
    activeFramesReceived.add(type);
    final payload =
        envelope['payload'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final reply = _businessReply(type, payload);
    if (reply != null) {
      await _sealAndSend(reply.$1, reply.$2);
    }
  }

  Future<void> _onHandshakeFrame(Uint8List frame) async {
    final envelope = jsonDecode(utf8.decode(frame)) as Map<String, dynamic>;
    switch (envelope['type']) {
      case 'AUTH':
        authFrames.add(envelope);
        if (replyBogusHandshakeFrame) {
          _sendPlaintext('PONG', <String, dynamic>{});
          return;
        }
        if (authFailAtStart != null) {
          _sendPlaintext('AUTH_FAIL', authFailAtStart!);
          return;
        }
        _serverChallenge = _bytes(32);
        _serverEphemeral = await lanNewEphemeralKeyPair();
        final serverPub =
            await _serverEphemeral!.extractPublicKey() as SimplePublicKey;
        _sendPlaintext('AUTH_CHALLENGE', {
          'server_challenge': _hex(_serverChallenge!),
          'server_cert_pem': certPem,
          'ts': 1700000000000,
          'nonce': _hex(_bytes(16)),
          'server_ephemeral_x25519_pub': base64Encode(serverPub.bytes),
        });
        break;

      case 'AUTH_PROOF':
        proofPayload = envelope['payload'] as Map<String, dynamic>;
        final clientEph = base64Decode(
            proofPayload!['client_ephemeral_x25519_pub'] as String);
        final signature =
            base64Decode(proofPayload!['signature'] as String);

        proofVerified = clientEph.length == 32 &&
            await Ed25519().verify(
              _serverChallenge!,
              signature: Signature(
                signature,
                publicKey: SimplePublicKey(devicePublicKey,
                    type: KeyPairType.ed25519),
              ),
            );

        if (rejectProof || !proofVerified) {
          _sendPlaintext('AUTH_FAIL', {
            'code': 'SIG_INVALID',
            'reason': 'signature does not verify',
          });
          return;
        }

        // Key schedule exactly as auth.rs:237-246 + crypto.rs.
        final serverPub =
            await _serverEphemeral!.extractPublicKey() as SimplePublicKey;
        final transcript = await lanTranscriptHash(
          serverChallenge: _serverChallenge!,
          clientEphemeralPub: clientEph,
          serverEphemeralPub: serverPub.bytes,
          fingerprintHex16: fingerprint,
        );
        final shared = await lanX25519SharedSecret(
          ephemeral: _serverEphemeral!,
          peerPublicKey: clientEph,
        );
        final keys =
            await lanDeriveSessionKeys(sharedSecret: shared, transcript: transcript);
        _codec = LanSessionCodec.serverSide(keys);

        if (sealBroadcastBeforeAuthOk) {
          await _sealAndSend('BROADCAST_CLIP', {
            'id': 'early-1',
            'server_ts': 1700000000001,
            'source_device': 'dev-other',
            'client_ts': 1700000000000,
            'type': 'text',
            'payload': 'queued before AUTH_OK',
            'blob_storage_key': null,
            'dedup_hash': 'dedup-early',
            'pinned': false,
            'expires_at': 1700086400001,
          });
        }

        // Deterministic hub death: never race the client's crypto with a
        // timer — a hub that "closes during the handshake" must not still
        // deliver AUTH_OK.
        if (dropAfterChallenge) {
          hangUp();
          break;
        }

        authOkServerTs = 1700000000424;
        authOkWasPlaintext =
            _sendPlaintext('AUTH_OK', <String, dynamic>{
          'device_id': kDeviceId,
          'server_ts': authOkServerTs,
        });
        break;

      default:
        // Unknown handshake frame: the hub drops the connection.
        hangUp();
    }
  }

  /// (type, payload) reply for a bridged business frame, per bridge.rs:151-162.
  (String, Map<String, dynamic>)? _businessReply(
      String type, Map<String, dynamic> payload) {
    switch (type) {
      case 'PING':
        return ('PONG', <String, dynamic>{});
      case 'PUSH_CLIP':
        lastPushPayload = payload;
        return ('ACK', <String, dynamic>{
          'server_ts': 1700000004000,
          'record_id': 'rec-new',
          'accepted': true,
          'code': null,
        });
      case 'SYNC':
        return ('SYNC_BATCH', <String, dynamic>{
          'records': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'rec-1',
              'server_ts': 1700000005000,
              'source_device': 'dev-other',
              'client_ts': 1700000004999,
              'type': 'text',
              'payload': 'replayed',
              'blob_storage_key': null,
              'dedup_hash': 'dedup-1',
              'pinned': false,
              'expires_at': 1700086405000,
            },
          ],
          'has_more': false,
          'next_cursor': 1700000005000,
        });
      default:
        return ('ERROR', <String, dynamic>{
          'code': 'SCHEMA_INVALID',
          'reason': 'unknown type $type',
          'fatal': false,
        });
    }
  }

  /// Writes a plaintext envelope; reports that it went out unsealed.
  bool _sendPlaintext(String type, Map<String, dynamic> payload) {
    _write(utf8.encode(jsonEncode(_envelopeJson(type, payload, msgId: 'srv-plain'))));
    return true;
  }

  Future<void> _sealAndSend(String type, Map<String, dynamic> payload) async {
    final codec = _codec;
    if (codec == null) return;
    // Replies carry a FRESH uuid (messages.rs:30) and echo the request ts only
    // for request replies; broadcasts use the hub clock.
    final json = jsonEncode(
        _envelopeJson(type, payload, msgId: 'srv-${_bytes(3).map((b) => b.toRadixString(16)).join()}'));
    final sealed = await codec.seal(utf8.encode(json));
    _write(sealed);
  }

  Map<String, dynamic> _envelopeJson(
    String type,
    Map<String, dynamic> payload, {
    required String msgId,
  }) =>
      <String, dynamic>{
        'proto': 'v1',
        'type': type,
        'msg_id': msgId,
        'ts': type == 'BROADCAST_CLIP' ? 1700000002000 : 1700000000000,
        'payload': payload,
      };

  void _write(List<int> payload) {
    final client = _client;
    if (client == null) return;
    client.add(encodeLanFrame(payload));
  }
}

// ── Fakes / helpers ────────────────────────────────────────────────────────

class _InMemoryKeystore implements KeyStoreInterface {
  _InMemoryKeystore(this._seed);

  final List<int> _seed;

  Future<List<int>> publicKeyBytes() async =>
      (await Ed25519().newKeyPairFromSeed(_seed)).extractPublicKey().then((p) => p.bytes);

  @override
  Future<String> generateKeyPair() async =>
      base64Encode(await publicKeyBytes());

  @override
  Future<String?> getPublicKey() async => base64Encode(await publicKeyBytes());

  @override
  Future<String> sign(List<int> data) async {
    final ed = Ed25519();
    final pair = await ed.newKeyPairFromSeed(_seed);
    final sig = await ed.sign(data, keyPair: pair);
    return base64Encode(sig.bytes);
  }
}

class _InMemoryFingerprintStore implements FingerprintStore {
  String? value;

  @override
  Future<String?> getFingerprint() async => value;

  @override
  Future<void> setFingerprint(String fingerprint) async => value = fingerprint;

  @override
  Future<void> close() async {}
}

List<int> _bytes(int n) =>
    List<int>.generate(n, (_) => _secureRandom.nextInt(256));

final Random _secureRandom = Random.secure();

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
