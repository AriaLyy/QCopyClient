// T-28 / M3: DI seams for the sync session (tech spec §4 / §5.1 decision 1).
//
// The kernel exposes `connectionStatusStreamProvider` as a placeholder (a
// single offline snapshot) that app-level orchestrators are expected to
// override. This file:
//   * provides the sub-seams a MobileSyncSession composes from (transport
//     factory, fingerprint store, local store, connection config),
//   * exposes [syncSessionProvider] + [sessionEventsProvider],
//   * ships [connectionStatusOverrides], the override list that replaces the
//     kernel placeholder with the live session status stream.
//
// App-startup wiring (constructing the real Android persistence stores and
// feeding device id + host:port from pairing/settings) belongs to the later
// integration tasks; until then the config/persistence providers throw
// explicit UnimplementedError placeholders, mirroring the T-25/T-27 pattern
// in platform_providers.dart. Tests override every seam with fakes.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/data/platform/pinned_transport_factory.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Static connection parameters the session needs beyond the kernel seams.
class SyncSessionConfig {
  const SyncSessionConfig({
    required this.deviceId,
    required this.host,
    required this.port,
  });

  /// Device id issued by the hub during pairing (persisted then).
  final String deviceId;

  /// Hub host (IP or hostname).
  final String host;

  /// Hub port (contract default 8443).
  final int port;
}

/// Connection parameters for [syncSessionProvider].
///
/// T-37 wiring: the startup bootstrap ([StartupApplier] in
/// `di/app_startup.dart`) loads the persisted pairing material (device id +
/// hub address) and populates [loadedSessionConfigProvider]; until then —
/// unpaired, or before the bootstrap settles — this provider degrades with a
/// [StateError] exactly like the pre-wiring placeholder did, so every derived
/// consumer keeps its AsyncError-degradation behaviour (progressive
/// degradation: unpaired devices render and navigate normally).
final syncSessionConfigProvider = Provider<SyncSessionConfig>((ref) {
  final config = ref.watch(loadedSessionConfigProvider);
  if (config == null) {
    throw StateError(
      'QCopy: device not paired — session config not loaded (T-37 bootstrap)',
    );
  }
  return config;
});

/// Session-config slot populated once by the startup bootstrap (T-37).
///
/// `null` = not paired / not yet loaded. Kept next to the config type it
/// feeds (the applier in `di/app_startup.dart` is the only writer).
final loadedSessionConfigProvider =
    StateProvider<SyncSessionConfig?>((ref) => null);

/// Produces one fresh kernel [WebSocketTransport] per connection attempt.
///
/// Transports are one-shot, so this factory — never a cached instance — is
/// what the session's reconnect loop calls.
///
/// T-37 W7: when the startup bootstrap loaded TLS pinning
/// ([loadedTlsPinningProvider]) the transport dials through the pinned
/// channel factory (SecurityContext holding the paired hub certificate);
/// with no pinning (unpaired / corrupt record) the kernel's default
/// `WebSocket.connect` chain applies — the kernel package is untouched.
final syncTransportFactoryProvider = Provider<TransportFactory>((ref) {
  final pinning = ref.watch(loadedTlsPinningProvider);
  return () => WebSocketTransport(
    codec: const JsonMessageCodec(),
    channelFactory: pinning?.wsChannelFactory,
  );
});

/// Mobile [FingerprintStore] (server-fingerprint trust anchor, contract A8)
/// is provided by [fingerprintStoreProvider] in `platform_providers.dart`
/// since T-32 (SecureTrustStore over the secure-storage sub-seam); the
/// sync session composes it from there.

/// Mobile [LocalStore] (sync cursor + recent items, non-secret state).
///
/// T-37 wiring: the startup bootstrap opens the kernel [SqfliteLocalStore]
/// in the app documents directory (see `localStoreOpenerProvider` in
/// `di/app_startup.dart`) and populates [loadedLocalStoreProvider]; until
/// then this provider degrades with a [StateError] like the placeholder did.
final syncLocalStoreProvider = Provider<LocalStore>((ref) {
  final store = ref.watch(loadedLocalStoreProvider);
  if (store == null) {
    throw StateError(
      'QCopy: local store not loaded yet (T-37 bootstrap)',
    );
  }
  return store;
});

/// LocalStore slot populated once by the startup bootstrap (T-37).
///
/// `null` = not loaded. The applier in `di/app_startup.dart` is the only
/// writer; the disposer there closes the store with the container.
final loadedLocalStoreProvider = StateProvider<LocalStore?>((ref) => null);

/// TLS-pinning slot populated once by the startup bootstrap (T-37 W7).
///
/// Carries the SecurityContext derived from the paired `server_cert_pem`;
/// `null` = unpaired or corrupt record → both the WS channel factory and
/// the REST HttpClient keep the default trust chain (progressive
/// degradation). The applier in `di/app_startup.dart` is the only writer.
final loadedTlsPinningProvider = StateProvider<TlsPinning?>((ref) => null);

/// Shared local 10s anti-loop guard (BR-T02 / T-34).
///
/// ONE instance serves both directions of the loop breaker: the session's
/// push path marks locally-pushed content hashes seen (PushClipUseCase),
/// and the receive pipeline (MobileBroadcastService, via
/// di/broadcast_providers.dart) suppresses inbound broadcasts of those same
/// hashes. Two instances would re-open the push→broadcast→push loop.
final dedupGuardProvider = Provider<DedupGuard>((ref) => DedupGuard());

/// The M3 session orchestrator, composed purely from kernel parts and the
/// seams above (DIP: no concrete transport or platform class in between).
final syncSessionProvider = Provider<MobileSyncSession>((ref) {
  final config = ref.watch(syncSessionConfigProvider);
  return MobileSyncSession(
    transportFactory: ref.watch(syncTransportFactoryProvider),
    keystore: ref.watch(keystoreProvider),
    fingerprintStore: ref.watch(fingerprintStoreProvider),
    localStore: ref.watch(syncLocalStoreProvider),
    dedupGuard: ref.watch(dedupGuardProvider),
    deviceId: config.deviceId,
    host: config.host,
    port: config.port,
  );
});

/// UI-facing stream of session events (revoked → /revoked navigation,
/// fingerprint mismatch → re-pair prompt). T-32/T-30 consume this.
final sessionEventsProvider = StreamProvider<SessionEvent>(
  (ref) => ref.watch(syncSessionProvider).events,
);

/// Overrides replacing the kernel's placeholder
/// [connectionStatusStreamProvider] with the live session status stream
/// (tech spec §5.1 decision 1 — the kernel is not modified).
///
/// Usage at app startup:
/// ```dart
/// ProviderScope(overrides: connectionStatusOverrides())
/// ```
List<Override> connectionStatusOverrides() {
  return [
    connectionStatusStreamProvider.overrideWith(
      (ref) => ref.watch(syncSessionProvider).status,
    ),
  ];
}
