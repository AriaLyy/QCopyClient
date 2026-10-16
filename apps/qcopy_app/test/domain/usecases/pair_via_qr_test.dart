// T-32 (AC-T32-1..7): unit tests for the MobilePairingFlow domain use case.
//
// Seams under test (agreed via the task interface contract):
//   * MobilePairingFlow public API — submitQr / confirmFingerprint /
//     reportMismatch / submitManual / state stream.
//   * Kernel abstractions only (DIP): PairingTransport, Spake2Client,
//     KeyStoreInterface, FingerprintStore — replaced by fakes.
//   * REAL TotpGenerator + RFC 6238 test vector (independent source of truth:
//     secret "12345678901234567890" at 1970-01-01T00:00:59Z → 6-digit code
//     287082, truncated from the RFC's 8-digit 94287082).
//
// The QR fixture carries totp_secret = base32("12345678901234567890") so the
// SPAKE2 password captured by the fake Spake2 client must equal '287082'.
library;

import 'dart:math' show Random;
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Fakes (LSP: satisfy the kernel contracts without a network or platform)
// ---------------------------------------------------------------------------

class _FakeSpake2Session implements Spake2Session {
  _FakeSpake2Session(this.password);

  final String password;

  @override
  List<int> publicKey() => List<int>.filled(32, 7);

  @override
  List<int> finish(List<int> peerPublicKey) => List<int>.filled(32, 9);
}

class _RecordingSpake2 implements Spake2Client {
  final List<String> passwords = [];

  @override
  Spake2Session start({required String password, required String pairingId}) {
    passwords.add(password);
    return _FakeSpake2Session(password);
  }
}

class _FakeTransport implements PairingTransport {
  _FakeTransport();

  /// The last endpoint the flow pointed the transport at — the REST port from
  /// the QR / manual input, asserted for both paths (contract v1.2.1 §6/§7).
  (String host, int port)? endpoint;

  @override
  void setEndpoint(String host, int port) {
    endpoint = (host, port);
  }

  final List<String> helloPairingIds = [];
  final List<PairingCompleteRequest> completeRequests = [];
  PairingHelloResponse? helloResponse;
  PairingCompleteResponse? completeResponse;
  Object? helloError;
  Object? completeError;

  void failCompleteWith(String code, int status) {
    completeError = PairingHttpException(
      statusCode: status,
      code: code,
      reason: 'test:$code',
    );
  }

  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) async {
    helloPairingIds.add(request.pairingId);
    final error = helloError;
    if (error != null) throw error;
    return helloResponse ?? _defaultHello;
  }

  @override
  Future<PairingCompleteResponse> complete(
      PairingCompleteRequest request) async {
    completeRequests.add(request);
    final error = completeError;
    if (error != null) throw error;
    return completeResponse ??
        const PairingCompleteResponse(
          deviceId: 'dev-0001',
          serverCertPem: 'cert-pem',
          serverSignature: 'sig',
          pairedAt: 0,
        );
  }

  static const _defaultHello = PairingHelloResponse(
    serverId: 'srv-0001',
    serverFingerprint: 'a1b2c3d4e5f6a7b8',
    protoVersion: 'v1',
    serverPubkeySpake2Base64: 'AAAA',
  );
}

class _FakeKeystore implements KeyStoreInterface {
  String? publicKey;

  @override
  Future<String> generateKeyPair() async {
    publicKey = 'generated-pubkey';
    return publicKey!;
  }

  @override
  Future<String> sign(List<int> challenge) async => 'signature';

  @override
  Future<String?> getPublicKey() async => publicKey;
}

class _FakeFingerprintStore implements FingerprintStore {
  String? value;

  @override
  Future<String?> getFingerprint() async => value;

  @override
  Future<void> setFingerprint(String fingerprint) async {
    value = fingerprint;
  }

  @override
  Future<void> close() async {}
}

class _FakeDeviceIdStore implements DeviceIdStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String deviceId) async {
    value = deviceId;
  }
}

class _FakeHubAddressStore implements HubAddressStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String hostPort) async {
    value = hostPort;
  }
}

class _FakeServerCertStore implements ServerCertStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String pem) async {
    value = pem;
  }
}

// ---------------------------------------------------------------------------
// Fixture helpers
// ---------------------------------------------------------------------------

/// RFC 6238 vector time: 1970-01-01T00:00:59Z → TOTP('287082' for 6 digits).
final DateTime _t0 = DateTime.utc(1970, 1, 1, 0, 0, 59);

