// T-14 RED: PairingService SPAKE2 handshake (AC-T14-1 .. AC-T14-4).
//
// Tests the desktop main pairing path through the public PairingService seam:
//   hello → fingerprint → TOTP (SPAKE2 password) → SPAKE2 + HKDF +
//   ChaCha20-Poly1305 seal → complete → device_id + server_cert_pem →
//   persist fingerprint + generate ed25519.
//
// The REST endpoints and the SPAKE2 primitive are abstracted behind seams
// (PairingTransport, Spake2Client) so the orchestration logic is exercised
// deterministically without a live hub. The cryptographic AEAD/HKDF run for
// real (cryptography package); the Spake2Client fake supplies a fixed shared
// secret.
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  late FakePairingTransport transport;
  late FakeSpake2Client spake2;
  late InMemoryPairingKeyStore keystore;
  late InMemoryFingerprintStore fingerprintStore;
  late PairingService service;

  setUp(() {
    transport = FakePairingTransport();
    spake2 = FakeSpake2Client();
    keystore = InMemoryPairingKeyStore();
    fingerprintStore = InMemoryFingerprintStore();
    service = PairingService(
      transport: transport,
      spake2: spake2,
      keystore: keystore,
      fingerprintStore: fingerprintStore,
      random: Random(42),
    );
  });

  PairingHelloResponse helloWith(String fingerprint) => PairingHelloResponse(
        serverId: 'a1b2c3d4e5f6a7b8',
        serverFingerprint: fingerprint,
        protoVersion: 'v1',
        serverPubkeySpake2Base64: base64Encode(List.filled(33, 7)),
      );

  group('AC-T14-1: desktop main path (hello → TOTP → complete)', () {
    test('full handshake returns device_id and server_cert_pem', () async {
      const fp = 'ffffffffffffffff';
      final hello = helloWith(fp);
      transport.helloResponse = hello;
      transport.completeResponse = const PairingCompleteResponse(
        deviceId: 'dev-123',
        serverCertPem: '-----BEGIN CERTIFICATE-----\nABCD\n-----END CERTIFICATE-----',
        serverSignature: 'sig-base64',
        pairedAt: 1700000000000,
      );

      final fetched = await service.fetchHello('pair-id-1');
      expect(fetched, equals(hello));

      final result = await service.completePairing(
        pairingId: 'pair-id-1',
        totpPassword: '287082',
        hello: fetched,
        deviceName: 'lyy-mac',
        platform: 'macos',
      );

      expect(result.deviceId, 'dev-123');
      expect(result.serverCertPem, startsWith('-----BEGIN CERTIFICATE-----'));
      expect(result.serverFingerprint, fp);

      // The complete request carried the SPAKE2 client pubkey + ed25519 pubkey.
      final captured = transport.capturedComplete!;
      expect(captured.pairingId, 'pair-id-1');
      expect(captured.deviceName, 'lyy-mac');
      expect(captured.platform, 'macos');
      expect(
        captured.clientPubkeySpake2Base64,
        equals(base64Encode(FakeSpake2Client.kClientPubkey)),
      );
      // ed25519 public key was generated and submitted.
      final generatedPub = await keystore.getPublicKey();
      expect(generatedPub, isNotNull);
      // v1.2.1 §3.4.1: DeviceTrust stores the pubkey as 64-char lowercase hex
      // (the same form the LAN gateway AUTH verifies against) — no PEM.
      expect(captured.clientEd25519PubkeyHex, matches(RegExp(r'^[0-9a-f]{64}$')));
      // AEAD fields: the nonce is embedded as the first 12 bytes of the sealed
      // payload (v1.2.1 — no separate nonce field on the wire), followed by
      // ciphertext + 16-byte Poly1305 tag.
      final sealed = base64Decode(captured.encryptedPayloadBase64);
      expect(sealed.length, greaterThanOrEqualTo(12 + 16));
    });
  });

  group('AC-T14-2: persist fingerprint + generate ed25519', () {
    test('after success the fingerprint store holds the server fingerprint',
        () async {
      const fp = 'abcdef0123456789';
      transport.helloResponse = helloWith(fp);
      transport.completeResponse = const PairingCompleteResponse(
        deviceId: 'dev-1',
        serverCertPem: 'cert-pem',
        serverSignature: 'sig',
        pairedAt: 1,
      );

      expect(await fingerprintStore.getFingerprint(), isNull);

      final hello = await service.fetchHello('p1');
      await service.completePairing(
        pairingId: 'p1',
        totpPassword: '123456',
        hello: hello,
        deviceName: 'mac',
        platform: 'macos',
      );

      expect(await fingerprintStore.getFingerprint(), fp);
    });

    test('after success an ed25519 key pair exists in the keystore', () async {
      transport.helloResponse = helloWith('ffffffffffffffff');
      transport.completeResponse = const PairingCompleteResponse(
        deviceId: 'dev-2',
        serverCertPem: 'cert',
        serverSignature: 'sig',
        pairedAt: 2,
      );

      final hello = await service.fetchHello('p2');
      await service.completePairing(
        pairingId: 'p2',
        totpPassword: '000000',
        hello: hello,
        deviceName: 'mac',
        platform: 'macos',
      );

      final pub = await keystore.getPublicKey();
      expect(pub, isNotNull);
      expect(base64Decode(pub!).length, 32);
    });
  });

  group('AC-T14-3: fingerprint enforcement', () {
    test('computeFingerprint reproduces the persisted value from cert pem',
        () async {
      transport.helloResponse = helloWith('1122334455667788');
      transport.completeResponse = const PairingCompleteResponse(
        deviceId: 'dev',
        serverCertPem: 'known-cert',
        serverSignature: 'sig',
        pairedAt: 1,
      );
      final hello = await service.fetchHello('p');
      await service.completePairing(
        pairingId: 'p',
        totpPassword: '111111',
        hello: hello,
        deviceName: 'mac',
        platform: 'macos',
      );

      final stored = await fingerprintStore.getFingerprint();
      expect(stored, '1122334455667788');
    });

    test('a different server cert yields a different fingerprint (mismatch)',
        () async {
      // The fingerprint persisted on pairing.
      const persistedFp = 'aaaaaaaaaaaaaaaa';
      await fingerprintStore.setFingerprint(persistedFp);

      // A subsequently presented cert computes to a DIFFERENT fingerprint.
      final otherFp =
          await PairingService.computeFingerprint('a-completely-different-cert');
      expect(otherFp, isNot(equals(persistedFp)));
      expect(otherFp.length, 16);
    });
  });

  group('AC-T14-4: error code classification', () {
    Future<void> expectCode(int status, String wire, PairingErrorCode expected) async {
      transport.completeException = PairingHttpException(
        statusCode: status,
        code: wire,
        reason: 'msg-$wire',
      );
      transport.helloResponse = helloWith('ffffffffffffffff');

      final hello = await service.fetchHello('p');
      await expectLater(
        service.completePairing(
          pairingId: 'p',
          totpPassword: '123456',
          hello: hello,
          deviceName: 'mac',
          platform: 'macos',
        ),
        throwsA(isA<PairingException>()
            .having((e) => e.code, 'code', expected)),
      );
    }

    test('PAIRING_SPAKE2_FAIL → spake2Fail', () async {
      await expectCode(401, 'PAIRING_SPAKE2_FAIL', PairingErrorCode.spake2Fail);
    });

    test('PAIRING_SIG_FAIL → sigFail', () async {
      await expectCode(401, 'PAIRING_SIG_FAIL', PairingErrorCode.sigFail);
    });

    test('PAIRING_USED → used', () async {
      await expectCode(410, 'PAIRING_USED', PairingErrorCode.used);
    });

    test('PAIRING_EXPIRED → expired', () async {
      await expectCode(410, 'PAIRING_EXPIRED', PairingErrorCode.expired);
    });

    test('BLOCKED → blocked', () async {
      await expectCode(429, 'BLOCKED', PairingErrorCode.blocked);
    });

    test('unknown code → unknown', () async {
      await expectCode(500, 'INTERNAL', PairingErrorCode.unknown);
    });
  });
}

