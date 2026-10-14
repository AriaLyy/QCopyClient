// T-22 unit tests: PairingGuideNotifier state machine (UI §6, AC-T22-1..6).
//
// Seam under test: PairingGuideNotifier — the Riverpod AsyncNotifier that
// drives the pairing flow over the v1.2.1 REST SPAKE2 handshake (hello →
// fingerprint confirm → complete → gateway AUTH). Providers are overridden
// with in-memory fakes so no real mDNS / sockets / Keychain I/O occurs.
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart'
    show SecureStorageBackend;
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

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

/// Records the gateway AUTH leg of the flow and replays a canned result.
/// The v1.2.1 guide pairs over REST, so startPairing/confirm are unused.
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
  String? lastDeviceId;

  @override
  Future<LanPairingChallenge> startPairing({
    required String host,
    required int port,
    required String pairCode,
    required String deviceName,
    required String platform,
  }) async {
    startCalls++;
    lastHost = host;
    lastPort = port;
    lastPairCode = pairCode;
    lastPlatform = platform;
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
    lastHost = host;
    lastPort = port;
    lastDeviceId = deviceId;
    final error = confirmError;
    if (error != null) throw error;
    return result!;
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

/// REST pairing transport fake: replays canned hello/complete, records the
/// endpoint + complete requests.
class _FakeRestTransport implements PairingTransport {
  String? host;
  int? port;
  final List<String> helloPairingIds = [];
  final List<PairingCompleteRequest> completeRequests = [];
  PairingHelloResponse helloResponse = const PairingHelloResponse(
    serverId: 'srv-0001',
    serverFingerprint: _kFingerprint,
    protoVersion: 'v1',
    serverPubkeySpake2Base64: 'AAAA',
  );
  PairingCompleteResponse completeResponse = const PairingCompleteResponse(
    deviceId: 'dev-77',
    serverCertPem: '-----BEGIN CERTIFICATE-----\nAbC\n-----END',
    serverSignature: 'c2ln',
    pairedAt: 1700000000000,
  );
  Object? helloError;
  Object? completeError;

  @override
  void setEndpoint(String host, int port) {
    this.host = host;
    this.port = port;
  }

  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) async {
    helloPairingIds.add(request.pairingId);
    final error = helloError;
    if (error != null) throw error;
    return helloResponse;
  }

  @override
  Future<PairingCompleteResponse> complete(
      PairingCompleteRequest request) async {
    completeRequests.add(request);
    final error = completeError;
    if (error != null) throw error;
    return completeResponse;
  }
}

/// SPAKE2 seam fake: deterministic pub/secret without real crypto.
class _StaticSpake2 implements Spake2Client {
  final passwords = <String>[];
  final pairingIds = <String>[];

  @override
  Spake2Session start({required String password, required String pairingId}) {
    passwords.add(password);
    pairingIds.add(pairingId);
    return _StaticSession();
  }
}

class _StaticSession implements Spake2Session {
  @override
  List<int> publicKey() => [1, 2, 3];

  @override
  List<int> finish(List<int> peerPublicKey) => List<int>.filled(32, 9);
}

class _FakeKeyStore implements KeyStoreInterface {
  /// base64 of bytes 00 01 .. 07 → hex 0001020304050607.
  static const String publicKeyB64 = 'AAECAwQFBgc=';

  @override
  Future<String> generateKeyPair() async => publicKeyB64;

  @override
  Future<String?> getPublicKey() async => publicKeyB64;

  @override
  Future<String> sign(List<int> challenge) async => 'c2ln';
}

