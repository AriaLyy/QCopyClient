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
import 'dart:io' show InternetAddress, Platform;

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
import 'package:qcopy_app/core/di/widget_providers.dart';
import 'package:qcopy_app/platform/discovery/local_network_access.dart';

// ---------------------------------------------------------------------------
// Coordinator composition
// ---------------------------------------------------------------------------

/// Production local-store opener (T-37).
///
/// Opens the kernel [SqfliteLocalStore] at `<documents>/qcopy_sync.db`.
/// Android/iOS/macOS go through the sqflite plugin's platform channel;
/// desktop has no plugin registration, so `sqflite.databaseFactory` throws
/// there and the store silently never loads — the kernel's own default FFI
/// factory (sqflite_common_ffi) is the desktop path.
final localStoreOpenerProvider =
    Provider<Future<LocalStore> Function()>((ref) {
  return () async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final store = await SqfliteLocalStore.open(
        dbPath: '${dir.path}/qcopy_sync.db',
        factory: _pluginFactoryOrNull(),
      );
      logPipeline('startup.localStore',
          'opened ${dir.path}/qcopy_sync.db (factory=${_usesPlugin ? 'plugin' : 'ffi'})');
      return store;
    } catch (e, st) {
      // The coordinator degrades any opener failure to unpaired; without this
      // line the desktop only shows "本地数据读取失败" and no cause.
      logPipelineError('startup.localStore', e, st);
      rethrow;
    }
  };
});

/// Hosts that ship a sqflite platform implementation. Windows/Linux never do,
/// and macOS does only in the real app bundle — a `flutter test` VM has no
/// plugin registration either.
bool get _usesPlugin =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

/// The sqflite plugin factory when it is actually registered, else null so the
/// kernel falls back to its FFI factory. Reading [sqflite.databaseFactory]
/// without registration throws a StateError, which would otherwise take the
/// whole startup coordinator down on a desktop test host.
sqflite.DatabaseFactory? _pluginFactoryOrNull() {
  if (!_usesPlugin) return null;
  try {
    return sqflite.databaseFactory;
  } on StateError {
    return null;
  }
}

/// The startup coordinator over the persisted trust material.
///
/// The two read seams log what they found: the coordinator itself stays pure
/// Dart, and its degrade-to-unpaired branches are only diagnosable from here.
final appStartupCoordinatorProvider = Provider<AppStartupCoordinator>((ref) {
  final openLocalStore = ref.watch(localStoreOpenerProvider);
  return AppStartupCoordinator(
    readDeviceId: () async {
      final value = await ref.watch(deviceIdStoreProvider).read();
      logPipeline('startup.bootstrap', 'deviceId=${value ?? '<missing>'}');
      return value;
    },
    readHubAddress: () async {
      final value =
          await ref.watch(secureTrustStoreProvider).hubAddressStore.read();
      logPipeline('startup.bootstrap', 'hubAddress=${value ?? '<missing>'}');
      return value;
    },
    readRestAddress: () async {
      final value =
          await ref.watch(secureTrustStoreProvider).restAddressStore.read();
      logPipeline('startup.bootstrap', 'restAddress=${value ?? '<missing>'}');
      return value;
    },
    // Reuse the store already opened by the unpaired local-first arm rather
    // than re-opening qcopy_sync.db (sqflite defaults to singleInstance: true,
    // so a duplicate open returns a second wrapper around the same Database).
    openLocalStore: () async {
      final existing = ref.read(loadedLocalStoreProvider);
      if (existing != null) {
        logPipeline('startup.localStore',
            'reusing already-open local store (skipping duplicate open)');
        return existing;
      }
      return openLocalStore();
    },
  );
});

/// Whether the startup wiring already ran (idempotence guard for the applier;
/// hot restarts / double frame callbacks must never re-drain the cold-start
/// share).
final startupAppliedProvider = StateProvider<bool>((ref) => false);

