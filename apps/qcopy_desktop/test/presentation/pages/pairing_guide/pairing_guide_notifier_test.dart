// T-22 unit tests: PairingGuideNotifier state machine (UI §6, AC-T22-1..6).
//
// Seam under test: PairingGuideNotifier — the Riverpod AsyncNotifier that
// drives the 5-step pairing PageView. Providers are overridden with
// in-memory fakes so no real mDNS / HTTP / Keychain I/O occurs.
import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/pairing_guide_providers.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/pairing_guide_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Test fakes
// ---------------------------------------------------------------------------

class _FakeMdns implements MdnsInterface {
  _FakeMdns(this._servers, {this.delay = Duration.zero});
  final List<DiscoveredServer> _servers;
  final Duration delay;

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (delay > Duration.zero) {
      await Future.delayed(delay);
    }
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

class _FakePairingService extends PairingService {
  _FakePairingService({
    required this.helloResponse,
    this.completeResult,
    this.completeError,
  }) : super(
          transport: _NoopTransport(),
          spake2: _NoopSpake2(),
          keystore: _NoopKeystore(),
          fingerprintStore: _NoopFingerprintStore(),
          random: Random(42),
        );

  PairingHelloResponse helloResponse;
  PairingResult? completeResult;
  PairingException? completeError;

  @override
  Future<PairingHelloResponse> fetchHello(String pairingId) async {
    return helloResponse;
  }

  @override
  Future<PairingResult> completePairing({
    required String pairingId,
    required String totpPassword,
    required PairingHelloResponse hello,
    required String deviceName,
    required String platform,
  }) async {
    if (completeError != null) {
      throw completeError!;
    }
    return completeResult ??=
        PairingResult(deviceId: 'dev-123', serverCertPem: '', serverFingerprint: hello.serverFingerprint);
  }
}

class _NoopTransport implements PairingTransport {
  @override
  Future<PairingCompleteResponse> complete(PairingCompleteRequest request) {
    throw UnimplementedError();
  }

  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) {
    throw UnimplementedError();
  }
}

class _NoopSpake2 implements Spake2Client {
  @override
  Spake2Session start({required String password}) {
    throw UnimplementedError();
  }
}

class _NoopKeystore implements KeyStoreInterface {
  @override
  Future<String?> getPublicKey() async => null;

  @override
  Future<String> generateKeyPair() async => '';

  @override
  Future<String> sign(List<int> data) async => '';
}

class _NoopFingerprintStore implements FingerprintStore {
  String? _fp;

  @override
  Future<String?> getFingerprint() async => _fp;

  @override
  Future<void> setFingerprint(String fingerprint) async {
    _fp = fingerprint;
  }

