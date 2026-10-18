// T-22 unit tests: PairingGuideNotifier state machine (UI §6, AC-T22-1..6).
//
// Seam under test: PairingGuideNotifier — the Riverpod Notifier that drives
// the LAN PAIR_BY_CODE handshake (PAIR_BY_CODE → AUTH_CHALLENGE → fingerprint
// confirm → AUTH_PROOF → AUTH_OK). Providers are overridden with in-memory
// fakes so no real mDNS / sockets / Keychain I/O occurs.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';

class _FakeMdns implements MdnsInterface {
  _FakeMdns(this._servers);
  final List<DiscoveredServer> _servers;

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return List.of(_servers);
  }
}

class _ThrowingMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    throw Exception('mDNS unavailable');
  }
}

/// Records the PAIR_BY_CODE exchange and replays canned outcomes.
class _FakePairingClient implements LanPairingClient {
  _FakePairingClient({
    this.challenge,
    this.result,
  });

  LanPairingChallenge? challenge;
  Object? startError;
  LanPairingResult? result;
  Object? confirmError;

  int startCalls = 0;
  int confirmCalls = 0;
  int authenticateCalls = 0;
  String? lastPairCode;
  String? lastHost;
  int? lastPort;
  String? lastPlatform;
  String? lastDeviceName;
  String? lastTotp;

  @override
  Future<LanPairingChallenge> startPairing({
    required String host,
    required int port,
    required String pairCode,
    required String deviceName,
    required String platform,
    String totp = '',
  }) async {
    startCalls++;
    lastHost = host;
    lastPort = port;
    lastPairCode = pairCode;
    lastPlatform = platform;
    lastDeviceName = deviceName;
    lastTotp = totp;
    final error = startError;
    if (error != null) throw error;
    return challenge!;
  }

  @override
  Future<LanPairingResult> confirm(LanPairingChallenge challenge) async {
    confirmCalls++;
    final error = confirmError;
    if (error != null) throw error;
    return result!;
  }

  @override
  Future<LanPairingResult> authenticate({
    required String host,
    required int port,
    required String deviceId,
  }) async {
    authenticateCalls++;
    throw UnimplementedError('guide pairs via PAIR_BY_CODE, not direct AUTH');
  }

  @override
  KeyStoreInterface get keystore => throw UnimplementedError();

  @override
  FingerprintStore? get fingerprintStore => null;
}

/// Test-only challenge stand-in (never handed to the real client).
class _TestChallenge implements LanPairingChallenge {
  const _TestChallenge(this.fingerprint);

  @override
  final String fingerprint;

  @override
  String get serverChallengeHex => '01' * 32;

  @override
  String get serverCertPem => '-----BEGIN CERTIFICATE-----';

  @override
  String get serverEphemeralPubBase64 => '';

  @override
  void close() {}
}

class _RecordingTrustStore implements SecureTrustStore {
  final deviceIdWrites = <String>[];
  final hubAddressWrites = <String>[];
  final restAddressWrites = <String>[];
  final certWrites = <String>[];

  @override
  SecureDeviceIdStore get deviceIdStore => _DeviceIdRecorder(deviceIdWrites);

  @override
  SecureHubAddressStore get hubAddressStore =>
      _HubAddressRecorder(hubAddressWrites);

  @override
  SecureHubAddressStore get restAddressStore =>
      _HubAddressRecorder(restAddressWrites);

  @override
  SecureServerCertStore get serverCertStore => _CertRecorder(certWrites);

  @override
  SecureStorageBackend get backend => throw UnimplementedError();

  @override
  SecureFingerprintStore get fingerprintStore => throw UnimplementedError();

  @override
  Future<void> clearTrust() async {}
}

class _DeviceIdRecorder implements SecureDeviceIdStore {
  _DeviceIdRecorder(this.writes);
  final List<String> writes;

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String deviceId) async => writes.add(deviceId);
}

class _HubAddressRecorder implements SecureHubAddressStore {
  _HubAddressRecorder(this.writes);
  final List<String> writes;

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String hostPort) async => writes.add(hostPort);
}

class _CertRecorder implements SecureServerCertStore {
  _CertRecorder(this.writes);
  final List<String> writes;

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String pem) async => writes.add(pem);
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

const _kFingerprint = 'a1b2c3d4e5f6a7b8';

LanPairingChallenge _challenge() => const _TestChallenge(_kFingerprint);

