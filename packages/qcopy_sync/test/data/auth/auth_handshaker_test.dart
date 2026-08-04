// T-06 RED: contract tests for AuthHandshaker (AUTH three-step handshake +
// fingerprint enforcement). Contract §3.1 / §5.2 / §9 / tech spec §3.3.
//
// Seam under test: the public `AuthHandshaker.handshake` contract. We mock
// [Transport] (inject AUTH_CHALLENGE / AUTH_OK / AUTH_FAIL sequences via a
// controllable stream), [KeyStoreInterface] (returns a fixed base64
// signature), and [FingerprintStore] (returns a configurable persisted
// fingerprint). No real network or real cryptography is exercised — the test
// verifies message sequencing, fingerprint computation, and fatal/non-fatal
// AUTH_FAIL code classification.
//
// Covers:
// - AC-T06-1: success path AUTH -> AUTH_CHALLENGE -> AUTH_PROOF -> AUTH_OK.
// - AC-T06-2: AUTH_FAIL codes — DEVICE_NOT_FOUND / TS_SKEW / SIG_INVALID /
//   NONCE_REPLAY are non-fatal (retryable); REVOKED / BLOCKED are fatal
//   (route to pairing guide).
// - AC-T06-3: fingerprint = hex(sha256(server_cert_pem))[:16]; mismatch with
//   the persisted value refuses the connection.
import 'dart:async';
import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  // A stable, deterministic server cert PEM used across tests. The fingerprint
  // is computed independently via Sha256Hasher so the assertion is not
  // tautological (the expected value comes from a separate code path).
  const serverCertPem =
      '-----BEGIN PUBLIC KEY-----\n'
      'MCowBQYDK2VwAyEAFakeServerEd25519PublicKeyForTestingOnly==\n'
      '-----END PUBLIC KEY-----';

  // Independently-computed fingerprint = hex(sha256(utf8(cert_pem)))[:16].
  // Computed at runtime (not hardcoded) to stay aligned with the hasher.
  late String expectedFingerprint;

  setUpAll(() async {
    final fullHash = await Sha256Hasher().hashBytes(utf8.encode(serverCertPem));
    expectedFingerprint = fullHash.substring(0, 16);
  });

  group('AuthHandshaker', () {
    late FakeTransport transport;
    late FakeKeyStore keystore;
    late FakeFingerprintStore fingerprintStore;
    late AuthHandshaker handshaker;

    const deviceId = 'device-abc-123';
    const fakeSignature = 'c2lntBU2hVF3Y26Mr0w0CHfW3vVbnErkcW3tpIxrdz0=';

    setUp(() {
      transport = FakeTransport();
      keystore = FakeKeyStore(fakeSignature);
      fingerprintStore = FakeFingerprintStore(expectedFingerprint);
      handshaker = AuthHandshaker();
    });

    // ── AC-T06-1: Success path ──────────────────────────────────────────

    test(
      'AC-T06-1: AUTH -> AUTH_CHALLENGE -> AUTH_PROOF -> AUTH_OK succeeds',
      () async {
        final resultFuture = handshaker.handshake(
          transport: transport,
          keystore: keystore,
          deviceId: deviceId,
          fingerprintStore: fingerprintStore,
        );

        // Step 1: handshaker sends AUTH.
        await pumpEventQueue();
        expect(transport.sentMessages, hasLength(1));
        expect(transport.sentMessages[0].type, MessageType.auth);
        final authPayload =
            transport.sentMessages[0].payload as AuthPayload;
        expect(authPayload.deviceId, deviceId);
        // client_challenge: 32-byte hex = 64 hex chars.
        expect(authPayload.clientChallenge.length, 64);
        expect(
          RegExp(r'^[0-9a-f]{64}$').hasMatch(authPayload.clientChallenge),
          isTrue,
        );

        // Step 2: server replies with AUTH_CHALLENGE.
        transport.emit(_authChallengeEnvelope(serverCertPem));
        await pumpEventQueue();

        // Step 3: handshaker sends AUTH_PROOF with the keystore signature.
        expect(transport.sentMessages, hasLength(2));
        expect(transport.sentMessages[1].type, MessageType.authProof);
        final proofPayload =
            transport.sentMessages[1].payload as AuthProofPayload;
        expect(proofPayload.signature, fakeSignature);

        // The keystore must have been asked to sign the server_challenge.
        expect(keystore.capturedChallenge, isNotNull);

        // Step 4: server replies with AUTH_OK.
        transport.emit(_authOkEnvelope(deviceId));
        final result = await resultFuture;

        expect(result.success, isTrue);
        expect(result.deviceId, deviceId);
        expect(result.serverTs, isNotNull);
        expect(result.failCode, isNull);
        expect(result.fatal, isFalse);
      },
    );

    test(
      'AC-T06-1: client_challenge is unique across two handshakes',
      () async {
        // First handshake.
        final f1 = handshaker.handshake(
          transport: transport,
          keystore: keystore,
          deviceId: deviceId,
          fingerprintStore: fingerprintStore,
        );
        await pumpEventQueue();
        transport.emit(_authChallengeEnvelope(serverCertPem));
        await pumpEventQueue();
        transport.emit(_authOkEnvelope(deviceId));
        await f1;
        final challenge1 =
            (transport.sentMessages[0].payload as AuthPayload)
                .clientChallenge;

        // Second handshake with a fresh transport.
        transport.reset();
        final f2 = handshaker.handshake(
          transport: transport,
          keystore: keystore,
          deviceId: deviceId,
          fingerprintStore: fingerprintStore,
        );
        await pumpEventQueue();
        transport.emit(_authChallengeEnvelope(serverCertPem));
        await pumpEventQueue();
        transport.emit(_authOkEnvelope(deviceId));
        await f2;
        final challenge2 =
            (transport.sentMessages[0].payload as AuthPayload)
                .clientChallenge;

        expect(challenge1, isNot(equals(challenge2)));
      },
    );

    // ── AC-T06-2: AUTH_FAIL codes ───────────────────────────────────────

    for (final code in [
      'DEVICE_NOT_FOUND',
      'TS_SKEW',
      'SIG_INVALID',
      'NONCE_REPLAY',
    ]) {
      test(
        'AC-T06-2: AUTH_FAIL{$code} is non-fatal (retryable)',
        () async {
          final resultFuture = handshaker.handshake(
            transport: transport,
            keystore: keystore,
            deviceId: deviceId,
            fingerprintStore: fingerprintStore,
          );

          await pumpEventQueue();
          transport.emit(_authChallengeEnvelope(serverCertPem));
          await pumpEventQueue();

          // Server rejects with a non-fatal AUTH_FAIL.
          transport.emit(_authFailEnvelope(code, 'reason text'));
          final result = await resultFuture;

          expect(result.success, isFalse);
          expect(result.failCode, code);
          expect(result.fatal, isFalse,
              reason: '$code must be non-fatal per contract §5.2');
        },
      );
    }

    for (final code in ['REVOKED', 'BLOCKED']) {
      test(
        'AC-T06-2: AUTH_FAIL{$code} is fatal (route to pairing)',
        () async {
          final resultFuture = handshaker.handshake(
            transport: transport,
            keystore: keystore,
            deviceId: deviceId,
            fingerprintStore: fingerprintStore,
          );

          await pumpEventQueue();
          transport.emit(_authChallengeEnvelope(serverCertPem));
          await pumpEventQueue();

          transport.emit(_authFailEnvelope(code, 'reason text'));
          final result = await resultFuture;

          expect(result.success, isFalse);
          expect(result.failCode, code);
          expect(result.fatal, isTrue,
              reason: '$code must be fatal per contract §5.2');
        },
      );
    }

    test(
      'AC-T06-2: AUTH_FAIL carries the server-provided reason string',
      () async {
        final resultFuture = handshaker.handshake(
          transport: transport,
          keystore: keystore,
          deviceId: deviceId,
          fingerprintStore: fingerprintStore,
        );

        await pumpEventQueue();
        transport.emit(_authChallengeEnvelope(serverCertPem));
        await pumpEventQueue();
        transport.emit(
          _authFailEnvelope('SIG_INVALID', 'signature verification failed'),
        );
        final result = await resultFuture;

        expect(result.failReason, 'signature verification failed');
      },
    );

    // ── AC-T06-3: Fingerprint enforcement ───────────────────────────────

    test(
      'AC-T06-3: fingerprint mismatch refuses connection (fatal)',
      () async {
        // Persisted fingerprint does NOT match the computed one.
        fingerprintStore.fingerprint = '0000000000deadbeef';

        final resultFuture = handshaker.handshake(
          transport: transport,
          keystore: keystore,
          deviceId: deviceId,
          fingerprintStore: fingerprintStore,
        );

        await pumpEventQueue();
        transport.emit(_authChallengeEnvelope(serverCertPem));
        final result = await resultFuture;

        expect(result.success, isFalse);
        expect(result.fingerprintMismatch, isTrue);
        expect(result.fatal, isTrue);

        // AUTH_PROOF must NOT have been sent — we refuse before signing.
        final proofMessages = transport.sentMessages
            .where((m) => m.type == MessageType.authProof)
            .toList();
        expect(proofMessages, isEmpty);
      },
    );

    test(
      'AC-T06-3: matching fingerprint allows the handshake to proceed',
      () async {
        // Persisted fingerprint matches the computed one.
        fingerprintStore.fingerprint = expectedFingerprint;

        final resultFuture = handshaker.handshake(
          transport: transport,
          keystore: keystore,
          deviceId: deviceId,
          fingerprintStore: fingerprintStore,
        );

        await pumpEventQueue();
        transport.emit(_authChallengeEnvelope(serverCertPem));
        await pumpEventQueue();
        transport.emit(_authOkEnvelope(deviceId));
        final result = await resultFuture;

        expect(result.success, isTrue);
        expect(result.fingerprintMismatch, isFalse);
      },
    );

    test(
      'AC-T06-3: null persisted fingerprint is accepted (first connection '
      'after pairing)',
      () async {
        fingerprintStore.fingerprint = null;

        final resultFuture = handshaker.handshake(
          transport: transport,
          keystore: keystore,
          deviceId: deviceId,
          fingerprintStore: fingerprintStore,
        );

        await pumpEventQueue();
        transport.emit(_authChallengeEnvelope(serverCertPem));
        await pumpEventQueue();
        transport.emit(_authOkEnvelope(deviceId));
        final result = await resultFuture;

        expect(result.success, isTrue);
      },
    );

    // ── Edge cases ──────────────────────────────────────────────────────

    test(
      'transport stream closing during handshake returns a failure',
      () async {
        final resultFuture = handshaker.handshake(
          transport: transport,
          keystore: keystore,
          deviceId: deviceId,
          fingerprintStore: fingerprintStore,
        );

        await pumpEventQueue();
        // Stream closes before AUTH_CHALLENGE arrives.
        await transport.close();

        final result = await resultFuture;
        expect(result.success, isFalse);
        expect(result.fatal, isFalse);
      },
    );

    test(
      'unexpected message type instead of AUTH_CHALLENGE returns a failure',
      () async {
        final resultFuture = handshaker.handshake(
          transport: transport,
          keystore: keystore,
          deviceId: deviceId,
          fingerprintStore: fingerprintStore,
        );

        await pumpEventQueue();
        transport.emit(_envelope(MessageType.ping, PingPongPayload()));
        final result = await resultFuture;

        expect(result.success, isFalse);
      },
    );
  });
}