  @override
  Future<void> close() async {}
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

ProviderContainer _container({
  MdnsInterface? mdns,
  PairingService? pairing,
}) {
  final container = ProviderContainer(overrides: [
    pairingGuideMdnsProvider.overrideWithValue(mdns ?? _FakeMdns(const [])),
    if (pairing != null) pairingServiceProvider.overrideWithValue(pairing),
  ]);
  addTearDown(container.dispose);
  return container;
}

PairingHelloResponse _helloResponse({String fp = 'a1b2c3d4e5f6a7b8'}) {
  return PairingHelloResponse(
    serverId: 'srv-001',
    serverFingerprint: fp,
    protoVersion: 'v1',
    serverPubkeySpake2Base64: 'AAAA',
  );
}

DiscoveredServer _server({String id = 'a1b2c3d4'}) {
  return DiscoveredServer(
    hostname: 'QCopy-$id',
    ip: '192.168.1.10',
    port: 8443,
    serverId: id,
  );
}

/// Reads the notifier, pumps enough microtasks for async build to settle.
Future<PairingGuideNotifier> _read(ProviderContainer container) async {
  // Trigger the AsyncNotifier build.
  container.read(pairingGuideNotifierProvider);
  // Allow the async build() to complete.
  await Future.microtask(() {});
  await Future.microtask(() {});
  return container.read(pairingGuideNotifierProvider.notifier);
}

PairingGuideState _state(ProviderContainer container) {
  return container.read(pairingGuideNotifierProvider).requireValue;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('PairingGuideNotifier (AC-T22-1: discovery)', () {
    test('initial state is discovery step with empty list', () async {
      final container = _container();
      final notifier = await _read(container);
      // Trigger discovery.
      await notifier.startDiscovery();
      await Future.microtask(() {});

      final s = _state(container);
      expect(s.step, PairingStep.discovery);
      expect(s.discoveredServers, isEmpty);
      expect(s.isDiscovering, isFalse);
    });

    test('startDiscovery populates server list from mDNS', () async {
      final servers = [_server(id: 'aabbccdd'), _server(id: '11223344')];
      final container = _container(mdns: _FakeMdns(servers));
      final notifier = await _read(container);

      await notifier.startDiscovery();
      await Future.microtask(() {});

      final s = _state(container);
      expect(s.discoveredServers.length, 2);
      expect(s.isDiscovering, isFalse);
    });

    test('mDNS exception yields empty list (no throw)', () async {
      final container = _container(mdns: _ThrowingMdns());
      final notifier = await _read(container);

      await notifier.startDiscovery();
      await Future.microtask(() {});

      final s = _state(container);
      expect(s.discoveredServers, isEmpty);
      expect(s.isDiscovering, isFalse);
    });

    test('selectServer pre-fills host:port and advances to hostInput', () async {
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

  group('PairingGuideNotifier (AC-T22-2: fingerprint gate)', () {
    test('proceedToHello validates host:port and pairingId', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      // Move to hostInput step first.
      notifier.enterManually();
      // Missing pairingId and invalid host.
      notifier.setHostPort('invalid');
      await notifier.proceedToHello();
      await Future.microtask(() {});

      final s = _state(container);
      expect(s.hostPortError, 'invalid');
      expect(s.pairingIdError, 'required');
      expect(s.step, PairingStep.hostInput);
    });

    test('proceedToHello success advances to fingerprint step', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});

      final s = _state(container);
      expect(s.step, PairingStep.fingerprint);
      expect(s.helloResponse?.serverFingerprint, 'a1b2c3d4e5f6a7b8');
      expect(s.fingerprintConfirm, FingerprintConfirm.none);
    });

    test('fingerprintDisplay formats first 8 bytes as two groups', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});

      final s = _state(container);
      expect(s.fingerprintDisplay, 'a1b2c3d4 e5f6a7b8');
    });