/// base32("12345678901234567890") — the RFC 6238 HMAC-SHA1 test secret.
const String _kRfcSecretBase32 = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

String _qrUri({
  String host = '192.168.1.10',
  int port = 8443,
  String pairingId = 'pid-1',
  String? totpSecret = _kRfcSecretBase32,
  String fp = 'a1b2c3d4e5f6a7b8',
  int ttl = 300,
  String proto = 'v1',
}) {
  final secret = totpSecret == null ? '' : '&totp_secret=$totpSecret';
  return 'qcopy://pair?host=$host&port=$port&pairing_id=$pairingId'
      '$secret&fp=$fp&ttl=$ttl&proto=$proto';
}

/// A valid 8-char Crockford pairing code for the manual fallback (contract
/// v1.2.1 §3.4.1 — hello requires it; I L O U are excluded from the alphabet).
const String _kPairingCode = 'ABCD2345';

/// A mutable clock the tests advance deterministically.
class _MutableClock {
  _MutableClock(this.current);

  DateTime current;

  DateTime now() => current;

  void advance(Duration d) => current = current.add(d);
}

class _Harness {
  _Harness() : clock = _MutableClock(_t0);

  final _MutableClock clock;

  late final _RecordingSpake2 spake2 = _RecordingSpake2();
  late final _FakeTransport transport = _FakeTransport();
  late final _FakeKeystore keystore = _FakeKeystore();
  late final _FakeFingerprintStore fingerprintStore = _FakeFingerprintStore();
  late final _FakeDeviceIdStore deviceIdStore = _FakeDeviceIdStore();
  late final _FakeHubAddressStore hubAddressStore = _FakeHubAddressStore();
  late final _FakeHubAddressStore restAddressStore = _FakeHubAddressStore();
  late final _FakeServerCertStore serverCertStore = _FakeServerCertStore();
  late final InMemorySecurityEventSink securityEvents =
      InMemorySecurityEventSink();

  MobilePairingFlow build() {
    final pairing = PairingService(
      transport: transport,
      spake2: spake2,
      keystore: keystore,
      fingerprintStore: fingerprintStore,
      random: _DeterministicRandom(),
    );
    return MobilePairingFlow(
      pairing: pairing,
      totp: const TotpGenerator(),
      clock: clock.now,
      securityEvents: securityEvents,
      deviceIdStore: deviceIdStore,
      hubAddressStore: hubAddressStore,
      restAddressStore: restAddressStore,
      serverCertStore: serverCertStore,
    );
  }
}

class _DeterministicRandom implements Random {
  int _next = 42;

  @override
  int nextInt(int max) {
    _next = (_next * 1103515245 + 12345) & 0x7fffffff;
    return _next % max;
  }

  @override
  double nextDouble() => nextInt(1000) / 1000;

  @override
  bool nextBool() => nextInt(2) == 0;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('base32Decode (RFC 4648)', () {
    test('decodes the RFC 6238 test secret', () {
      final bytes = base32Decode(_kRfcSecretBase32);
      expect(String.fromCharCodes(bytes), '12345678901234567890');
    });

    test('rejects invalid alphabet characters', () {
      expect(() => base32Decode('ABC1'), throwsFormatException);
    });
  });

