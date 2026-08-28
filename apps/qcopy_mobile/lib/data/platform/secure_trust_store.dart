// T-32 (AC-T32-7): mobile trust-material persistence.
//
// The kernel `FingerprintStore` abstract only has a desktop sqflite
// implementation; the mobile adapter stores the server fingerprint and the
// hub-assigned device_id in Android secure storage (the same
// [SecureStorageBackend] sub-seam as the ed25519 keystore, T-26). No private
// key material lives here (BR-T05) — only the fingerprint and device_id.
library;

import 'package:qcopy_mobile/data/platform/android_keystore.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_mobile/domain/usecases/pair_via_qr.dart'
    show DeviceIdStore, HubAddressStore, ServerCertStore;

/// Secure-storage-backed [FingerprintStore] (kernel contract).
class SecureFingerprintStore implements FingerprintStore {
  SecureFingerprintStore({required SecureStorageBackend backend})
      : _backend = backend;

  static const String _storageKey = 'qcopy.server_fingerprint';

  final SecureStorageBackend _backend;

  @override
  Future<String?> getFingerprint() => _backend.read(_storageKey);

  @override
  Future<void> setFingerprint(String fingerprint) =>
      _backend.write(_storageKey, fingerprint);

  @override
  Future<void> close() async {
    // Nothing to release — the backend owns the platform channel.
  }
}

/// Secure-storage-backed [DeviceIdStore] (mobile domain seam).
class SecureDeviceIdStore implements DeviceIdStore {
  SecureDeviceIdStore({required SecureStorageBackend backend})
      : _backend = backend;

  static const String _storageKey = 'qcopy.device_id';

  final SecureStorageBackend _backend;

  @override
  Future<String?> read() => _backend.read(_storageKey);

  @override
  Future<void> write(String deviceId) => _backend.write(_storageKey, deviceId);
}

/// Secure-storage-backed [HubAddressStore] (mobile domain seam, T-37).
///
/// Persists the `host:port` the device paired with so the startup wiring can
/// rebuild the session config across restarts without re-pairing.
class SecureHubAddressStore implements HubAddressStore {
  SecureHubAddressStore({required SecureStorageBackend backend})
      : _backend = backend;

  static const String _storageKey = 'qcopy.hub_address';

  final SecureStorageBackend _backend;

  @override
  Future<String?> read() => _backend.read(_storageKey);

  @override
  Future<void> write(String hostPort) => _backend.write(_storageKey, hostPort);
}

/// Secure-storage-backed [ServerCertStore] (mobile domain seam, T-37 W7).
///
/// Persists the hub certificate PEM handed over at pairing completion so the
/// WS/REST TLS pinning (`pinned_transport_factory.dart`) can rebuild its
/// [SecurityContext] across restarts without re-pairing.
class SecureServerCertStore implements ServerCertStore {
  SecureServerCertStore({required SecureStorageBackend backend})
      : _backend = backend;

  static const String _storageKey = 'qcopy.server_cert_pem';

  final SecureStorageBackend _backend;

  @override
  Future<String?> read() => _backend.read(_storageKey);

  @override
  Future<void> write(String pem) => _backend.write(_storageKey, pem);
}

/// Bundles the trust records a paired device keeps (fingerprint + device_id
/// + hub address + server certificate) behind one backend, with a
/// [clearTrust] used by the revoked page's "re-pair" action (UI design §5.8).
class SecureTrustStore {
  SecureTrustStore({required this.backend})
      : fingerprintStore = SecureFingerprintStore(backend: backend),
        deviceIdStore = SecureDeviceIdStore(backend: backend),
        hubAddressStore = SecureHubAddressStore(backend: backend),
        serverCertStore = SecureServerCertStore(backend: backend);

  /// The injected secure-storage sub-seam (overridable in tests).
  final SecureStorageBackend backend;
  final SecureFingerprintStore fingerprintStore;
  final SecureDeviceIdStore deviceIdStore;
  final SecureHubAddressStore hubAddressStore;
  final SecureServerCertStore serverCertStore;

  /// Removes the fingerprint, device_id, hub address and server certificate
  /// (keeps the ed25519 key pair — the kernel PairingService reuses it on
  /// the next pairing).
  Future<void> clearTrust() async {
    await backend.delete(SecureFingerprintStore._storageKey);
    await backend.delete(SecureDeviceIdStore._storageKey);
    await backend.delete(SecureHubAddressStore._storageKey);
    await backend.delete(SecureServerCertStore._storageKey);
  }
}
