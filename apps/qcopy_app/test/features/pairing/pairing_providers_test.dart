// T-32: unit tests for the pairing presentation providers — camera
// permission routing (PM decision 3), the manual-form 30s TOTP countdown
// (fake_async, AC-T32-4) and the rewired needsPairing startup gate
// (AC-T32-6/7: keystore key + fingerprint + device_id).
library;

import 'dart:async';
import 'dart:math' show Random;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/features/pairing/pairing_providers.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class _FakeScanner implements QrScannerController {
  _FakeScanner({this.grantAccess = true});

  final bool grantAccess;
  final StreamController<String> _detections = StreamController.broadcast();

  void emit(String code) => _detections.add(code);

  @override
  Stream<String> get detections => _detections.stream;

  @override
  Future<bool> requestCameraAccess() async => grantAccess;

  @override
  void toggleTorch(bool on) {}
}

class _FakeKeystore implements KeyStoreInterface {
  String? publicKey;

  @override
  Future<String> generateKeyPair() async {
    publicKey = 'pub';
    return publicKey!;
  }

  @override
  Future<String> sign(List<int> challenge) async => 'sig';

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

class _InMemoryBackend implements SecureStorageBackend {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

/// A transport that always fails complete (hello ok) — good enough to drive
/// the notifier submit path into the fingerprint step.
class _HelloOnlyTransport implements PairingTransport {
  @override
  void setEndpoint(String host, int port) {}
  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) async =>
      const PairingHelloResponse(
        serverId: 'srv',
        serverFingerprint: 'a1b2c3d4e5f6a7b8',
        protoVersion: 'v1',
        serverPubkeySpake2Base64: 'AAAA',
      );

  @override
  Future<PairingCompleteResponse> complete(
          PairingCompleteRequest request) async =>
      throw const PairingHttpException(
          statusCode: 500, code: null, reason: 'unreachable');
}

class _StaticSpake2 implements Spake2Client {
  @override
  Spake2Session start({required String password, required String pairingId}) =>
      _StaticSession();
}

class _StaticSession implements Spake2Session {
  @override
  List<int> publicKey() => List<int>.filled(32, 1);

  @override
  List<int> finish(List<int> peerPublicKey) => List<int>.filled(32, 2);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SecureTrustStore (fingerprint + device_id persistence)', () {
    test('round-trips the fingerprint and device id through the backend',
        () async {
      final backend = _InMemoryBackend();
      final store = SecureTrustStore(backend: backend);

      expect(await store.fingerprintStore.getFingerprint(), isNull);
      expect(await store.deviceIdStore.read(), isNull);

      await store.fingerprintStore.setFingerprint('a1b2c3d4e5f6a7b8');
      await store.deviceIdStore.write('dev-9');

      expect(await store.fingerprintStore.getFingerprint(), 'a1b2c3d4e5f6a7b8');
      expect(await store.deviceIdStore.read(), 'dev-9');
    });

