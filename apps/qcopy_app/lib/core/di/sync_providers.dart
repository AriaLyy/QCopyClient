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

import 'dart:async' show StreamController;
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/domain/seams/file_opener.dart';
import 'package:qcopy_app/domain/usecases/open_clip.dart';
import 'package:qcopy_app/platform/desktop/windows_shell_opener.dart';
import 'package:qcopy_app/platform/mobile/pinned_transport_factory.dart';
import 'package:qcopy_app/platform/shared/open_filex_opener.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/services/app_startup.dart' show restEndpointFor;
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/domain/usecases/toggle_favorite.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart' show removeItemProvider;
import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_app/services/outbox_sync.dart';
import 'package:qcopy_app/services/remote_change_handler.dart';
import 'package:qcopy_app/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Static connection parameters the session needs beyond the kernel seams.
class SyncSessionConfig {
  const SyncSessionConfig({
    required this.deviceId,
    required this.host,
    required this.port,
    this.restHost,
    this.restPort,
    this.restScheme,
  });

  /// Device id issued by the hub during pairing (persisted then).
  final String deviceId;

  /// Hub host (IP or hostname).
  final String host;

  /// Hub LAN-gateway port (mDNS TXT `port`; default 9443 — NOT the REST
  /// `api_port`, which pairing and file upload/download use).
  final int port;

  /// REST endpoint persisted at pairing, when available. Pairing runs
  /// `hello`/`complete` and all file upload/download there; it is a different
  /// port from the gateway (contract v1.2.1 §6/§7).
  final String? restHost;
  final int? restPort;

  /// REST URL scheme from the pairing record; null falls back to HTTPS.
  final String? restScheme;