LanPairingResult _result() => const LanPairingResult(
      deviceId: 'dev-77',
      serverFingerprint: _kFingerprint,
      serverCertPem: '-----BEGIN CERTIFICATE-----\nAbC\n-----END',
      serverTs: 1700000000000,
    );

/// Mirrors the real hub mDNS TXT: `port` = LAN gateway (9443),
/// `api_port` = REST endpoint used for file transfer after pairing.
DiscoveredServer _server({String id = 'a1b2c3d4'}) {
  return DiscoveredServer(
    hostname: 'QCopy-$id',
    ip: '192.168.1.10',
    port: 9443,
    serverId: id,
    apiPort: 19444,
  );
}

ProviderContainer _container({
  MdnsInterface? mdns,
  LanPairingClient? client,
  SecureTrustStore? trust,
}) {
  final container = ProviderContainer(overrides: [
    pairingGuideMdnsProvider.overrideWithValue(mdns ?? _FakeMdns(const [])),
    lanPairingClientProvider.overrideWithValue(
        client ?? _FakePairingClient(challenge: _challenge(), result: _result())),
    guideTrustStoreProvider.overrideWithValue(trust ?? _RecordingTrustStore()),
    deviceNameProvider.overrideWithValue('test-pc'),
    platformNameProvider.overrideWithValue('windows'),
  ]);
  addTearDown(container.dispose);
  return container;
}

/// Reads the notifier, pumping microtasks so the build settles.
Future<PairingGuideNotifier> _read(ProviderContainer container) async {
  container.read(pairingGuideNotifierProvider);
  await Future<void>.delayed(Duration.zero);
  return container.read(pairingGuideNotifierProvider.notifier);
}

PairingGuideState _state(ProviderContainer container) {
  return container.read(pairingGuideNotifierProvider);
}

/// Drives the flow to the fingerprint step (AUTH_CHALLENGE received).
Future<void> _reachFingerprint(
  ProviderContainer container,
  PairingGuideNotifier notifier,
) async {
  notifier.setHostPort('192.168.1.10:9443');
  notifier.setPairingCode('ABCD2345');
  await notifier.startPairing();
  expect(_state(container).step, PairingStep.fingerprint);
}

