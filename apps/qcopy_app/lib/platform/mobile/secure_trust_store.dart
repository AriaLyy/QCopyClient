// T-32 (AC-T32-7): mobile trust-material persistence.
//
// The kernel `FingerprintStore` abstract only has a desktop sqflite
// implementation; the mobile adapter stores the server fingerprint and the
// hub-assigned device_id in Android secure storage (the same
// [SecureStorageBackend] sub-seam as the ed25519 keystore, T-26). No private
// key material lives here (BR-T05) — only the fingerprint and device_id.
library;

import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart'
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
/// Persists a hub `host:port` so the startup wiring can rebuild the session
/// config across restarts without re-pairing. The SAME class serves two
/// records, because pairing produces two endpoints (contract v1.2.1 §6/§7):
///
/// * [SecureTrustStore.hubAddressStore] — the LAN GATEWAY (`host:9443`), the
///   sync session's transport.
/// * [SecureTrustStore.restAddressStore] — the REST endpoint (`api_port`),
///   which pairing hello/complete and file upload/download run against.
///
/// They are not interchangeable: the QR's `port` and the manual input are the
/// REST port, while the session dials the gateway.
class SecureHubAddressStore implements HubAddressStore {
  SecureHubAddressStore({
    required SecureStorageBackend backend,
    String storageKey = _kHubAddressKey,
  })  : _backend = backend,
        _storageKey = storageKey;

  static const String _kHubAddressKey = 'qcopy.hub_address';

  /// Storage key of the persisted gateway address (see [SecureTrustStore]).
  static const String hubAddressKey = _kHubAddressKey;

  /// Storage key of the persisted REST address (see [SecureTrustStore]).
  static const String restAddressKey = 'qcopy.hub_rest_address';

  final SecureStorageBackend _backend;
  final String _storageKey;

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
/// + hub addresses + server certificate) behind one backend, with a
/// [clearTrust] used by the revoked page's "re-pair" action (UI design §5.8).
class SecureTrustStore {
  SecureTrustStore({required this.backend})
      : fingerprintStore = SecureFingerprintStore(backend: backend),
        deviceIdStore = SecureDeviceIdStore(backend: backend),
        hubAddressStore = SecureHubAddressStore(backend: backend),
        restAddressStore = SecureHubAddressStore(
          backend: backend,
          storageKey: SecureHubAddressStore.restAddressKey,
        ),
        serverCertStore = SecureServerCertStore(backend: backend);

  /// The injected secure-storage sub-seam (overridable in tests).
  final SecureStorageBackend backend;
  final SecureFingerprintStore fingerprintStore;
  final SecureDeviceIdStore deviceIdStore;

  /// LAN gateway address the sync session dials (contract §6 TXT `port`).
  final SecureHubAddressStore hubAddressStore;

  /// REST address pairing and file transfer run against (§6 `api_port`).
  final SecureHubAddressStore restAddressStore;
  final SecureServerCertStore serverCertStore;

  /// Removes the fingerprint, device_id, both hub addresses and the server
  /// certificate (keeps the ed25519 key pair — the kernel PairingService
  /// reuses it on the next pairing).
  Future<void> clearTrust() async {
    await backend.delete(SecureFingerprintStore._storageKey);
    await backend.delete(SecureDeviceIdStore._storageKey);
    await backend.delete(SecureHubAddressStore.hubAddressKey);
    await backend.delete(SecureHubAddressStore.restAddressKey);
    await backend.delete(SecureServerCertStore._storageKey);
  }
}