    test('isFingerprintConfirmed is false until user selects match', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});

      var s = _state(container);
      expect(s.isFingerprintConfirmed, isFalse);

      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      s = _state(container);
      expect(s.isFingerprintConfirmed, isTrue);
    });

    test('proceedToTotp only advances when match is selected', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});

      // Without confirming — should stay.
      notifier.proceedToTotp();
      expect(_state(container).step, PairingStep.fingerprint);

      // After confirming match — should advance.
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();
      expect(_state(container).step, PairingStep.totp);
    });

    test('mismatch does not advance to TOTP', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});

      notifier.setFingerprintConfirm(FingerprintConfirm.mismatch);
      notifier.proceedToTotp();

      expect(_state(container).step, PairingStep.fingerprint);
    });
  });

  group('PairingGuideNotifier (AC-T22-3: TOTP)', () {
    test('setTotpDigit accepts single digit and pads string', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      // Navigate to TOTP step.
      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();

      // Set digit at index 0.
      notifier.setTotpDigit(0, '1');
      expect(_state(container).totp.substring(0, 1), '1');

      // Set digit at index 5.
      notifier.setTotpDigit(5, '9');
      expect(_state(container).totp.length, 6);
    });

    test('isTotpComplete is true when all 6 digits are entered', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();

      expect(_state(container).isTotpComplete, isFalse);

      notifier.pasteTotp('123456');
      expect(_state(container).isTotpComplete, isTrue);
    });

    test('pasteTotp strips non-digits and truncates to 6', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();

      notifier.pasteTotp('12-34-56-78');
      expect(_state(container).totp, '123456');
    });

    test('tickTotpCountdown decrements remaining seconds', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();

      final initial = _state(container).totpRemainingSeconds;
      notifier.tickTotpCountdown();
      expect(_state(container).totpRemainingSeconds, initial - 1);
    });

    test('countdown expiry resets TOTP input', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();

      notifier.pasteTotp('123456');
      expect(_state(container).isTotpComplete, isTrue);

      // Tick to expiry (30 ticks: 30→29→...→1→0→reset to 30).
      for (var i = 0; i < 30; i++) {
        notifier.tickTotpCountdown();
      }

      expect(_state(container).totp, isEmpty);
      expect(_state(container).totpRemainingSeconds, kTotpStepSeconds);
    });
  });

  group('PairingGuideNotifier (AC-T22-4: failure routing)', () {
    test('SPAKE2_FAIL routes to failure step with code', () async {
      final pairing = _FakePairingService(
        helloResponse: _helloResponse(),
        completeError: PairingException(
          PairingErrorCode.spake2Fail,
          'TOTP mismatch',
          statusCode: 401,
        ),
      );
      final container = _container(pairing: pairing);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();
      notifier.pasteTotp('123456');

      await notifier.startHandshake();
      await Future.microtask(() {});

      final s = _state(container);
      expect(s.step, PairingStep.failure);
      expect(s.failureCode, PairingErrorCode.spake2Fail);
    });

    test('SIG_FAIL routes to failure step with code', () async {
      final pairing = _FakePairingService(
        helloResponse: _helloResponse(),
        completeError: PairingException(
          PairingErrorCode.sigFail,
          'Signature error',
          statusCode: 401,
        ),
      );
      final container = _container(pairing: pairing);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();
      notifier.pasteTotp('123456');

      await notifier.startHandshake();
      await Future.microtask(() {});

      expect(_state(container).failureCode, PairingErrorCode.sigFail);
    });

    test('USED routes to failure step with code', () async {
      final pairing = _FakePairingService(
        helloResponse: _helloResponse(),
        completeError: PairingException(
          PairingErrorCode.used,
          'Already used',
          statusCode: 410,
        ),
      );
      final container = _container(pairing: pairing);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();
      notifier.pasteTotp('123456');

      await notifier.startHandshake();
      await Future.microtask(() {});

      expect(_state(container).failureCode, PairingErrorCode.used);
    });

    test('BLOCKED routes to failure step with blockedMinutes', () async {
      final pairing = _FakePairingService(
        helloResponse: _helloResponse(),
        completeError: PairingException(
          PairingErrorCode.blocked,
          'Rate limited',
          statusCode: 429,
        ),
      );
      final container = _container(pairing: pairing);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();
      notifier.pasteTotp('123456');

      await notifier.startHandshake();
      await Future.microtask(() {});

      final s = _state(container);
      expect(s.failureCode, PairingErrorCode.blocked);
      expect(s.blockedMinutes, isNotNull);
    });

    test('network error routes to failure step with unknown code', () async {
      final pairing = _FakePairingService(
        helloResponse: _helloResponse(),
        completeError: null,
      );
      final container = _container(pairing: pairing);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();
      notifier.pasteTotp('123456');

      // Override completePairing to throw a non-PairingException.
      pairing.completeError = null;
      // Can't easily make _FakePairingService throw a generic Exception,
      // so test unknown path via a custom service.
      final container2 = _container(pairing: _NetworkErrorPairingService(
        helloResponse: _helloResponse(),
      ));
      final notifier2 = await _read(container2);

      notifier2.setHostPort('192.168.1.10:8443');
      notifier2.setPairingId('pair-abc');
      await notifier2.proceedToHello();
      await Future.microtask(() {});
      notifier2.setFingerprintConfirm(FingerprintConfirm.match);
      notifier2.proceedToTotp();
      notifier2.pasteTotp('123456');

      await notifier2.startHandshake();
      await Future.microtask(() {});

      final s = _state(container2);
      expect(s.step, PairingStep.failure);
      expect(s.failureCode, PairingErrorCode.unknown);
    });

    test('success routes to success step with result', () async {
      final pairing = _FakePairingService(
        helloResponse: _helloResponse(),
        completeResult: PairingResult(
          deviceId: 'dev-999',
          serverCertPem: 'cert',
          serverFingerprint: 'a1b2c3d4e5f6a7b8',
        ),
      );
      final container = _container(pairing: pairing);
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();
      notifier.pasteTotp('123456');

      await notifier.startHandshake();
      await Future.microtask(() {});

      final s = _state(container);
      expect(s.step, PairingStep.success);
      expect(s.result?.deviceId, 'dev-999');
      expect(s.isHandshaking, isFalse);
    });
  });

  group('PairingGuideNotifier (failure recovery)', () {
    test('retryFromTotp returns to TOTP step and clears failure', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
        completeError: PairingException(
          PairingErrorCode.spake2Fail,
          'fail',
        ),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();
      notifier.pasteTotp('123456');
      await notifier.startHandshake();
      await Future.microtask(() {});

      expect(_state(container).step, PairingStep.failure);

      notifier.retryFromTotp();
      final s = _state(container);
      expect(s.step, PairingStep.totp);
      expect(s.failureCode, isNull);
      expect(s.totp, isEmpty);
    });

    test('retryFromDiscovery returns to discovery step', () async {
      final container = _container(pairing: _FakePairingService(
        helloResponse: _helloResponse(),
        completeError: PairingException(
          PairingErrorCode.used,
          'used',
        ),
      ));
      final notifier = await _read(container);

      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingId('pair-abc');
      await notifier.proceedToHello();
      await Future.microtask(() {});
      notifier.setFingerprintConfirm(FingerprintConfirm.match);
      notifier.proceedToTotp();
      notifier.pasteTotp('123456');
      await notifier.startHandshake();
      await Future.microtask(() {});

      expect(_state(container).step, PairingStep.failure);

      notifier.retryFromDiscovery();
      await Future.microtask(() {});
      await notifier.startDiscovery();
      await Future.microtask(() {});

      expect(_state(container).step, PairingStep.discovery);
      expect(_state(container).failureCode, isNull);
    });
  });

  group('PairingGuideState (pure data)', () {
    test('canProceedFromHostInput requires both fields', () {
      const s1 = PairingGuideState(hostPort: '', pairingId: '');
      expect(s1.canProceedFromHostInput, isFalse);

      const s2 = PairingGuideState(hostPort: '192.168.1.10:8443', pairingId: '');
      expect(s2.canProceedFromHostInput, isFalse);

      const s3 = PairingGuideState(
          hostPort: '192.168.1.10:8443', pairingId: 'pair-abc');
      expect(s3.canProceedFromHostInput, isTrue);
    });

    test('fingerprintDisplay returns null when no hello response', () {
      const s = PairingGuideState();
      expect(s.fingerprintDisplay, isNull);
    });
  });
}

/// Custom fake that throws a non-PairingException from completePairing.
class _NetworkErrorPairingService extends PairingService {
  _NetworkErrorPairingService({required this.helloResponse})
      : super(
          transport: _NoopTransport(),
          spake2: _NoopSpake2(),
          keystore: _NoopKeystore(),
          fingerprintStore: _NoopFingerprintStore(),
          random: Random(0),
        );

  final PairingHelloResponse helloResponse;

  @override
  Future<PairingHelloResponse> fetchHello(String pairingId) async =>
      helloResponse;

  @override
  Future<PairingResult> completePairing({
    required String pairingId,
    required String totpPassword,
    required PairingHelloResponse hello,
    required String deviceName,
    required String platform,
  }) async {
    throw Exception('SocketException: connection timeout');
  }
}