  /// The REST endpoint file transfer uses, falling back to the gateway host
  /// with the contract default REST port/scheme when pairing stored no REST
  /// record.
  ({String scheme, String host, int port}) get restEndpoint =>
      restEndpointFor(
        host: host,
        restHost: restHost,
        restPort: restPort,
        restScheme: restScheme,
      );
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

/// Produces one fresh kernel transport per connection attempt.
///
/// Transports are one-shot, so this factory — never a cached instance — is
/// what the session's reconnect loop calls.
///
/// The hub has no `/ws`: sync runs on the LAN gateway (TCP 9443, contract
/// v1.2.1 §6). [LanGatewayTransport] performs the AUTH + XChaCha20 session
/// sealing inside `connect()`, so the session's own handshake step is skipped
/// for it. TLS pinning is carried by the transport's fingerprint pin (TOFU on
/// first session after pairing) rather than a SecurityContext — the pinned
/// cert no longer feeds a WS channel factory.
final syncTransportFactoryProvider = Provider<TransportFactory>((ref) {
  // keystore / fingerprint are process-singletons over the platform secret
  // store: resolve them at BUILD time. Watching them inside the closure —
  // which the connect loop calls on every dial, i.e. outside any build
  // phase — attaches dependencies dynamically and stales this provider
  // (and with it syncSessionProvider) mid-run. That was the 2026-12-12
  // orphan-session trigger: the original session kept its socket alive
  // (heartbeats, drains) while a never-started replacement owned the push
  // path and the status stream — the UI showed offline forever.
  final keystore = ref.watch(keystoreProvider);
  final fingerprintStore = ref.watch(fingerprintStoreProvider);
  // The config is read at CALL time, not resolve time: the factory must stay
  // constructible before the bootstrap loads it (progressive degradation).
  return () {
    final config = ref.read(syncSessionConfigProvider);
    return LanGatewayTransport(
      deviceId: config.deviceId,
      keystore: keystore,
      fingerprintStore: fingerprintStore,
      onLog: (message) => logPipeline('session.lan', message),
    );
  };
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

/// The local-store slot cannot serve a read: the startup applied an unpaired
/// graph (desktop treats this as a SUPPORTED state — surfaces degrade to
/// their unpaired placeholder) or the db genuinely failed to open.
///
/// Extends [StateError] so existing not-loaded handling and tests keep
/// matching while UI branches on [unpaired].
class StoreUnavailableError extends StateError {
  /// Creates the error. [message] carries the seam's diagnosis for the log;
  /// [unpaired] = the graph applied without a store (today both unpaired and
  /// opener-failure reach the applier as an unpaired result, so the flag is
  /// always true — kept explicit so a future paired-open-failure path can
  /// say so honestly).
  StoreUnavailableError(super.message, {required this.unpaired});

  /// Whether the cause is the unpaired graph (recoverable by pairing) as
  /// opposed to a broken database.
  final bool unpaired;
}

/// Persistent preview bytes for image bubbles (chat list), keyed by dedup
/// hash; files live under the platform support directory.
final imagePreviewStoreProvider = Provider<ImagePreviewStore>((ref) {
  return ImagePreviewStore(resolveBaseDir: getApplicationSupportDirectory);
});

/// System "open with the default application" seam.
///
/// Windows goes straight through `ShellExecuteW` — `open_filex` implements
/// Windows by spawning `cmd /c start`, which mis-handles the spaced /
/// non-ASCII filenames a clipboard app actually produces. Every other arm
/// (Android FileProvider intent, macOS `open`, Linux) keeps the plugin.
final fileOpenerProvider = Provider<FileOpener>((ref) {
  return Platform.isWindows
      ? const WindowsShellOpener()
      : const OpenFilexOpener();
});

/// Chat file / image bubble tap: materialise under the original filename
/// (the OS resolves the viewer by extension) and hand it to the system.
final openClipProvider = Provider<OpenClip>((ref) {
  return OpenClip(
    opener: ref.watch(fileOpenerProvider),
    resolveBaseDir: getApplicationSupportDirectory,
    onLog: (message) => logPipeline('clip.open', message),
  );
});

/// Live ledger of clips that landed on this device (own watcher sends,
/// received broadcasts): cache write + in-place update for open surfaces.
/// Pre-bootstrap it degrades to feed-only (no cache yet) instead of throwing.
final clipLedgerProvider = Provider<ClipLedger>((ref) {
  final ledger = ClipLedger(
    store: ref.watch(loadedLocalStoreProvider),
    previews: ref.watch(imagePreviewStoreProvider),
  );
  ref.onDispose(ledger.dispose);
  return ledger;
});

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

/// ONE offline backlog for the whole app: the session parks OFFLINE /
/// STREAM_CLOSED sends here and drains it on reconnect; the desktop watcher
/// parks captures while offline OR UNPAIRED (桌面端允许未配对) and the
/// pairing-done session restores + drains the same backlog.
///
/// The store dependency is probed LAZILY per snapshot call (not watched) on
/// purpose: the provider must never re-evaluate — a slot-fill rebuild would
/// swap the queue instance mid-run and split the backlog the session drains
/// from the one the watcher parks into. Persistence rides the store's
/// snapshot capability (T-F09); stores without it keep the queue memory-only.
final offlineQueueProvider = Provider<OfflineQueue>((ref) {
  LocalStore? probedStore;
  bool? snapshotCapable;

  QueueSnapshotStore? _capableStore() {
    final store = ref.read(loadedLocalStoreProvider);
    if (store == null) return null;
    if (!identical(probedStore, store)) {
      probedStore = store;
      snapshotCapable = store is QueueSnapshotStore;
    }
    return snapshotCapable! ? store as QueueSnapshotStore : null;
  }

  return OfflineQueue(
    loadSnapshot: () async => _capableStore()?.getQueueSnapshot(),
    saveSnapshot: (blob) async {
      await _capableStore()?.setQueueSnapshot(blob);
    },
  );
});

/// The canonical send push fn: ride the live session, or — while unpaired
/// (桌面端允许未配对) — park into the shared offline queue and surface
/// "queued, not delivered" (OFFLINE). The pairing-done session restores the
/// persisted snapshot and drains those captures.
///
/// Used by the desktop watcher AND the chat input bar / share send pipeline
/// so every send entry behaves identically before pairing exists.
final sessionPushProvider = Provider<PushFn>((ref) {
  return (payload) async {
    try {
      final session = ref.read(syncSessionProvider);
      return await session.push(payload);
    } on StateError {
      ref.read(offlineQueueProvider).enqueue(payload);
      logPipeline('send.unpaired',
          'parked (queue=${ref.read(offlineQueueProvider).length})');
      throw const PushClipException(code: 'OFFLINE');
    }
  };
});

/// Upload stub for the unpaired graph: every >512 KB route fails honestly —
/// there is no REST endpoint to upload to before pairing. Inline content
/// (text, ≤512 KB images/files) never reaches this class; oversized sends
/// surface as a failed/oversized send instead of a crash.
class UnpairedUploader implements FileUploader {
  @override
  void Function(String message)? get onLog => null;

  @override
  Future<String> upload({
    required List<int> bytes,
    String? mime,
    void Function(int sent, int total)? onProgress,
    String? bodySha256Hex,
  }) async {
    throw StateError('upload unavailable — hub not paired yet');
  }
}

/// sourceDevice marker for clips captured BEFORE pairing (桌面端允许未配对).
///
/// The hub stamps the authenticated device id on every record it persists
/// (gateway bridge.rs:372), so this value only ever lives in LOCAL rows —
/// the chat's own-side classification (`isOwnClip`) treats it as "mine",
/// and pairing-time rows written after it are hub-authoritative.
const String kLocalUnpairedDeviceId = 'local-unpaired';

/// The session instance currently owning the wire (started by the startup
/// applier). Written ONLY by `di/app_startup.dart`: set right after a
/// successful `start()`, cleared before the sanctioned re-pair rebuild
/// (`_swapLiveSession`) so its read constructs a fresh instance.
///
/// A stale `syncSessionProvider` rebuild hands THIS instance back instead of
/// constructing a never-started replacement — the 2026-12-12 orphan session:
/// the original kept its socket alive (heartbeats, drains) while the
/// replacement owned the push path and the status stream, so pushes parked
/// OFFLINE and the UI showed offline forever. `ref.read` consumers (pushes,
/// status) therefore survive any dependency invalidation.
final liveSyncSessionProvider = StateProvider<MobileSyncSession?>((ref) => null);

/// The M3 session orchestrator, composed purely from kernel parts and the
/// seams above (DIP: no concrete transport or platform class in between).
final syncSessionProvider = Provider<MobileSyncSession>((ref) {
  // A stale rebuild (any of the watched seams changed mid-run) must return
  // the LIVE session, never a fresh unstarted one — see
  // [liveSyncSessionProvider]. read, not watch: the slot must not become a
  // dependency (its writes are lifecycle events, not rebuild triggers).
  final live = ref.read(liveSyncSessionProvider);
  if (live != null) return live;
  final config = ref.watch(syncSessionConfigProvider);
  return MobileSyncSession(
    transportFactory: ref.watch(syncTransportFactoryProvider),
    keystore: ref.watch(keystoreProvider),
    fingerprintStore: ref.watch(fingerprintStoreProvider),
    localStore: ref.watch(syncLocalStoreProvider),
    dedupGuard: ref.watch(dedupGuardProvider),
    // Drained offline/cold-start pushes land in the ledger (2026-12 冷启动
    // 分享发送记录): hub never echoes own sends back (BR-M04).
    ledger: ref.watch(clipLedgerProvider),
    // The SHARED backlog (offlineQueueProvider): out-of-band senders park
    // into the same queue this session drains, and unpaired captures made
    // before the session ever existed ride the same persistence.
    offlineQueue: ref.watch(offlineQueueProvider),
    deviceId: config.deviceId,
    host: config.host,
    port: config.port,
  );
});

/// T-10: control-frame transport over the live session (PIN / DELETE /
/// FAVORITES_QUERY go out through requestControl and wait for their
/// ts-claimed reply).
class SessionControlTransport implements ControlTransport {
  /// Creates the adapter.
  SessionControlTransport(this._session);

  final MobileSyncSession _session;

  @override
  bool get isOnline => _session.isOnline;

  @override
  Future<MessageEnvelope?> request(
    MessageEnvelope envelope, {
    required Duration timeout,
  }) => _session.requestControl(envelope, timeout: timeout);
}

/// T-10: the pending deletes/favorites flusher over the app store.
final outboxSyncProvider = Provider<OutboxSync>((ref) => OutboxSync(
      localStore: ref.watch(syncLocalStoreProvider),
      ledger: ref.watch(clipLedgerProvider),
      transport: ref.watch(controlTransportProvider),
      removeItem: ref.watch(removeItemProvider),
    ));

/// T-12: real-time handling of remote favorite/delete changes.
final remoteChangeHandlerProvider = Provider<RemoteChangeHandler>((ref) {
  final handler = RemoteChangeHandler(
    incoming: ref.watch(syncSessionProvider).incoming,
    localStore: ref.watch(syncLocalStoreProvider),
    ledger: ref.watch(clipLedgerProvider),
    removeItem: ref.watch(removeItemProvider),
    deviceId: ref.watch(syncSessionConfigProvider).deviceId,
  );
  ref.onDispose(() => handler.stop());
  return handler;
});

/// T-9: local-first favorite toggling over the app store.
final toggleFavoriteProvider = Provider<ToggleFavorite>(
  (ref) => ToggleFavorite(
    localStore: ref.watch(syncLocalStoreProvider),
    ledger: ref.watch(clipLedgerProvider),
  ),
);

/// T-10: control transport seam provider.
final controlTransportProvider = Provider<ControlTransport>(
  (ref) => SessionControlTransport(ref.watch(syncSessionProvider)),
);

/// UI-facing stream of session events (revoked → /revoked navigation,
/// fingerprint mismatch → re-pair prompt). T-32/T-30 consume this.
final sessionEventsProvider = StreamProvider<SessionEvent>(
  (ref) => ref.watch(syncSessionProvider).events,
);

/// Overrides replacing the kernel's placeholder
/// [connectionStatusStreamProvider] with the live session status stream
/// (tech spec §5.1 decision 1 — the kernel is not modified).
///
/// Unpaired-tolerant (桌面端允许未配对): with no session the override hands
/// out a broadcast stream holding one offline snapshot — the tray and the
/// status strip stay alive and the window keeps hiding to a REAL tray icon.
/// Watching the config slot makes the override re-run when pairing fills
/// it, handing every consumer the live session stream.
///
/// Usage at app startup:
/// ```dart
/// ProviderScope(overrides: connectionStatusOverrides())
/// ```
List<Override> connectionStatusOverrides() {
  return [
    connectionStatusStreamProvider.overrideWith((ref) {
      // Watching (not reading) the slot: the unpaired → paired transition
      // re-runs this create so the tray/strip upgrade to the live stream.
      ref.watch(loadedSessionConfigProvider);
      try {
        return ref.watch(syncSessionProvider).status;
      } on StateError {
        final controller = StreamController<ConnectionStatus>.broadcast();
        controller.add(const ConnectionStatus.offline());
        ref.onDispose(controller.close);
        return controller.stream;
      }
    }),
  ];
}