void main() {
  group('AC-T22-1: discovery', () {
    test('initial state is discovery step with empty list', () async {
      final container = _container();
      await _read(container);

      final s = _state(container);
      expect(s.step, PairingStep.discovery);
      expect(s.discoveredServers, isEmpty);
      expect(s.isDiscovering, isFalse);
    });

    test('startDiscovery populates server list from mDNS', () async {
      final container = _container(
        mdns: _FakeMdns([_server(id: 'aabbccdd'), _server(id: '11223344')]),
      );
      final notifier = await _read(container);

      await notifier.startDiscovery();

      final s = _state(container);
      expect(s.discoveredServers, hasLength(2));
      expect(s.isDiscovering, isFalse);
    });

    test('mDNS exception yields empty list (no throw)', () async {
      final container = _container(mdns: _ThrowingMdns());
      final notifier = await _read(container);

      await notifier.startDiscovery();

      final s = _state(container);
      expect(s.discoveredServers, isEmpty);
      expect(s.isDiscovering, isFalse);
    });

    test('selectServer pre-fills the gateway address and advances to step 1',
        () async {
      final container = _container();
      final notifier = await _read(container);

      notifier.selectServer(_server(id: 'aabbccdd'));

      final s = _state(container);
      expect(s.step, PairingStep.hostInput);
      expect(s.hostPort, '192.168.1.10:9443');
    });

    test('enterManually advances to hostInput with empty address', () async {
      final container = _container();
      final notifier = await _read(container);

      notifier.enterManually();

      final s = _state(container);
      expect(s.step, PairingStep.hostInput);
      expect(s.hostPort, isEmpty);
    });
  });

  group('AC-T22-2: pairing-code input → PAIR_BY_CODE', () {
    test('invalid inputs keep step 1 with error sentinels, no dial',
        () async {
      final client = _FakePairingClient();
      final container = _container(client: client);
      final notifier = await _read(container);

      notifier.enterManually();
      notifier.setHostPort('not-a-host');
      notifier.setPairingCode('XYZ');
      await notifier.startPairing();

      final s = _state(container);
      expect(s.step, PairingStep.hostInput);
      expect(s.hostPortError, isNotNull);
      expect(s.pairingCodeError, isNotNull);
      expect(client.startCalls, 0);
    });

    test('valid inputs dial the gateway with the uppercased code and land on '
        'the fingerprint step', () async {
      final client = _FakePairingClient(challenge: _challenge());
      final container = _container(client: client);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:9443');
      notifier.setPairingCode('abcd2345');
      notifier.setTotp('12a345'); // non-digits filtered by the setter
      expect(_state(container).totp, '12345');
      await notifier.startPairing();

      final s = _state(container);
      expect(s.step, PairingStep.fingerprint);
      expect(s.serverFingerprint, _kFingerprint);
      expect(s.fingerprintDisplay, 'a1b2c3d4 e5f6a7b8');
      expect(client.startCalls, 1);
      expect(client.lastHost, '192.168.1.10');
      expect(client.lastPort, 9443);
      expect(client.lastPairCode, 'ABCD2345'); // uppercased
      expect(client.lastPlatform, 'windows');
      expect(client.lastDeviceName, 'test-pc');
      expect(client.lastTotp, '12345'); // digits-only, passed to the wire
    });

    test('connect failure stays on step 1 with the inline error', () async {
      final client = _FakePairingClient();
      client.startError = LanPairingException(
        LanPairingErrorCode.network,
        'connect failed: Connection refused',
      );
      final container = _container(client: client);
      final notifier = await _read(container);

      notifier.enterManually();
      notifier.setHostPort('192.168.1.10:9443');
      notifier.setPairingCode('ABCD2345');
      await notifier.startPairing();

      final s = _state(container);
      expect(s.step, PairingStep.hostInput);
      expect(s.isConnecting, isFalse);
      expect(s.connectError, contains('refused'));
    });

    test('rejected code (NOT_FOUND) routes to the failure step', () async {
      final client = _FakePairingClient();
      client.startError = LanPairingException(
        LanPairingErrorCode.invalidCode,
        'invalid pairing code',
      );
      final container = _container(client: client);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:9443');
      notifier.setPairingCode('ZZZZZZZZ');
      await notifier.startPairing();

      final s = _state(container);
      expect(s.step, PairingStep.failure);
      expect(s.failureCode, PairingErrorCode.spake2Fail);
      expect(s.connectError, isNull);
    });

    test('expired code routes to the failure step with the expired message',
        () async {
      final client = _FakePairingClient();
      client.startError = LanPairingException(
        LanPairingErrorCode.expired,
        'pairing code expired',
      );
      final container = _container(client: client);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:9443');
      notifier.setPairingCode('ABCD2345');
      await notifier.startPairing();

      final s = _state(container);
      expect(s.step, PairingStep.failure);
      expect(s.failureCode, PairingErrorCode.expired);
    });
  });

  group('AC-T22-3: fingerprint gate', () {
    test('confirm requires an explicit match selection', () async {
      final client = _FakePairingClient(
        challenge: _challenge(),
        result: _result(),
      );
      final container = _container(client: client);
      final notifier = await _read(container);
      await _reachFingerprint(container, notifier);

      await notifier.confirmAndPair();

      final s = _state(container);
      expect(s.step, PairingStep.fingerprint);
      expect(client.confirmCalls, 0);
    });

    test('confirmed fingerprint completes pairing and persists trust',
        () async {
      final client = _FakePairingClient(
        challenge: _challenge(),
        result: _result(),
      );
      final trust = _RecordingTrustStore();
      final container = _container(client: client, trust: trust);
      final notifier = await _read(container);
      // Discovered path: selectServer records the mDNS api_port that the
      // REST address write below depends on.
      notifier.selectServer(_server());
      await _reachFingerprint(container, notifier);

      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      await notifier.confirmAndPair();

      final s = _state(container);
      expect(s.step, PairingStep.success);
      expect(s.result?.deviceId, 'dev-77');
      // The proof leg ran once; the guide never dials the direct-AUTH path.
      expect(client.confirmCalls, 1);
      expect(client.authenticateCalls, 0);
      // Trust material: device id + GATEWAY address + cert. The fingerprint
      // itself is persisted by the real client's confirm().
      expect(trust.deviceIdWrites, ['dev-77']);
      expect(trust.hubAddressWrites, ['192.168.1.10:9443']);
      // Discovered hub: the REST endpoint comes from mDNS api_port — file
      // upload/download cannot reach the raw-TCP gateway port.
      expect(trust.restAddressWrites, ['http://192.168.1.10:19444']);
      expect(trust.certWrites, isNotEmpty);
    });

    test('manually-entered hub skips the REST address (startup self-heal '
        'fills it later)', () async {
      final client = _FakePairingClient(
        challenge: _challenge(),
        result: _result(),
      );
      final trust = _RecordingTrustStore();
      final container = _container(client: client, trust: trust);
      final notifier = await _read(container);

      notifier.enterManually();
      await _reachFingerprint(container, notifier);
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      await notifier.confirmAndPair();

      final s = _state(container);
      expect(s.step, PairingStep.success);
      expect(trust.hubAddressWrites, ['192.168.1.10:9443']);
      expect(trust.restAddressWrites, isEmpty);
    });

    test('BLOCKED at proof routes to the failure step with minutes', () async {
      final client = _FakePairingClient(
        challenge: _challenge(),
        result: _result(),
      );
      client.confirmError = LanPairingException(
        LanPairingErrorCode.blocked,
        'ip blocked',
      );
      final container = _container(client: client);
      final notifier = await _read(container);
      await _reachFingerprint(container, notifier);

      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      await notifier.confirmAndPair();

      final s = _state(container);
      expect(s.step, PairingStep.failure);
      expect(s.failureCode, PairingErrorCode.blocked);
      expect(s.blockedMinutes, 5);
    });
  });

  group('failure recovery', () {
    test('retryFromHostInput returns to step 1 and clears failure', () async {
      final client = _FakePairingClient();
      client.startError = LanPairingException(
        LanPairingErrorCode.invalidCode,
        'invalid pairing code',
      );
      final container = _container(client: client);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:9443');
      notifier.setPairingCode('ZZZZZZZZ');
      await notifier.startPairing();
      expect(_state(container).step, PairingStep.failure);

      notifier.retryFromHostInput();

      final s = _state(container);
      expect(s.step, PairingStep.hostInput);
      expect(s.failureCode, isNull);
      expect(s.serverFingerprint, isNull);
      expect(s.fingerprintConfirm, FingerprintConfirm.none);
    });

    test('retryFromDiscovery returns to discovery step', () async {
      final container = _container();
      final notifier = await _read(container);
      notifier.selectServer(_server());
      expect(_state(container).step, PairingStep.hostInput);

      notifier.retryFromDiscovery();
      await Future<void>.delayed(Duration.zero);

      expect(_state(container).step, PairingStep.discovery);
    });
  });

  group('PairingGuideState (pure data)', () {
    test('canProceedFromHostInput requires host and pairing code', () {
      const s1 = PairingGuideState(hostPort: '', pairingCode: '');
      expect(s1.canProceedFromHostInput, isFalse);

      const s2 =
          PairingGuideState(hostPort: '192.168.1.10:9443', pairingCode: '');
      expect(s2.canProceedFromHostInput, isFalse);

      const s3 = PairingGuideState(
          hostPort: '192.168.1.10:9443', pairingCode: 'ABCD2345');
      expect(s3.canProceedFromHostInput, isTrue);
    });

    test('fingerprintDisplay returns null without a fingerprint', () {
      const s = PairingGuideState();
      expect(s.fingerprintDisplay, isNull);
    });

    test('fingerprintDisplay formats as two 8-char groups', () {
      const s = PairingGuideState(serverFingerprint: _kFingerprint);
      expect(s.fingerprintDisplay, 'a1b2c3d4 e5f6a7b8');
    });
  });

  group('mobile QR path: applyScannedPairing', () {
    test('address comes from the selected hub, never from the QR', () async {
      final client = _FakePairingClient(challenge: _challenge(), result: _result());
      final container = _container(client: client);
      final notifier = await _read(container);
      notifier.selectServer(_server()); // 192.168.1.10:9443 (gateway)

      await notifier.applyScannedPairing(_qr());

      // The QR's own host/port (REST 8443) must not retarget the dial.
      expect(client.lastHost, '192.168.1.10');
      expect(client.lastPort, 9443);
      expect(client.lastPairCode, 'ABCD2345');
      expect(_state(container).step, PairingStep.fingerprint);
    });

    test('a lone discovered hub supplies the address when none is selected',
        () async {
      final client = _FakePairingClient(challenge: _challenge(), result: _result());
      final container =
          _container(client: client, mdns: _FakeMdns([_server()]));
      final notifier = await _read(container);
      await notifier.startDiscovery();

      await notifier.applyScannedPairing(_qr());

      expect(client.lastHost, '192.168.1.10');
      expect(client.lastPort, 9443);
      expect(_state(container).step, PairingStep.fingerprint);
    });

    test('ambiguous discovery parks the pairing material on the input step',
        () async {
      final client = _FakePairingClient(challenge: _challenge(), result: _result());
      final container = _container(
          client: client,
          mdns: _FakeMdns([
            _server(id: 'a1b2c3d4'),
            _server(id: 'ffff000011112222'),
          ]));
      final notifier = await _read(container);
      await notifier.startDiscovery();

      await notifier.applyScannedPairing(_qr());

      final s = _state(container);
      expect(client.startCalls, 0);
      expect(s.step, PairingStep.hostInput);
      expect(s.hostPortError, isNotNull);
      expect(s.pairingCode, 'ABCD2345');
    });

    test('the 6-digit code is derived from the QR seed at dial time', () async {
      final client = _FakePairingClient(challenge: _challenge(), result: _result());
      final container = _container(client: client);
      final notifier = await _read(container);
      notifier.selectServer(_server());

      await notifier.applyScannedPairing(_qr());

      // Tolerate a step boundary crossed while the wizard was dialling.
      final now = DateTime.now();
      final accepted = <String>[];
      for (final skew in [-1, 0, 1]) {
        accepted.add(await const TotpGenerator().generate(
          secret: _base32('JBSWY3DPEHPK3PXP'),
          at: now.add(Duration(seconds: skew * 30)),
        ));
      }
      expect(accepted, contains(client.lastTotp));
      expect(client.lastTotp, hasLength(6));
    });

    test('QR without a seed keeps the typed TOTP (manual/dashboard path)',
        () async {
      final client = _FakePairingClient(challenge: _challenge(), result: _result());
      final container = _container(client: client);
      final notifier = await _read(container);
      notifier.selectServer(_server());
      notifier.setTotp('654321');

      await notifier.applyScannedPairing(_qr(secret: null));

      expect(client.lastTotp, '654321');
    });

    test('a QR reference fingerprint matching the challenge raises no warning',
        () async {
      final container = _container();
      final notifier = await _read(container);
      notifier.selectServer(_server());

      await notifier.applyScannedPairing(_qr(fp: _kFingerprint));

      expect(_state(container).qrFingerprintMismatch, isFalse);
    });

    test('a QR reference fingerprint disagreeing with the hub warns', () async {
      final container = _container();
      final notifier = await _read(container);
      notifier.selectServer(_server());

      await notifier.applyScannedPairing(_qr(fp: 'deadbeefdeadbeef'));

      final s = _state(container);
      expect(s.step, PairingStep.fingerprint);
      expect(s.qrFingerprintMismatch, isTrue);
    });

    test('a fresh discovery drops stale scan material', () async {
      final container =
          _container(mdns: _FakeMdns([_server()]));
      final notifier = await _read(container);
      await notifier.startDiscovery();
      await notifier.applyScannedPairing(_qr());

      notifier.retryFromDiscovery();
      await notifier.startDiscovery();

      final s = _state(container);
      expect(s.scannedTotpSecret, isNull);
      expect(s.scannedFingerprint, isNull);
      expect(s.qrFingerprintMismatch, isFalse);
    });
  });
}

const _kBase32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

/// RFC 4648 base32 decoder for the test's own TOTP expectation.
List<int> _base32(String input) {
  var bits = 0;
  var value = 0;
  final out = <int>[];
  for (final char in input.toUpperCase().split('')) {
    if (char == '=') continue;
    value = (value << 5) | _kBase32Alphabet.indexOf(char);
    bits += 5;
    if (bits >= 8) {
      out.add((value >> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return out;
}

/// A scanned `qcopy://pair` payload as the hub dashboard emits it.
QrPayload _qr({
  String code = 'ABCD2345',
  String? secret = 'JBSWY3DPEHPK3PXP',
  String fp = 'ffffffffffffffff',
}) =>
    QrPayload(
      host: '10.0.0.9',
      port: 8443,
      pairingId: code,
      totpSecret: secret,
      fp: fp,
      ttl: 300,
      proto: 'v1',
    );