// ── Test helpers ─────────────────────────────────────────────────────────

/// Pumps the microtask queue so async stream consumers can progress between
/// emissions. Equivalent to a few `Future.microtask` yields.
Future<void> pumpEventQueue({int iterations = 3}) async {
  for (var i = 0; i < iterations; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

MessageEnvelope _envelope(MessageType type, MessagePayload payload) {
  return MessageEnvelope(
    proto: 'v1',
    type: type,
    msgId: 'msg-${DateTime.now().microsecondsSinceEpoch}',
    ts: DateTime.now().millisecondsSinceEpoch,
    payload: payload,
  );
}

MessageEnvelope _authChallengeEnvelope(String serverCertPem) {
  return _envelope(
    MessageType.authChallenge,
    AuthChallengePayload(
      serverChallenge: 'a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6'
          'e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b2',
      serverCertPem: serverCertPem,
      ts: DateTime.now().millisecondsSinceEpoch,
      nonce: 'abcdef0123456789',
    ),
  );
}

MessageEnvelope _authOkEnvelope(String deviceId) {
  return _envelope(
    MessageType.authOk,
    AuthOkPayload(deviceId: deviceId, serverTs: 1700000000000),
  );
}

MessageEnvelope _authFailEnvelope(String code, String reason) {
  return _envelope(
    MessageType.authFail,
    AuthFailPayload(code: code, reason: reason),
  );
}

/// Fake [Transport] that captures sent messages and allows tests to emit
/// incoming messages on demand via [emit].
class FakeTransport implements Transport {
  FakeTransport();

  final StreamController<MessageEnvelope> _controller =
      StreamController<MessageEnvelope>.broadcast();

  final List<MessageEnvelope> sentMessages = [];

  /// Queues a decoded message into the incoming stream.
  void emit(MessageEnvelope msg) => _controller.add(msg);

  /// Clears sent-messages history (for multi-handshake tests on the same
  /// instance).
  void reset() => sentMessages.clear();

  @override
  Stream<MessageEnvelope> get incoming => _controller.stream;

  @override
  void send(MessageEnvelope msg) => sentMessages.add(msg);

  @override
  TransportStatus status = TransportStatus.connected;

  @override
  Future<void> connect(Uri uri) async {}

  @override
  Future<void> close() async {
    await _controller.close();
  }
}

/// Fake [KeyStoreInterface] that returns a fixed base64 signature and
/// captures the challenge bytes handed to [sign].
class FakeKeyStore implements KeyStoreInterface {
  FakeKeyStore(this._signature);

  final String _signature;
  List<int>? capturedChallenge;

  @override
  Future<String> sign(List<int> challenge) async {
    capturedChallenge = List<int>.from(challenge);
    return _signature;
  }

  @override
  Future<String> generateKeyPair() async =>
      throw UnimplementedError('not used by AuthHandshaker');

  @override
  Future<String?> getPublicKey() async =>
      throw UnimplementedError('not used by AuthHandshaker');
}

/// Fake [FingerprintStore] with a mutable persisted fingerprint.
class FakeFingerprintStore implements FingerprintStore {
  FakeFingerprintStore(this.fingerprint);

  String? fingerprint;

  @override
  Future<String?> getFingerprint() async => fingerprint;

  @override
  Future<void> setFingerprint(String fingerprint) async {
    this.fingerprint = fingerprint;
  }

  @override
  Future<void> close() async {}
}
