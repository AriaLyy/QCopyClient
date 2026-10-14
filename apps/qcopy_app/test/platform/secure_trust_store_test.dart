// T-37 (AC-T37-W6): hub-address persistence in the pairing trust store.
//
// The session config (host:port) is the heart of the live device link. Pairing
// persists the device_id; the hub address must land in the same secure store
// so a restart reconnects without re-pairing. Verified through the public
// SecureTrustStore surface (read / write / clearTrust semantics).

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';

class _MapBackend implements SecureStorageBackend {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

void main() {
  late _MapBackend backend;
  late SecureTrustStore store;

  setUp(() {
    backend = _MapBackend();
    store = SecureTrustStore(backend: backend);
  });

  group('AC-T37-W6 SecureTrustStore hub-address record', () {
    test('round-trips the hub address through secure storage', () async {
      await store.hubAddressStore.write('192.168.1.10:8443');
      expect(await store.hubAddressStore.read(), '192.168.1.10:8443');
    });

    test('reads null before the first pairing wrote an address', () async {
      expect(await store.hubAddressStore.read(), isNull);
    });

    test('overwrites a previous hub address on re-pairing', () async {
      await store.hubAddressStore.write('192.168.1.10:8443');
      await store.hubAddressStore.write('10.0.0.5:8443');
      expect(await store.hubAddressStore.read(), '10.0.0.5:8443');
    });

    test('clearTrust wipes the hub address together with the trust records',
        () async {
      await store.fingerprintStore.setFingerprint('fp');
      await store.deviceIdStore.write('device-1');
      await store.hubAddressStore.write('192.168.1.10:8443');

      await store.clearTrust();

      expect(await store.hubAddressStore.read(), isNull);
      expect(await store.deviceIdStore.read(), isNull);
      expect(await store.fingerprintStore.getFingerprint(), isNull);
    });
  });

  group('REST address record (contract v1.2.1 §6 api_port)', () {
    test('is a separate record from the gateway address', () async {
      // Pairing produces two endpoints: the session dials the gateway while
      // file transfer uses REST. Same host, different port — neither write
      // may clobber the other.
      await store.hubAddressStore.write('192.168.1.10:9443');
      await store.restAddressStore.write('192.168.1.10:8443');

      expect(await store.hubAddressStore.read(), '192.168.1.10:9443');
      expect(await store.restAddressStore.read(), '192.168.1.10:8443');
    });

    test('reads null before pairing stored one', () async {
      expect(await store.restAddressStore.read(), isNull);
    });

    test('clearTrust wipes it alongside the gateway address', () async {
      await store.hubAddressStore.write('192.168.1.10:9443');
      await store.restAddressStore.write('192.168.1.10:8443');

      await store.clearTrust();

      expect(await store.restAddressStore.read(), isNull);
      expect(await store.hubAddressStore.read(), isNull);
    });
  });

  group('AC-T37-W7 server-certificate record (TLS pinning source)', () {
    test('round-trips the paired server certificate PEM', () async {
      await store.serverCertStore.write('-----BEGIN CERTIFICATE-----');
      expect(
        await store.serverCertStore.read(),
        '-----BEGIN CERTIFICATE-----',
      );
    });

    test('reads null before the first pairing stored a certificate', () async {
      expect(await store.serverCertStore.read(), isNull);
    });

    test('clearTrust wipes the certificate with the other trust records',
        () async {
      await store.serverCertStore.write('pem-bytes');

      await store.clearTrust();

      expect(await store.serverCertStore.read(), isNull);
    });
  });
}
