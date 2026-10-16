// T-32: the trust-store records pairing writes and the startup gate that
// reads them (AC-T32-6/7: keystore key + fingerprint + device_id).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart' show DeviceIdStore;
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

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

    test('clearTrust removes both records (revoked → re-pair path)', () async {
      final backend = _InMemoryBackend();
      final store = SecureTrustStore(backend: backend);
      await store.fingerprintStore.setFingerprint('a1b2c3d4e5f6a7b8');
      await store.deviceIdStore.write('dev-9');

      await store.clearTrust();

      expect(await store.fingerprintStore.getFingerprint(), isNull);
      expect(await store.deviceIdStore.read(), isNull);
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