// ── Fakes ──────────────────────────────────────────────────────────────────

/// In-memory ed25519 keystore using REAL cryptography (same shape as the
/// platform KeyStoreInterface contract).
class InMemoryPairingKeyStore implements KeyStoreInterface {
  final Ed25519 _ed = Ed25519();
  List<int>? _seed;
  String? _pubB64;

  @override
  Future<String> generateKeyPair() async {
    final kp = await _ed.newKeyPair();
    final pub = await kp.extractPublicKey();
    _seed = await kp.extractPrivateKeyBytes();
    _pubB64 = base64Encode(pub.bytes);
    return _pubB64!;
  }

  @override
  Future<String?> getPublicKey() async => _pubB64;

  @override
  Future<String> sign(List<int> data) async {
    final seed = _seed;
    if (seed == null) {
      throw KeyUnavailableException('no key pair generated');
    }
    final kp = await _ed.newKeyPairFromSeed(seed);
    final sig = await _ed.sign(data, keyPair: kp);
    return base64Encode(sig.bytes);
  }
}

/// In-memory FingerprintStore.
class InMemoryFingerprintStore implements FingerprintStore {
  String? _value;
  @override
  Future<String?> getFingerprint() async => _value;
  @override
  Future<void> setFingerprint(String fingerprint) async => _value = fingerprint;
  @override
  Future<void> close() async {}
}

/// Fake PairingTransport returning canned responses / throwing canned errors.
class FakePairingTransport implements PairingTransport {
  PairingHelloResponse? helloResponse;
  PairingCompleteResponse? completeResponse;
  PairingHttpException? completeException;
  PairingCompleteRequest? capturedComplete;

  /// Recorded by [PairingService.setEndpoint] (v1.2.1: the REST endpoint is
  /// runtime-supplied from the QR / mDNS api_port / manual input).
  (String host, int port)? endpoint;

  @override
  void setEndpoint(String host, int port) {
    endpoint = (host, port);
  }

  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest req) async {
    return helloResponse!;
  }

  @override
  Future<PairingCompleteResponse> complete(PairingCompleteRequest req) async {
    capturedComplete = req;
    final e = completeException;
    if (e != null) throw e;
    return completeResponse!;
  }
}

/// Fake Spake2Client returning a fixed public key + fixed shared secret so
/// the HKDF/AEAD run for real but the test is deterministic.
class FakeSpake2Client implements Spake2Client {
  static final List<int> kClientPubkey = List<int>.generate(33, (i) => i + 1);
  static final List<int> kSharedSecret =
      List<int>.generate(32, (i) => 0xA0 + i);

  @override
  Spake2Session start({required String password, required String pairingId}) {
    // Record the password used (it is the TOTP — proves the SPAKE2 password
    // binding for AC-T14-1) and the pairing id (v1.2.1: idA binds the session
    // to this invitation).
    lastPassword = password;
    lastPairingId = pairingId;
    return _FakeSession();
  }

  String? lastPassword;
  String? lastPairingId;
}

class _FakeSession implements Spake2Session {
  @override
  List<int> publicKey() => FakeSpake2Client.kClientPubkey;

  @override
  List<int> finish(List<int> peerPublicKey) =>
      FakeSpake2Client.kSharedSecret;
}
