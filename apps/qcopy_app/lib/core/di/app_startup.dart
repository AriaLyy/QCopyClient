/// T-37 / AC-T37-W: app-startup wiring — the composition root that binds the
/// persisted pairing material to the resident service chain.
///
/// Pieces:
///   * [appStartupCoordinatorProvider] — the [AppStartupCoordinator] over the
///     secure trust store (device id + hub address, written by pairing) and
///     the [localStoreOpenerProvider].
///   * [localStoreOpenerProvider] — production opens the kernel
///     [SqfliteLocalStore] under the app documents directory (Android
///     platform factory from the sqflite plugin); tests override.
///   * [StartupApplier] — applies one bootstrap result: feeds the
///     session-config / local-store slots (sync_providers.dart), starts the
///     session connect loop and mounts the resident services (broadcast
///     receive pipeline, instant-read lifecycle observer, share entry incl.
///     the cold-start drain).
///
/// Progressive degradation is the contract: an unpaired result populates
/// nothing and starts nothing — pages render and navigate exactly as they
/// did under the pre-wiring placeholders; every activation stage is
/// individually fault-isolated so a broken service never blocks the rest.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qcopy_app/platform/mobile/pinned_transport_factory.dart';
import 'package:qcopy_app/core/di/desktop_outbound.dart';
import 'package:qcopy_app/core/di/instant_read_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/services/app_startup.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:qcopy_app/core/di/debug_log.dart';

// ---------------------------------------------------------------------------
// Coordinator composition
// ---------------------------------------------------------------------------

/// Production local-store opener (T-37).
///
/// Opens the kernel [SqfliteLocalStore] at `<documents>/qcopy_sync.db`
/// through the sqflite plugin's Android platform factory. The FFI factory
/// the kernel defaults to bundles its own native SQLite for desktop; Android
/// uses the platform channel — no extra native dependency.
final localStoreOpenerProvider =
    Provider<Future<LocalStore> Function()>((ref) {
  return () async {
    final dir = await getApplicationDocumentsDirectory();
    return SqfliteLocalStore.open(
      dbPath: '${dir.path}/qcopy_sync.db',
      factory: sqflite.databaseFactory,
    );
  };
});

/// The startup coordinator over the persisted trust material.
final appStartupCoordinatorProvider = Provider<AppStartupCoordinator>((ref) {
  return AppStartupCoordinator(
    readDeviceId: () => ref.watch(deviceIdStoreProvider).read(),
    readHubAddress: () => ref.watch(secureTrustStoreProvider).hubAddressStore
        .read(),
    openLocalStore: ref.watch(localStoreOpenerProvider),
  );
});

/// Whether the startup wiring already ran (idempotence guard for the applier;
/// hot restarts / double frame callbacks must never re-drain the cold-start
/// share).
final startupAppliedProvider = StateProvider<bool>((ref) => false);

/// One-shot startup bootstrap (T-37): reads the persisted trust material
/// (device id + hub address) and opens the local store. Any failure degrades
/// to [AppStartupResult.unpaired] — the gate then routes by the pairing
/// decision and the resident chain stays silent.
final startupBootstrapProvider = FutureProvider<AppStartupResult>((ref) {
  return ref.watch(appStartupCoordinatorProvider).bootstrap();
});

/// The applier the startup gate uses (reads through the root container).
final startupApplierProvider = Provider<StartupApplier>((ref) {
  return StartupApplier(read: ref.read);
});

/// Keeps the opened local store alive for the container lifetime and closes
/// it on teardown. Read once by [StartupApplier]; watching the slot means a
/// later (currently impossible) store swap would close the old handle.
final _localStoreDisposerProvider = Provider<void>((ref) {
  final store = ref.watch(loadedLocalStoreProvider);
  if (store != null) {
    ref.onDispose(() => unawaited(store.close()));
  }
});

// ---------------------------------------------------------------------------
// StartupApplier
// ---------------------------------------------------------------------------

/// Provider read seam — satisfied by `ProviderContainer.read` in tests and
/// `WidgetRef.read` in the widget tree.
typedef ProviderReader = T Function<T>(ProviderListenable<T> p);

/// Applies one bootstrap result to the DI graph and activates the resident
/// services (T-37). Construct once per app run; [apply] is idempotent.
class StartupApplier {
  /// Creates the applier over a provider-read seam.
  StartupApplier({required ProviderReader read}) : _read = read;

  final ProviderReader _read;

  /// Applies [result]: paired → slots + resident chain; unpaired → nothing.
  ///
  /// Never throws: each activation stage is fault-isolated (a broken service
  /// must not block the rest), and the guard flag is set before any work so
  /// concurrent invocations collapse to one run.
  Future<void> apply(AppStartupResult result) async {
    if (_read(startupAppliedProvider)) return;
    _read(startupAppliedProvider.notifier).state = true;

    final credentials = result.credentials;
    if (credentials == null) return; // unpaired: everything stays silent.

    // 1. Persistence slots FIRST — session construction reads both.
    _read(loadedLocalStoreProvider.notifier).state = result.localStore;
    _read(loadedSessionConfigProvider.notifier).state = SyncSessionConfig(
      deviceId: credentials.deviceId,
      host: credentials.host,
      port: credentials.port,
    );
    _read(_localStoreDisposerProvider);

    // 1b. TLS pinning (W7): load the paired hub certificate into the
    //     SecurityContext slot BEFORE the session constructs its transport —
    //     without it every WS/REST connection rides the Android default
    //     chain, which rejects the self-signed hub. A missing or corrupt
    //     record degrades to no pinning (the transport keeps the default
    //     factory), never blocks startup.
    try {
      final pem =
          await _read(secureTrustStoreProvider).serverCertStore.read();
      _read(loadedTlsPinningProvider.notifier).state = buildTlsPinning(pem);
    } on Object {
      // Secure-storage read failure: degrade to the default trust chain.
    }

    // 2. Session connect loop (AUTH + reconnect + queue drain).
    try {
      await _read(syncSessionProvider).start();
    } on Object {
      // Transport failures are the session's own reconnect business; a
      // construction failure degrades to the offline placeholder status.
    }

    // 3. Resident receive pipeline (clipboard writes + notifications).
    try {
      _read(mobileBroadcastServiceProvider);
    } on Object {
      // Degraded pipeline: banners/toasts stay silent, pages keep working.
    }

    // 3b. Desktop outbound: clipboard watcher pushes local copies (T-107).
    //     Mobile keeps its share-entry/instant-read flows instead.
    if (Platform.isWindows || Platform.isMacOS) {
      try {
        _read(desktopClipboardWatcherProvider).start();
      } on Object catch (e) {
        logPipelineError('startup.outbound', e);
        // Degraded outbound: manual send surfaces keep working.
      }
    }

    // 4. Foreground instant-read lifecycle observer (US-T04).
    try {
      _read(appLifecycleObserverProvider);
    } on Object {
      // Degraded observer: resumed-triggered reads stay silent.
    }

    // 5. Share entry: foreground stream + the one-shot cold-start drain
    //    (a share that launched the app; offline sends park in the queue).
    try {
      final shareEntry = _read(shareEntryServiceProvider);
      shareEntry.start();
      await shareEntry.handleColdStart();
    } on Object {
      // Best-effort (feedback isolation contract, T-29).
    }
  }
}