    test('clearTrust removes both records (revoked → re-pair path)',
        () async {
      final backend = _InMemoryBackend();
      final store = SecureTrustStore(backend: backend);
      await store.fingerprintStore.setFingerprint('a1b2c3d4e5f6a7b8');
      await store.deviceIdStore.write('dev-9');

      await store.clearTrust();

      expect(await store.fingerprintStore.getFingerprint(), isNull);
      expect(await store.deviceIdStore.read(), isNull);
    });
  });

  group('PairingScanNotifier camera access (PM decision 3)', () {
    test('granted access lands in the granted state', () async {
      final container = ProviderContainer(overrides: [
        qrScannerProvider.overrideWithValue(_FakeScanner(grantAccess: true)),
      ]);
      addTearDown(container.dispose);

      await container.read(pairingScanProvider.notifier).start();

      expect(container.read(pairingScanProvider), CameraAccessStatus.granted);
    });

    test('denied access lands in the denied state (manual fallback guide)',
        () async {
      final container = ProviderContainer(overrides: [
        qrScannerProvider.overrideWithValue(_FakeScanner(grantAccess: false)),
      ]);
      addTearDown(container.dispose);

      await container.read(pairingScanProvider.notifier).start();

      expect(container.read(pairingScanProvider), CameraAccessStatus.denied);
    });
  });

  group('ManualPairingNotifier (AC-T32-4 countdown)', () {
    // NOTE: the fakeAsync body must stay synchronous — an async closure's
    // completion microtask would queue inside the fake zone after the last
    // elapse() with nothing left to pump it, and the test would hang until
    // the 30s wall-clock timeout.
    test('the 30s window counts down and clears the digits on rollover', () {
      fakeAsync<void>((async) {
        final clock = _FixedClock(DateTime.fromMillisecondsSinceEpoch(
            47_000, isUtc: true)); // 13s into the next boundary
        final container = ProviderContainer(overrides: [
          pairingClockProvider.overrideWithValue(clock.now),
        ]);
        addTearDown(container.dispose);

        final notifier = container.read(manualPairingProvider.notifier);
        notifier.startCountdown();

        notifier.pasteTotp('123456');
        expect(container.read(manualPairingProvider).remainingSeconds, 13);

        async.elapse(const Duration(seconds: 12));
        expect(container.read(manualPairingProvider).remainingSeconds, 1);
        expect(container.read(manualPairingProvider).totp, '123456');

        async.elapse(const Duration(seconds: 1));
        final s = container.read(manualPairingProvider);
        expect(s.justExpired, isTrue);
        expect(s.totp, '');
        expect(s.isTotpComplete, isFalse);
        // Fresh window recomputed from the (still fixed) clock.
        expect(s.remainingSeconds, 13);
      });
    });

    test('submit drives the shared flow out of the scanning step', () async {
      final keystore = _FakeKeystore();
      final fpStore = _FakeFingerprintStore();
      final container = ProviderContainer(overrides: [
        keystoreProvider.overrideWithValue(keystore),
        fingerprintStoreProvider.overrideWithValue(fpStore),
        deviceIdStoreProvider.overrideWithValue(_FakeDeviceIdStore()),
        pairingServiceProvider.overrideWithValue(PairingService(
          transport: _HelloOnlyTransport(),
          spake2: _StaticSpake2(),
          keystore: keystore,
          fingerprintStore: fpStore,
          random: _ZeroRandom(),
        )),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(manualPairingProvider.notifier);
      notifier.setHostPort('192.168.1.10:8443');
      notifier.setPairingCode('ABCD2345');
      notifier.pasteTotp('123456');
      await notifier.submit();

      final flow = container.read(mobilePairingFlowProvider);
      expect(flow.currentState.step, PairingMobileStep.confirmFingerprint);
      expect(flow.currentState.manualHostPort, '192.168.1.10:8443');
    });

    test('host:port validation sentinel toggles with the input', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(manualPairingProvider.notifier);
      notifier.setHostPort('bad host:8443');
      notifier.validateHostPort();
      expect(container.read(manualPairingProvider).hostPortError, isTrue);

      notifier.setHostPort('[::1]:8443');
      notifier.validateHostPort();
      expect(container.read(manualPairingProvider).hostPortError, isFalse);
    });
  });

  group('needsPairing gate rewire (AC-T32-6/7)', () {
    test('first run: no key, no fingerprint, no device id → gate opens',
        () async {
      final container = ProviderContainer(overrides: [
        keystoreProvider.overrideWithValue(_FakeKeystore()),
        fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
        deviceIdStoreProvider.overrideWithValue(_FakeDeviceIdStore()),
      ]);
      addTearDown(container.dispose);

      expect(await container.read(needsPairingProvider.future), isTrue);
    });

    test('after a successful pairing the gate stays closed on relaunch',
        () async {
      final keystore = _FakeKeystore()..publicKey = 'pub';
      final fpStore = _FakeFingerprintStore()..value = 'a1b2c3d4e5f6a7b8';
      final deviceIds = _FakeDeviceIdStore()..value = 'dev-1';
      final container = ProviderContainer(overrides: [
        keystoreProvider.overrideWithValue(keystore),
        fingerprintStoreProvider.overrideWithValue(fpStore),
        deviceIdStoreProvider.overrideWithValue(deviceIds),
      ]);
      addTearDown(container.dispose);

      expect(await container.read(needsPairingProvider.future), isFalse);
    });

    test('a key without a device id (interrupted pairing) still gates open',
        () async {
      final keystore = _FakeKeystore()..publicKey = 'pub';
      final container = ProviderContainer(overrides: [
        keystoreProvider.overrideWithValue(keystore),
        fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
        deviceIdStoreProvider.overrideWithValue(_FakeDeviceIdStore()),
      ]);
      addTearDown(container.dispose);

      expect(await container.read(needsPairingProvider.future), isTrue);
    });
  });
}

class _FixedClock {
  _FixedClock(this.value);
  final DateTime value;
  DateTime now() => value;
}

class _ZeroRandom implements Random {
  @override
  int nextInt(int max) => 0;

  @override
  double nextDouble() => 0;

  @override
  bool nextBool() => false;
}
