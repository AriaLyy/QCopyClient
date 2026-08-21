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
/// Placeholder: device id (pairing, T-32) and host:port (settings, T-36)
/// become durable once those tasks land their persistence; production reads
/// will then resolve here instead of throwing.
final syncSessionConfigProvider = Provider<SyncSessionConfig>((ref) {
  throw UnimplementedError(
    'Android: session config (device id + host:port) lands with the '
    'app-startup wiring (T-32/T-36)',
  );
});

/// Produces one fresh kernel [WebSocketTransport] per connection attempt.
///
/// Transports are one-shot, so this factory — never a cached instance — is
/// what the session's reconnect loop calls.
final syncTransportFactoryProvider = Provider<TransportFactory>((ref) {
  return () => WebSocketTransport(codec: const JsonMessageCodec());
});

/// Mobile [FingerprintStore] (server-fingerprint trust anchor, contract A8).
///
/// Placeholder: the sqflite-backed mobile store lands with app-startup
/// wiring; tests override with an in-memory fake.
final fingerprintStoreProvider = Provider<FingerprintStore>((ref) {
  throw UnimplementedError(
    'Android: mobile FingerprintStore lands with app-startup wiring',
  );
});

/// Mobile [LocalStore] (sync cursor + recent items, non-secret state).
///
/// Placeholder: same landing spot as [fingerprintStoreProvider].
final syncLocalStoreProvider = Provider<LocalStore>((ref) {
  throw UnimplementedError(
    'Android: mobile LocalStore lands with app-startup wiring',
  );
});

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
