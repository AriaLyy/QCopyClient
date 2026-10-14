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
import 'package:qcopy_app/core/di/desktop_providers.dart' as desktop_di;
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
/// Opens the kernel [SqfliteLocalStore] through the sqflite plugin's platform
/// factory. Desktop hosts run WITHOUT the App-Store sandbox (the LaunchAgent
/// auto-start writes `~/Library/LaunchAgents`), so the documents directory
/// would raise a one-time TCC prompt and drop a `.db` next to the user's own
/// files — the app-support directory is the desktop home for app-private
/// data. Mobile keeps its shipped documents path (no migration for released
/// installs).
final localStoreOpenerProvider =
    Provider<Future<LocalStore> Function()>((ref) {
  return () async {
    final dir = Platform.isWindows || Platform.isMacOS
        ? await getApplicationSupportDirectory()
        : await getApplicationDocumentsDirectory();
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

  /// Applies [result]: paired → slots + resident chain; unpaired → only the
  /// desktop resident entry points.
  ///
  /// Never throws: each activation stage is fault-isolated (a broken service
  /// must not block the rest), and the guard flag is set before any work so
  /// concurrent invocations collapse to one run. The desktop entry-point
  /// mount is fire-and-forget — a tray/hotkey platform channel that never
  /// answers (headless host) must not delay the session and slots.
  Future<void> apply(AppStartupResult result) async {
    if (_read(startupAppliedProvider)) return;
    _read(startupAppliedProvider.notifier).state = true;

    // 0. Desktop resident entry points (T-19 / T-21), BEFORE the pairing
    //    branch: the app hides instead of closing, so an unpaired instance
    //    without its menu-bar tray would be unreachable until reboot. The
    //    tray renders the offline / needs-pairing state from the status
    //    stream, which needs no pairing material.
    if (Platform.isWindows || Platform.isMacOS) {
      unawaited(_mountDesktopEntryPoints());
    }

    final credentials = result.credentials;
    if (credentials == null) return; // unpaired: everything else stays silent.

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

  /// Mounts the tray surface and the system-wide hotkeys.
  ///
  /// Fire-and-forget body (see [apply]): each stage is fault-isolated, and a
  /// platform channel that never answers (headless / test host) stalls only
  /// these cosmetic surfaces, never the resident sync chain.
  Future<void> _mountDesktopEntryPoints() async {
    try {
      final trayController =
          await _read(desktop_di.trayControllerProvider.future);
      await trayController.start();
    } on Object catch (e) {
      logPipelineError('startup.tray', e);
      // No tray surface: the window and its routes stay usable.
    }
    try {
      await _read(desktop_di.hotkeyMountProvider.future);
    } on Object catch (e) {
      logPipelineError('startup.hotkey', e);
      // Hotkeys taken by another app: in-window shortcuts still work.
    }
  }
}