  group('AC-T32-1 submitQr scan branches', () {
    test('a valid qcopy://pair code advances to confirmFingerprint', () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri());

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.confirmFingerprint);
      expect(s.invalidQr, isFalse);
      expect(s.qr?.pairingId, 'pid-1');
      expect(s.qr?.fp, 'a1b2c3d4e5f6a7b8');
      expect(s.scannedAt, _t0);
    });

    test('a non-QCopy code stays on the scanning step and flags invalidQr',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr('https://example.com/not-qcopy');

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.scanning);
      expect(s.invalidQr, isTrue);
      expect(s.qr, isNull);
    });

    test('a proto!=v1 code is rejected without leaving the scan page',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri(proto: 'v2'));

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.scanning);
      expect(s.invalidQr, isTrue);
    });

    test('a ttl=0 invitation is expired on scan', () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri(ttl: 0));

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.result);
      expect(s.failure?.kind, PairingFailureKind.expired);
    });

    test('a stale QR (ttl elapsed before confirm) fails expired', () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri(ttl: 300));
      h.clock.advance(const Duration(seconds: 301));
      await flow.confirmFingerprint();

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.result);
      expect(s.failure?.kind, PairingFailureKind.expired);
      expect(h.transport.completeRequests, isEmpty);
    });

    test('an invalid scan followed by a valid scan still proceeds', () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr('https://example.com/');
      await flow.submitQr(_qrUri());

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.confirmFingerprint);
      expect(s.invalidQr, isFalse);
    });

    test('state changes are emitted on the state stream', () async {
      final h = _Harness();
      final flow = h.build();

      final steps = <PairingMobileStep>[];
      final sub = flow.state.listen((s) => steps.add(s.step));
      await flow.submitQr(_qrUri());

      await sub.cancel();
      expect(steps.last, PairingMobileStep.confirmFingerprint);
    });
  });

  group('AC-T32-2 fingerprint confirm / mismatch report', () {
    test('confirmFingerprint runs the handshake through to success',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.result);
      expect(s.failure, isNull);
      expect(s.result?.deviceId, 'dev-0001');
      expect(h.transport.helloPairingIds, ['pid-1']);
      expect(h.transport.completeRequests, hasLength(1));
      // The flow points the transport at the QR's REST endpoint before hello
      // (contract v1.2.1 §7) — without it the transport has no base URL.
      expect(h.transport.endpoint, ('192.168.1.10', 8443));
    });

    test('reportMismatch aborts to scanning and records a security event',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.reportMismatch();

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.scanning);
      expect(s.mismatchReported, isTrue);
      expect(h.securityEvents.events, hasLength(1));
      expect(h.securityEvents.events.single.type,
          PairingSecurityEventType.fingerprintMismatch);
      expect(h.transport.completeRequests, isEmpty);
    });
  });

  group('AC-T32-3 same-LAN path: TOTP auto + pubkey from keystore', () {
    test('the SPAKE2 password equals the locally computed RFC 6238 TOTP',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      // RFC 6238 independent vector: 94287082 (8-digit) → 287082 (6-digit).
      expect(h.spake2.passwords, ['287082']);
    });

    test('the submitted ed25519 pubkey comes from the keystore', () async {
      final h = _Harness();
      // v1.2.1: the pubkey travels as lowercase hex — use a valid b64 fixture.
      // base64('dev-keystore-pubkey-bytes-32b!!') = 32 bytes.
      h.keystore.publicKey = 'ZGV2LWtleXN0b3JlLXB1YmtleS1ieXRlcy0zMmIhIQ==';
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      expect(
        h.transport.completeRequests.single.clientEd25519PubkeyHex,
        // hex(base64Decode('ZGV2LWtleXN0b3JlLXB1YmtleS1ieXRlcy0zMmIhIQ=='))
        '6465762d6b657973746f72652d707 5626b65792d62797465732d3332622121'.replaceAll(' ', ''),
      );
    });

    test('a hello fingerprint that disagrees with the QR fp fails safely',
        () async {
      final h = _Harness();
      h.transport.helloResponse = const PairingHelloResponse(
        serverId: 'srv-evil',
        serverFingerprint: 'ffffffffffffffff',
        protoVersion: 'v1',
        serverPubkeySpake2Base64: 'AAAA',
      );
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.result);
      expect(s.failure?.kind, PairingFailureKind.mismatch);
      expect(h.securityEvents.events, isNotEmpty);
      expect(h.transport.completeRequests, isEmpty);
    });
  });

  group('AC-T32-4 manual fallback: validation + hello', () {
    test('accepts IPv4, bracketed IPv6 and hostname with a valid port',
        () async {
      final h = _Harness();
      final flow = h.build();

      for (final hostPort in [
        '192.168.1.10:8443',
        '[::1]:8443',
        '[2001:db8::1]:9000',
        'hub.example.com:8443',
        'tailscale-node.tailnet.ts.net:8443',
      ]) {
        await flow.submitManual(hostPort, '287082', _kPairingCode);
        expect(flow.currentState.step, PairingMobileStep.confirmFingerprint,
            reason: '$hostPort should be valid');
        // Reset for the next iteration of the matrix.
        flow.resetToScan();
      }
    });

    test('rejects malformed host:port inputs with field sentinels', () async {
      final h = _Harness();
      final flow = h.build();

      for (final bad in [
        '', // empty
        '192.168.1.10', // no port
        ':8443', // no host
        '192.168.1.10:0', // port below range
        '192.168.1.10:65536', // port above range
        '192.168.1.10:8443:1', // stray colon
        'bad host:8443', // space in host
        '[::1]', // v6 without port
      ]) {
        await flow.submitManual(bad, '287082', _kPairingCode);
        expect(flow.currentState.manualHostPortError, isTrue,
            reason: '$bad should be rejected');
        expect(flow.currentState.step, PairingMobileStep.scanning,
            reason: '$bad must not advance');
      }
    });

    test('rejects a TOTP that is not exactly 6 digits', () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitManual('192.168.1.10:8443', '12345', _kPairingCode);
      expect(flow.currentState.manualTotpError, isTrue);
      expect(flow.currentState.step, PairingMobileStep.scanning);

      await flow.submitManual('192.168.1.10:8443', '12345a', _kPairingCode);
      expect(flow.currentState.manualTotpError, isTrue);
    });

    test('rejects a pairing code outside the 8-char Crockford alphabet',
        () async {
      final h = _Harness();
      final flow = h.build();

      for (final bad in [
        '', // empty
        'ABC', // too short
        'ABCD23456', // too long
        'ILOU1234', // I L O U are not in the alphabet
        'ABCD_234', // punctuation
      ]) {
        await flow.submitManual('192.168.1.10:8443', '287082', bad);
        expect(flow.currentState.manualPairingCodeError, isTrue,
            reason: '"$bad" should be rejected');
        expect(flow.currentState.step, PairingMobileStep.scanning,
            reason: '"$bad" must not advance');
      }
      expect(h.transport.helloPairingIds, isEmpty);
    });

    test('a valid manual submit sends hello with the typed pairing code',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitManual('192.168.1.10:8443', '287082', 'abcd2345');

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.confirmFingerprint);
      expect(s.manualHostPort, '192.168.1.10:8443');
      // Contract v1.2.1 §3.4.1: pairing_id is mandatory — the hub does not
      // resolve an invitation from the TOTP alone (the old CS-1 assumption).
      expect(h.transport.helloPairingIds.single, _kPairingCode);
      // The REST endpoint comes from the typed host:port, not the gateway.
      expect(h.transport.endpoint, ('192.168.1.10', 8443));
    });

    test('confirm on the manual path uses the typed TOTP as the password',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitManual('[2001:db8::1]:9000', '654321', _kPairingCode);
      await flow.confirmFingerprint();

      expect(h.spake2.passwords, ['654321']);
      expect(flow.currentState.step, PairingMobileStep.result);
      expect(flow.currentState.result?.deviceId, 'dev-0001');
    });
  });

  group('AC-T37-W6 pairing persists the hub address on success', () {
    test('QR path stores the scanned host:port (IPv4)', () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      // The session dials the LAN gateway (contract §7 default), not the
      // REST pairing port the QR carries.
      expect(h.hubAddressStore.value, '192.168.1.10:9443');
      // …and the REST port the pairing actually used is persisted alongside,
      // because file upload/download runs there (contract §6 api_port). The
      // pairing transport is plain HTTP, so the record carries the scheme.
      expect(h.restAddressStore.value, 'http://192.168.1.10:8443');
      expect(h.deviceIdStore.value, 'dev-0001');
    });

    test('QR path bracket-encodes an IPv6 host', () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri(host: 'fe80::1'));
      await flow.confirmFingerprint();

      expect(h.hubAddressStore.value, '[fe80::1]:9443');
    });

    test('manual path stores the gateway address (typed port is REST)',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitManual('[2001:db8::1]:9000', '654321', _kPairingCode);
      await flow.confirmFingerprint();

      // The typed 9000 is the pairing REST endpoint; the session dials the
      // LAN gateway on the contract default instead.
      expect(h.hubAddressStore.value, '[2001:db8::1]:9443');
      expect(h.restAddressStore.value, 'http://[2001:db8::1]:9000');
    });

    test('a failed pairing writes no hub address', () async {
      final h = _Harness();
      h.transport.completeError = const PairingHttpException(
          statusCode: 401, code: 'PAIRING_SPAKE2_FAIL', reason: 'r');
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      expect(h.hubAddressStore.value, isNull);
      expect(h.restAddressStore.value, isNull);
      // T-32 failure routing: the failure surfaces on the result step.
      expect(flow.currentState.step, PairingMobileStep.result);
      expect(flow.currentState.failure?.kind, PairingFailureKind.spake2Fail);
    });
  });

  group('AC-T37-W7 pairing persists the server certificate (TLS pinning)',
      () {
    test('a successful pairing stores the hub certificate PEM', () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      // The fake transport's PairingCompleteResponse carries this PEM.
      expect(h.serverCertStore.value, 'cert-pem');
      expect(h.deviceIdStore.value, 'dev-0001');
    });

    test('a failed pairing writes no certificate', () async {
      final h = _Harness();
      h.transport.completeError = const PairingHttpException(
          statusCode: 401, code: 'PAIRING_SPAKE2_FAIL', reason: 'r');
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      expect(h.serverCertStore.value, isNull);
    });

    test('the flow works without an injected cert store (default no-op)',
        () async {
      final h = _Harness();
      final pairing = PairingService(
        transport: h.transport,
        spake2: h.spake2,
        keystore: h.keystore,
        fingerprintStore: h.fingerprintStore,
        random: _DeterministicRandom(),
      );
      final flow = MobilePairingFlow(
        pairing: pairing,
        totp: const TotpGenerator(),
        clock: h.clock.now,
      );

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      expect(flow.currentState.step, PairingMobileStep.result);
      expect(flow.currentState.result?.deviceId, 'dev-0001');
    });
  });

  group('AC-T32-5 failure routing (six classes)', () {
    Future<PairingMobileState> failWith(Object completeError) async {
      final h = _Harness();
      h.transport.completeError = completeError;
      final flow = h.build();
      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();
      return flow.currentState;
    }

    test('PAIRING_SPAKE2_FAIL → spake2Fail', () async {
      final s = await failWith(const PairingHttpException(
          statusCode: 401, code: 'PAIRING_SPAKE2_FAIL', reason: 'r'));
      expect(s.failure?.kind, PairingFailureKind.spake2Fail);
    });

    test('PAIRING_SIG_FAIL → sigFail', () async {
      final s = await failWith(const PairingHttpException(
          statusCode: 401, code: 'PAIRING_SIG_FAIL', reason: 'r'));
      expect(s.failure?.kind, PairingFailureKind.sigFail);
    });

    test('PAIRING_USED → used', () async {
      final s = await failWith(const PairingHttpException(
          statusCode: 410, code: 'PAIRING_USED', reason: 'r'));
      expect(s.failure?.kind, PairingFailureKind.used);
    });

    test('PAIRING_EXPIRED → expired', () async {
      final s = await failWith(const PairingHttpException(
          statusCode: 410, code: 'PAIRING_EXPIRED', reason: 'r'));
      expect(s.failure?.kind, PairingFailureKind.expired);
    });

    test('BLOCKED → blocked with a retry-block countdown seed', () async {
      final s = await failWith(const PairingHttpException(
          statusCode: 429, code: 'BLOCKED', reason: 'r'));
      expect(s.failure?.kind, PairingFailureKind.blocked);
      expect(s.failure?.blockedSeconds, greaterThan(0));
    });

    test('network / unknown errors → network fallback', () async {
      final s = await failWith(const SocketException('unreachable'));
      expect(s.failure?.kind, PairingFailureKind.network);

      final s2 = await failWith(
          const PairingHttpException(statusCode: 500, code: null, reason: 'r'));
      expect(s2.failure?.kind, PairingFailureKind.network);
    });

    test('a hello-stage BLOCKED also routes to the blocked branch',
        () async {
      final h = _Harness();
      h.transport.helloError = const PairingHttpException(
          statusCode: 429, code: 'BLOCKED', reason: 'r');
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      expect(flow.currentState.failure?.kind, PairingFailureKind.blocked);
      expect(h.transport.completeRequests, isEmpty);
    });
  });

  group('AC-T32-7 success persistence + second launch gate', () {
    test('success persists the fingerprint, device_id and a keystore key',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      expect(h.fingerprintStore.value, 'a1b2c3d4e5f6a7b8');
      expect(h.keystore.publicKey, isNotNull);
      expect(h.deviceIdStore.value, 'dev-0001');
      expect(flow.currentState.result?.serverFingerprint, 'a1b2c3d4e5f6a7b8');
    });

    test('second launch: needsPairing() is false with the stored material',
        () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();

      final gate = PairDeviceUseCase(
        keystore: h.keystore,
        fingerprintStore: h.fingerprintStore,
      );
      expect(await gate.needsPairing(), isFalse);
      expect(h.deviceIdStore.value, isNotNull);
    });

    test('resetToScan clears per-attempt state for a fresh scan', () async {
      final h = _Harness();
      final flow = h.build();

      await flow.submitQr(_qrUri());
      await flow.confirmFingerprint();
      flow.resetToScan();

      final s = flow.currentState;
      expect(s.step, PairingMobileStep.scanning);
      expect(s.qr, isNull);
      expect(s.hello, isNull);
      expect(s.failure, isNull);
      expect(s.result, isNull);
      expect(s.manualHostPort, '');
    });
  });
}