class _MemFingerprintStore implements FingerprintStore {
  String? _value;
  @override
  Future<void> close() async {}
  @override
  Future<String?> getFingerprint() async => _value;
  @override
  Future<void> setFingerprint(String fingerprint) async => _value = fingerprint;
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

DiscoveredServer _server({String id = 'a1b2c3d4'}) {
  return DiscoveredServer(
    hostname: 'QCopy-$id',
    ip: '192.168.1.10',
    port: 8443,
    serverId: id,
  );
}

ProviderContainer _container({
  MdnsInterface? mdns,
  LanPairingClient? client,
  SecureTrustStore? trust,
  _FakeRestTransport? rest,
  _StaticSpake2? spake2,
  KeyStoreInterface? keystore,
  FingerprintStore? fingerprintStore,
}) {
  final container = ProviderContainer(overrides: [
    pairingGuideMdnsProvider.overrideWithValue(mdns ?? _FakeMdns(const [])),
    lanPairingClientProvider.overrideWithValue(
        client ?? _FakePairingClient(challenge: _challenge(), result: _result())),
    pairingServiceProvider.overrideWithValue(
      PairingService(
        transport: rest ?? _FakeRestTransport(),
        spake2: spake2 ?? _StaticSpake2(),
        keystore: keystore ?? _FakeKeyStore(),
        fingerprintStore: fingerprintStore ?? _MemFingerprintStore(),
        random: Random(1),
      ),
    ),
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

/// Drives the flow to the fingerprint step (hello received).
Future<void> _reachFingerprint(
  ProviderContainer container,
  PairingGuideNotifier notifier,
) async {
  notifier.setHostPort('192.168.1.10:8443');
  notifier.setPairingCode('ABCD2345');
  notifier.setTotp('123456');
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

    test('selectServer pre-fills host:port and advances to hostInput',
        () async {
      final container = _container();
      final notifier = await _read(container);

      notifier.selectServer(_server(id: 'aabbccdd'));

      final s = _state(container);
      expect(s.step, PairingStep.hostInput);
      expect(s.hostPort, '192.168.1.10:8443');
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

  group('AC-T22-2: pairing-code input → hello', () {
    test('invalid inputs keep step 1 with error sentinels, no dial',
        () async {
      final rest = _FakeRestTransport();
      final container = _container(rest: rest);
      final notifier = await _read(container);

      notifier.enterManually();
      notifier.setHostPort('not-a-host');
      notifier.setPairingCode('XYZ');
      await notifier.startPairing();

      final s = _state(container);
      expect(s.step, PairingStep.hostInput);
      expect(s.hostPortError, isNotNull);
      expect(s.pairingCodeError, isNotNull);
      expect(rest.helloPairingIds, isEmpty);
    });

    test('valid inputs call REST hello and land on the fingerprint step',
        () async {
      final rest = _FakeRestTransport();
      final container = _container(rest: rest);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingCode('abcd2345');
      notifier.setTotp('123456');
      await notifier.startPairing();

      final s = _state(container);
      expect(s.step, PairingStep.fingerprint);
      expect(s.serverFingerprint, _kFingerprint);
      expect(s.fingerprintDisplay, 'a1b2c3d4 e5f6a7b8');
      expect(rest.host, '192.168.1.10');
      expect(rest.port, 8443);
      expect(rest.helloPairingIds.single, 'ABCD2345'); // uppercased
    });

    test('connect failure stays on step 1 with the inline error', () async {
      final rest = _FakeRestTransport();
      rest.helloError = const PairingHttpException(
        statusCode: 0,
        code: null,
        reason: 'http error: Connection refused',
      );
      final container = _container(rest: rest);
      final notifier = await _read(container);

      notifier.enterManually();
      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingCode('ABCD2345');
      notifier.setTotp('123456');
      await notifier.startPairing();

      final s = _state(container);
      expect(s.step, PairingStep.hostInput);
      expect(s.isConnecting, isFalse);
      expect(s.helloError, contains('refused'));
    });

    test('rejected invitation (NOT_FOUND) routes to the failure step',
        () async {
      final rest = _FakeRestTransport();
      rest.helloError = const PairingHttpException(
        statusCode: 404,
        code: 'NOT_FOUND',
        reason: 'pairing session not found',
      );
      final container = _container(rest: rest);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingCode('ZZZZZZZZ');
      notifier.setTotp('123456');
      await notifier.startPairing();

      final s = _state(container);
      expect(s.step, PairingStep.failure);
      expect(s.failureCode, PairingErrorCode.spake2Fail);
      expect(s.helloError, isNull);
    });
  });

  group('AC-T22-3: fingerprint gate', () {
    test('confirm requires an explicit match selection', () async {
      final rest = _FakeRestTransport();
      final client = _FakePairingClient(
        challenge: _challenge(),
        result: _result(),
      );
      final container = _container(rest: rest, client: client);
      final notifier = await _read(container);
      await _reachFingerprint(container, notifier);

      await notifier.confirmAndPair();

      final s = _state(container);
      expect(s.step, PairingStep.fingerprint);
      expect(rest.completeRequests, isEmpty);
      expect(client.authenticateCalls, 0);
    });

    test('confirmed fingerprint completes pairing and persists trust',
        () async {
      final rest = _FakeRestTransport();
      final client = _FakePairingClient(
        challenge: _challenge(),
        result: _result(),
      );
      final trust = _RecordingTrustStore();
      final spake2 = _StaticSpake2();
      final container = _container(
          rest: rest, client: client, trust: trust, spake2: spake2);
      final notifier = await _read(container);
      await _reachFingerprint(container, notifier);

      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      await notifier.confirmAndPair();

      final s = _state(container);
      expect(s.step, PairingStep.success);
      expect(s.result?.deviceId, 'dev-77');
      // SPAKE2 password = the TOTP; identities bind the pairing id.
      expect(spake2.passwords.single, '123456');
      expect(spake2.pairingIds.single, 'ABCD2345');
      // The device pubkey travels as lowercase hex (v1.2.1).
      expect(rest.completeRequests.single.clientEd25519PubkeyHex,
          '0001020304050607');
      // Gateway session AUTH ran with the assigned device id on 9443.
      expect(client.authenticateCalls, 1);
      expect(client.lastDeviceId, 'dev-77');
      expect(client.lastPort, 9443);
      // Trust material: device id + GATEWAY address + cert.
      expect(trust.deviceIdWrites, ['dev-77']);
      expect(trust.hubAddressWrites, ['192.168.1.10:9443']);
      // The REST endpoint pairing ran against is stored separately — file
      // upload/download cannot reach the raw-TCP gateway port (contract §6).
      expect(trust.restAddressWrites, ['http://192.168.1.10:8443']);
      expect(trust.certWrites, isNotEmpty);
    });

    test('BLOCKED at complete routes to the failure step with minutes',
        () async {
      final rest = _FakeRestTransport();
      rest.completeError = const PairingHttpException(
        statusCode: 429,
        code: 'BLOCKED',
        reason: 'ip blocked',
      );
      final container = _container(rest: rest);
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
      final rest = _FakeRestTransport();
      rest.helloError = const PairingHttpException(
        statusCode: 404,
        code: 'NOT_FOUND',
        reason: 'pairing session not found',
      );
      final container = _container(rest: rest);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingCode('ZZZZZZZZ');
      notifier.setTotp('123456');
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
    test('canProceedFromHostInput requires host, pairing id and totp', () {
      const s1 = PairingGuideState(hostPort: '', pairingCode: '');
      expect(s1.canProceedFromHostInput, isFalse);

      const s2 =
          PairingGuideState(hostPort: '192.168.1.10:8443', pairingCode: '');
      expect(s2.canProceedFromHostInput, isFalse);

      const s3 = PairingGuideState(
          hostPort: '192.168.1.10:8443', pairingCode: 'ABCD2345');
      expect(s3.canProceedFromHostInput, isFalse);

      const s4 = PairingGuideState(
          hostPort: '192.168.1.10:8443',
          pairingCode: 'ABCD2345',
          totp: '123456');
      expect(s4.canProceedFromHostInput, isTrue);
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
}