/// Whether the resident chain has been activated with real credentials.
///
/// Kept apart from [startupAppliedProvider] on purpose: on a first run the
/// gate fires one apply with an UNPAIRED result (desktop tray/hotkeys only),
/// and the pairing guide's done-path fires a second one with real
/// credentials — the run-once guard must not collapse that second, paired
/// apply, or the session (and with it clipboard sync) never starts.
final startupActivatedProvider = StateProvider<bool>((ref) => false);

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
  ///
  /// [isDesktopHost] overrides the desktop gating (`Platform.isWindows ||
  /// Platform.isMacOS`) so tests can drive the desktop arm (tray / hotkey /
  /// desktop receipts) on any host and prove the mobile path stays unarmed.
  StartupApplier({required ProviderReader read, bool? isDesktopHost})
      : _read = read,
        _isDesktopHost =
            isDesktopHost ?? (Platform.isWindows || Platform.isMacOS);

  final ProviderReader _read;

  /// Desktop-gate for the resident desktop surfaces (steps 3b-3e).
  final bool _isDesktopHost;

  /// Mobile local-network gate. Android 16+ enforces `ACCESS_LOCAL_NETWORK`,
  /// and it does so against the DEVICE's rules — field-proven 2026-12-06 on
  /// an Android 17 device where a targetSdk-35 build had every LAN socket
  /// dropped while the old targetSdk-keyed seam answered "granted", leaving
  /// the connect loop spinning on timeouts forever. So: ask the seam; if the
  /// entitlement is missing, raise the system prompt once — apply() runs at
  /// app open, a user action, so this is not a background scan — and park
  /// the connect loop on a refusal instead of dialing into dead sockets.
  /// Desktop hosts and a failing gate never block the session (fail-open).
  Future<bool> _lanAccessReady() async {
    if (_isDesktopHost) return true;
    try {
      final access = _read(localNetworkAccessProvider);
      var status = await access.status();
      if (status.isGranted) return true;
      logPipeline('startup.lan',
          'ACCESS_LOCAL_NETWORK not granted (${status.name}) — asking once');
      status = await access.request();
      if (status.isGranted) return true;
      logPipeline('startup.lan',
          'connect loop parked — grant LAN access to reach the hub');
      return false;
    } on Object catch (e, st) {
      // The gate must never take the session down with it.
      logPipelineError('startup.lan', e, st);
      return true;
    }
  }

  /// Discovers the hub's real REST endpoint over mDNS and heals a missing
  /// REST record (legacy pairing) — persists it and hot-swaps the loaded
  /// session config so the file path stops guessing the contract default.
  ///
  /// The REST endpoints (pairing, file upload/download) speak plain HTTP,
  /// so the healed record carries the http scheme. Hubs that do not advertise
  /// `api_port` (or advertise it equal to the gateway port — not a valid
  /// dual-port deployment) are skipped. Never throws.
  Future<void> _healRestEndpoint(AppStartupCredentials credentials) async {
    try {
      final servers =
          await _read(mdnsProvider).discover(timeout: const Duration(seconds: 5));
      DiscoveredServer? hub;
      for (final s in servers) {
        if (s.ip == credentials.host ||
            credentials.host.startsWith('${s.hostname}.')) {
          hub = s;
          break;
        }
      }
      if (hub == null ||
          hub.apiPort == null ||
          hub.apiPort == hub.port) {
        logPipeline('startup.restHeal',
            'no distinct mDNS api_port for ${credentials.host} '
            '(${servers.length} seen) — keeping contract fallback');
        return;
      }
      // Prefer the IP literal: Dart's HttpClient has been observed stalling
      // minutes on `.local` name resolution while raw sockets resolve fine,
      // and the file path is the one HTTP client that dials this host.
      final resolved = await InternetAddress.lookup(hub.ip)
          .catchError((_) => <InternetAddress>[]);
      final hostText = resolved.isNotEmpty ? resolved.first.address : hub.ip;
      final restText = 'http://$hostText:${hub.apiPort}';
      await _read(secureTrustStoreProvider).restAddressStore.write(restText);
      // NO config hot-swap here: syncSessionProvider watches the config, and
      // swapping it mid-run orphans the live session (its socket keeps
      // pinging while a never-started replacement owns the status stream —
      // the UI shows offline forever). The healed record takes effect on the
      // next launch.
      logPipeline('startup.restHeal', 'rest record healed: $restText');
    } on Object catch (e, st) {
      logPipelineError('startup.restHeal', e, st);
    }
  }

  /// Desktop local-first arm (桌面端允许未配对): open the local store and
  /// start the clipboard watcher WITHOUT pairing, so copies land in the
  /// local history and the shared offline queue while the app is unpaired;
  /// the session the pairing-done apply starts restores + drains them.
  ///
  /// The session, tray, hotkeys and receipts stay silent — those remain
  /// pairing-derived. Never throws (each stage fault-isolated).
  Future<void> _armDesktopLocalFirst() async {
    if (!_isDesktopHost) return;
    // 1. Store slot — the local history must exist before anything reads it.
    try {
      if (_read(loadedLocalStoreProvider) == null) {
        final store = await _read(localStoreOpenerProvider)();
        _read(loadedLocalStoreProvider.notifier).state = store;
        _read(_localStoreDisposerProvider);
        logPipeline('startup.localStore',
            'store opened for the unpaired local-first arm');
      }
    } on Object catch (e, st) {
      logPipelineError('startup.localStore', e, st);
    }
    // 2. Outbound watcher — capture → ledger + offline queue; pushes park.
    try {
      _read(desktopClipboardWatcherProvider).start();
      logPipeline('startup.outbound',
          'clipboard watcher started (unpaired local-first)');
    } on Object catch (e, st) {
      logPipelineError('startup.outbound', e, st);
    }
  }

  /// Android widget refresh arm (widget iteration T-3): starts the one live
  /// refresher fed by the ledger streams. Safe on every host (Android-only
  /// inside), safe to call from both apply() branches (start is idempotent),
  /// and fault-isolated like every other arm.
  void _armWidgetRefresh() {
    if (!Platform.isAndroid) return;
    try {
      _read(widgetRefresherProvider).start();
      logPipeline('startup.widgetRefresh', 'widget refresher started');
    } on Object catch (e, st) {
      logPipelineError('startup.widgetRefresh', e, st);
    }
  }

  /// Applies [result]: paired → slots + resident chain; unpaired → desktop
  /// local-first arm (store + watcher; 桌面端允许未配对) with the sync
  /// session still silent.
  ///
  /// Never throws: each activation stage is fault-isolated (a broken service
  /// must not block the rest), and the guard flag is set before any work so
  /// concurrent invocations collapse to one run.
  Future<void> apply(AppStartupResult result) async {
    final credentials = result.credentials;
    if (credentials == null) {
      if (_read(startupAppliedProvider)) {
        logPipeline('startup.apply', 'skipped — already applied this run');
        return;
      }
      _read(startupAppliedProvider.notifier).state = true;
      logPipeline('startup.apply',
          'unpaired result — desktop local-first arm (store + watcher + tray), session silent');
      await _armDesktopLocalFirst();
      _armWidgetRefresh();
      // Tray + global hotkey are LOCAL surfaces (restore / quit / summon):
      // without them a hidden window is an unreachable ghost process —
      // exactly the 「点 X 后找不回应用」 symptom. Receipts stay silent
      // (they need the session's incoming stream). Desktop hosts only —
      // the tray/hotkey seams have no mobile arm.
      if (_isDesktopHost) unawaited(_armDesktopShell());
      return; // session / receipts stay silent.
    }
    if (_read(startupActivatedProvider)) {
      logPipeline('startup.apply', 'skipped — resident chain already live');
      return;
    }
    _read(startupActivatedProvider.notifier).state = true;
    _read(startupAppliedProvider.notifier).state = true;

    logPipeline('startup.apply',
        'paired device=${credentials.deviceId} hub=${credentials.host}:${credentials.port}');

    // 1. Persistence slots FIRST — session construction reads both.
    //
    // Handle reuse: the unpaired local-first arm may already have opened the
    // db. Only close a discarded fresh store when it owns a DISTINCT database
    // handle — sqflite's default `singleInstance: true` hands back the SAME
    // underlying Database wrapped in a new SqfliteLocalStore, so closing that
    // wrapper would close the live handle `existingStore` still holds.
    final existingStore = _read(loadedLocalStoreProvider);
    if (existingStore != null) {
      final fresh = result.localStore;
      final sharesHandle = existingStore is SqfliteLocalStore &&
          fresh != null &&
          existingStore.sharesDatabaseWith(fresh);
      if (!identical(existingStore, fresh) && fresh != null && !sharesHandle) {
        try {
          await fresh.close();
        } on Object catch (e) {
          logPipelineError('startup.localStore', e);
        }
      }
      if (!identical(existingStore, fresh) && fresh != null) {
        logPipeline('startup.apply',
            'store slot reused (opened by the unpaired local-first arm)');
      }
    } else {
      _read(loadedLocalStoreProvider.notifier).state = result.localStore;
      _read(_localStoreDisposerProvider);
    }
    _read(loadedSessionConfigProvider.notifier).state = SyncSessionConfig(
      deviceId: credentials.deviceId,
      host: credentials.host,
      port: credentials.port,
      restHost: credentials.restHost,
      restPort: credentials.restPort,
      restScheme: credentials.restScheme,
    );
    logPipeline('startup.apply',
        'slots set (localStore=${existingStore != null || result.localStore != null}, sessionConfig ready)');
    _armWidgetRefresh();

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
      logPipeline('startup.tlsPin',
          pem == null ? 'no stored cert — default trust chain' : 'pinned paired hub cert');
    } on Object catch (e, st) {
      logPipelineError('startup.tlsPin', e, st);
      // Secure-storage read failure: degrade to the default trust chain.
    }

    // 1c. REST endpoint self-heal: devices paired before the REST record
    //     existed run on the contract-default guess, which does not match
    //     every hub deployment. The hub publishes its real REST port in the
    //     mDNS TXT (api_port) the pairing guide already consumes — consult
    //     it once, persist the record, and hot-swap the loaded config so
    //     this session uses it too (no re-pairing).
    if (credentials.restHost == null) {
      unawaited(_healRestEndpoint(credentials));
    }

    // 2. Session connect loop (AUTH + reconnect + queue drain) — parked
    //    while the host withholds local-network access (Android LNP).
    //    Resolve the instance over the just-written slots first, then pin it
    //    as the wire owner on start success — stale syncSessionProvider
    //    rebuilds must return it (see liveSyncSessionProvider).
    final session = _read(syncSessionProvider);
    if (await _lanAccessReady()) {
      try {
        await session.start();
        _read(liveSyncSessionProvider.notifier).state = session;
        logPipeline('startup.session', 'connect loop started');
      } on Object catch (e, st) {
        logPipelineError('startup.session', e, st);
        // Transport failures are the session's own reconnect business; a
        // construction failure degrades to the offline placeholder status.
      }
    } else {
      logPipeline('startup.session',
          'connect loop parked — ACCESS_LOCAL_NETWORK not granted');
    }

    // 3. Resident receive pipeline (clipboard writes + notifications).
    try {
      _read(mobileBroadcastServiceProvider);
      logPipeline('startup.receive', 'receive pipeline armed');
    } on Object catch (e, st) {
      logPipelineError('startup.receive', e, st);
      // Degraded pipeline: banners/toasts stay silent, pages keep working.
    }

    // 3b. Desktop outbound: clipboard watcher pushes local copies (T-107).
    //     Mobile keeps its share-entry/instant-read flows instead.
    if (_isDesktopHost) {
      try {
        _read(desktopClipboardWatcherProvider).start();
        logPipeline('startup.outbound', 'clipboard watcher started');
      } on Object catch (e, st) {
        logPipelineError('startup.outbound', e, st);
        // Degraded outbound: manual send surfaces keep working.
      }

      // 3c. Desktop inbound receipts (#19 / T-18 / US-T06 desktop arm):
      //     BROADCAST_CLIP → dedup → clipboard write + system toast. Shares
      //     the session's incoming stream and dedup guard with the step-3
      //     mobile pipeline, so each envelope is handled exactly once; the
      //     permission gate is a desktop no-op (broadcast_providers.dart),
      //     which is what keeps file receipts off the banner path.
      try {
        _read(desktop_di.desktopBroadcastHandlerProvider).start();
        logPipeline('startup.receive.desktop',
            'desktop broadcast handler armed (file receipts notify)');
        // T-12: remote favorite/delete changes land in real time.
        try {
          _read(remoteChangeHandlerProvider).start();
          logPipeline('startup.receive.favorites',
              'remote change handler armed');
        } on Object catch (e, st) {
          logPipelineError('startup.receive.favorites', e, st);
        }
      } on Object catch (e, st) {
        logPipelineError('startup.receive.desktop', e, st);
        // Degraded receipts: desktop file arrivals stay silent.
      }

      // 3d/3e. Tray icon + global hotkey (#6 / D-F02, D-F04) activate IN THE
      //     BACKGROUND: both cross into Win32/Carbon FFI whose completion is
      //     not tied to the Dart event loop, so awaiting them inline let a
      //     slow (or, under fake-async tests, never-completing) tray start
      //     stall every later activation stage — including the share
      //     cold-start drain. They are independent resident services, so
      //     concurrency loses nothing and the fault-isolation contract holds.
      unawaited(_armDesktopShell());
    }

    // 4. Foreground instant-read lifecycle observer (US-T04).
    //    Mobile arm: it pulls the latest pasteboard through the mobile
    //    clipboard's readLatest(), a type `clipboardProvider` only yields on
    //    Android and iOS — everywhere else the cast would throw a TypeError
    //    (desktop is covered by the outbound watcher at step 3b).
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        _read(appLifecycleObserverProvider);
        logPipeline('startup.lifecycle', 'instant-read observer armed');
      } on Object catch (e, st) {
        logPipelineError('startup.lifecycle', e, st);
        // Degraded observer: resumed-triggered reads stay silent.
      }
    } else {
      logPipeline('startup.lifecycle',
          'skipped — instant-read is a mobile arm (outbound watcher covers desktop)');
    }

    // 5. Share entry: foreground stream + the one-shot cold-start drain
    //    (a share that launched the app; offline sends park in the queue).
    try {
      final shareEntry = _read(shareEntryServiceProvider);
      shareEntry.start();
      await shareEntry.handleColdStart();
      logPipeline('startup.share', 'share entry running (cold start drained)');
    } on UnimplementedError catch (e) {
      // Share intake is a mobile-only seam (no share-sheet registration on
      // desktop); the desktop path is the outbound clipboard watcher. An
      // expected platform gap, not a fault — log it as one line, no stack.
      logPipeline('startup.share', 'unavailable on this host (${e.message})');
    } on Object catch (e, st) {
      logPipelineError('startup.share', e, st);
      // Best-effort (feedback isolation contract, T-29).
    }
  }

  /// Re-arms the resident chain after a completed pairing run (UI §6 重新配对).
  ///
  /// The pairing guide's Done path calls this INSTEAD of relying on the
  /// startup gate whenever the chain is already live (2026-11-28: pairing
  /// success must never leave the session un-started, whichever surface the
  /// guide was opened from — settings re-pair, tray, status dot, revoked).
  /// The trust material may have changed (new device id / hub); the revoked
  /// page's 重试连接 is the same engine with nothing changed — see
  /// [rearmSession]. Never throws.
  Future<void> rearmAfterPairing() => rearmSession();

  /// Rebuilds and restarts the resident session from the persisted trust
  /// material — the shared engine behind [rearmAfterPairing] and the revoked
  /// page's 重试连接 (2026-11-29).
  ///
  /// Not-yet-activated chain → the full first activation via [apply] over a
  /// fresh coordinator bootstrap. Already-live chain → a controlled swap:
  /// stop the running session, refresh the config + TLS-pin slots from the
  /// trust material on disk, start the rebuilt session, and restart the
  /// desktop consumers that hold loops over the OLD session's streams.
  ///
  /// The swap is what makes a retry without re-pairing possible: a session
  /// parked in needsPairing (KICKED / AUTH_FAIL REVOKED) has no in-process
  /// way back, while the rebuilt instance starts from a fresh machine. When
  /// an admin lifts a blacklist the trust on disk is already valid, so this
  /// alone restores the connection.
  ///
  /// The rebuild replays the previous terminal event on
  /// `sessionEventsProvider` (see `revokedRedirectFor`); callers that leave
  /// `/revoked` are protected by that guard. Never throws.
  Future<void> rearmSession() async {
    if (!_read(startupActivatedProvider)) {
      logPipeline('startup.rearm', 'chain not live yet — full first activation');
      try {
        // Read the coordinator directly: the bootstrap provider may hold a
        // stale pre-pairing snapshot here (this path runs exactly when the
        // gate never re-ran), and bootstrap() is a plain reload.
        final result = await _read(appStartupCoordinatorProvider).bootstrap();
        await apply(result);
      } on Object catch (e, st) {
        logPipelineError('startup.rearm', e, st);
      }
      return;
    }
    await _swapLiveSession();
  }

  /// The already-live re-arm: swap the resident session over to the fresh
  /// trust material (re-pair may mint a new device id or a different hub).
  ///
  /// The applier otherwise never hot-swaps the config mid-run (see
  /// `_healRestEndpoint`); this is the one sanctioned swap, and it is safe
  /// only because the old connect loop is stopped BEFORE the slot write and
  /// the consumers that need a live restart are re-started below.
  Future<void> _swapLiveSession() async {
    // 1. Read the trust material the guide just persisted. Missing/unparsable
    //    material keeps the current session untouched (conservative).
    String? deviceId;
    HubAddress? address;
    try {
      deviceId = await _read(deviceIdStoreProvider).read();
      final hubText =
          await _read(secureTrustStoreProvider).hubAddressStore.read();
      address = hubText == null ? null : parseHubAddress(hubText);
    } on Object catch (e, st) {
      logPipelineError('startup.rearm', e, st);
    }
    if (deviceId == null || deviceId.isEmpty || address == null) {
      logPipeline('startup.rearm',
          'trust material missing/unparsable — session kept as-is');
      return;
    }

    // 2. Stop the live session BEFORE the slot write, so its connect loop
    //    cannot outlive the config it was built from.
    try {
      await _read(syncSessionProvider).stop();
    } on StateError {
      // Unpaired graph (session seam still degraded) — nothing to stop.
    } on Object catch (e, st) {
      logPipelineError('startup.rearm', e, st);
    }

    // 3. Refresh the slots the resident chain reads. The swap invalidates
    //    syncSessionProvider (fresh device id / host / port), the status and
    //    event streams, and the broadcast pipelines that watch them; the
    //    mobile pipeline restarts inside its own provider build.
    String? restText;
    try {
      restText = await _read(secureTrustStoreProvider).restAddressStore.read();
    } on Object catch (e, st) {
      logPipelineError('startup.rearm', e, st);
    }
    var rest = restText == null ? null : parseHubAddress(restText);
    if (rest != null && InternetAddress.tryParse(rest.host) == null) {
      rest = await resolveRestHostByDial(rest);
    }
    _read(loadedSessionConfigProvider.notifier).state = SyncSessionConfig(
      deviceId: deviceId,
      host: address.host,
      port: address.port,
      restHost: rest?.host,
      restPort: rest?.port,
      restScheme: rest?.scheme,
    );
    try {
      final pem = await _read(secureTrustStoreProvider).serverCertStore.read();
      _read(loadedTlsPinningProvider.notifier).state = buildTlsPinning(pem);
    } on Object catch (e, st) {
      logPipelineError('startup.rearm', e, st);
      // Secure-storage read failure: degrade to the default trust chain.
    }
    logPipeline('startup.rearm',
        'slots refreshed device=$deviceId hub=${address.host}:${address.port}');

    // 3b. Drop the live-session slot BEFORE the rebuild read below: the
    //     re-pair swap is the one sanctioned rebuild-and-replace — with the
    //     slot still set, that read would hand back the just-stopped old
    //     instance and the fresh trust material would never take effect.
    _read(liveSyncSessionProvider.notifier).state = null;

    // 4. Start the rebuilt session — a fresh instance has a fresh machine, so
    //    the needsPairing park of the OLD instance cannot refuse this start.
    //    Same local-network gate as apply() step 2: a re-paired device on an
    //    enforcing Android must not spin a LAN-dead connect loop either.
    if (await _lanAccessReady()) {
      try {
        final session = _read(syncSessionProvider);
        await session.start();
        _read(liveSyncSessionProvider.notifier).state = session;
        logPipeline('startup.session', 're-paired connect loop started');
      } on Object catch (e, st) {
        logPipelineError('startup.session', e, st);
      }
    } else {
      logPipeline('startup.session',
          're-paired connect loop parked — ACCESS_LOCAL_NETWORK not granted');
    }

    // 5. Desktop: consumers rebuilt over the new session/status streams hold
    //    no live loop until started again (the applier normally does this
    //    once at apply time). Same fault isolation as apply() 3c/3d.
    if (_isDesktopHost) {
      try {
        final tray = _read(desktop_di.trayControllerProvider);
        await tray.start();
        logPipeline('startup.tray', 'tray controller restarted over the new session');
      } on Object catch (e, st) {
        logPipelineError('startup.tray', e, st);
      }
      try {
        _read(desktop_di.desktopBroadcastHandlerProvider).start();
        logPipeline('startup.receive.desktop',
            'desktop broadcast handler restarted (new session)');
      } on Object catch (e, st) {
        logPipelineError('startup.receive.desktop', e, st);
      }
      // 2026-12: 配置槽重写让 desktopClipboardWatcherProvider 变脏,但
      // Riverpod 重建是惰性的 —— 一次显式 read 让新 watcher 带着新坐标
      // 落地(构造即自复跳,start 幂等)。没有这一刀,旧 watcher 会一直
      // 持着旧 session 的推送闭包直到进程重启。
      try {
        _read(desktopClipboardWatcherProvider).start();
        logPipeline('startup.outbound',
            'clipboard watcher rebuilt over the new session');
      } on Object catch (e, st) {
        logPipelineError('startup.outbound', e, st);
      }
    }
  }

  /// Arms the desktop shell services (tray + hotkey) off the activation path.
  ///
  /// Each stage is independently fault-isolated AND runs on its own: a failed
  /// or stalled tray never blocks the hotkey, and neither can stall the rest
  /// of startup (they cross into Win32/Carbon FFI whose completion is not
  /// tied to the Dart event loop).
  ///
  /// 2026-12 用户报告「快捷键不生效」: the hotkey used to be armed strictly
  /// AFTER `await tray.start()`, so a session where the tray step never
  /// completed — silently, see `trayControllerProvider` — registered no
  /// hotkey at all. They are independent resident services; neither gates
  /// the other.
  Future<void> _armDesktopShell() async {
    await Future.wait<void>([_armTray(), _armHotkey()]);
  }

  Future<void> _armTray() async {
    try {
      // A synchronous read: the controller provider is deliberately not
      // async, so there is no future a dropped rebuild could strand.
      final tray = _read(desktop_di.trayControllerProvider);
      // Stage marker — "resolved" without the "started" line below pinpoints
      // a stall inside TrayController.start() (tray.init / first render).
      logPipeline('startup.tray', 'controller resolved — starting tray');
      await tray.start();
      logPipeline('startup.tray', 'tray controller started');
    } on Object catch (e, st) {
      logPipelineError('startup.tray', e, st);
      // Degraded tray: pages keep working, no status dot/context menu.
    }
  }

  Future<void> _armHotkey() async {
    // The GLOBAL popup hotkey. 2026-10: the popup accelerator is
    // user-configurable (设置 → 快捷键) — arm whatever is persisted, default
    // when nothing is. arm() also brings the settings accelerator (⌘, /
    // Ctrl+,) back on the same lifetime.
    try {
      final armed = await _read(desktop_di.popupHotkeyControllerProvider).arm();
      logPipeline('startup.hotkey',
          'global hotkey armed ($armed → history popup)');
    } on Object catch (e, st) {
      logPipelineError('startup.hotkey', e, st);
      // Degraded hotkey: the popup stays reachable from the tray menu.
    }
    // The IN-APP search shortcut (2026-12 用户: 「搜索框角标的 Ctrl K 不生效」):
    // publishes the persisted choice, default when nothing is. Its own try,
    // because it must not depend on the popup registration succeeding — and
    // AFTER it, because a search combo colliding with the popup hotkey is
    // refused, so the popup must already be the one in force.
    try {
      final armed =
          await _read(desktop_di.searchHotkeyControllerProvider).arm();
      logPipeline('startup.hotkey.search', 'in-app search shortcut armed ($armed)');
    } on Object catch (e, st) {
      logPipelineError('startup.hotkey.search', e, st);
      // Degraded: the notifier's initial value is the platform default, so
      // the shortcut keeps working — only a customized combo is lost.
    }
  }
}
