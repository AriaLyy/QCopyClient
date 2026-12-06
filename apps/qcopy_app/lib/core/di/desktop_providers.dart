/// Platform-interface dependency-injection layer for the QCopy desktop shell.
///
/// This is the DIP boundary: qcopy_sync depends on abstract interfaces
/// ([KeyStoreInterface], [MdnsInterface]); the desktop app provides the
/// concrete desktop implementations here, wired through Riverpod providers.
///
/// Implementations are platform-neutral by name ([PollingClipboard],
/// [GlobalHotkey], ...); the host-specific arm is selected behind
/// [kHostIsWindows] — secret store, pasteboard backend, hotkey accelerator, tray,
/// autostart and notifications all resolve to a real binding on both Windows
/// and macOS (FFI or a plugin; no runner-side native code).
///
/// AC-T16-1: ProviderScope overrides inject platform impls; tests keep using
/// fake seams and are unaffected by host dispatch.
library;

import 'dart:io' show exit, Platform;
import 'dart:ui';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qcopy_app/platform/desktop/macos_autostart.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/desktop/clipboard_poller.dart';
import 'package:qcopy_app/platform/desktop/global_hotkey.dart';
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';
import 'package:qcopy_app/platform/desktop/secure_keystore.dart';
import 'package:qcopy_app/platform/discovery/backends/bonsoir_backend.dart';
import 'package:qcopy_app/platform/discovery/lan_mdns.dart';
import 'package:qcopy_app/platform/desktop/desktop_notification.dart';
import 'package:qcopy_app/platform/desktop/local_notifier_backend.dart';
import 'package:qcopy_app/platform/desktop/status_item_tray.dart';
import 'package:qcopy_app/platform/desktop/windows_autostart.dart';
import 'package:qcopy_app/platform/desktop/windows_tray.dart';
import 'package:qcopy_app/platform/desktop/win_pasteboard_backend.dart';
import 'package:qcopy_app/platform/desktop/darwin_pasteboard_backend.dart';
import 'package:qcopy_app/platform/desktop_secret_store.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:qcopy_app/services/tray_controller.dart';
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show mobileDownloadServiceProvider;
import 'package:qcopy_app/services/broadcast_handler.dart';
import 'package:qcopy_app/services/popup_hotkey.dart';
import 'package:qcopy_app/services/search_hotkey.dart';
import 'package:qcopy_app/services/tray_l10n.dart';
import 'package:qcopy_app/services/window_preferences.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Whether the host OS is Windows (dispatch point for T-40 ~ T-45 arms).
final bool kHostIsWindows = Platform.isWindows;

// ---------------------------------------------------------------------------
// Backend seam (overridable in tests)
// ---------------------------------------------------------------------------

/// Secure store used by [keystoreProvider] on desktop.
///
/// Resolves to [DesktopSecretStore] — user-only files under the app-support
/// directory, replacing the macOS Keychain path. Tests override this provider
/// with an in-memory double to avoid file I/O.
final desktopSecretStoreProvider = Provider<SecureStorageBackend>((ref) {
  return DesktopSecretStore();
});

// ---------------------------------------------------------------------------
// Real platform-interface providers (delivered)
// ---------------------------------------------------------------------------

/// Injects the [KeyStoreInterface] implementation (T-04).
///
/// Resolves to [SecureKeystore] backed by the [desktopSecretStoreProvider].
final desktopKeystoreProvider = Provider<KeyStoreInterface>((ref) {
  return SecureKeystore(backend: ref.watch(desktopSecretStoreProvider));
});

/// Injects the [MdnsInterface] implementation (T-13).
///
/// [LanMdns] over the system Bonjour responder — the same implementation the
/// mobile app resolves on desktop hosts, via
/// `platform_providers.dart:mdnsProvider`.
final mdnsProvider = Provider<MdnsInterface>((ref) {
  return LanMdns(backends: const [BonsoirBackend()]);
});

// ---------------------------------------------------------------------------
// Real platform-interface providers (delivered)
// ---------------------------------------------------------------------------

/// Injects the [ClipboardInterface] implementation (T-17).
///
/// Resolves to [PollingClipboard], which polls the pasteboard change token and
/// arms its timer as soon as the [ClipboardWatcher] subscribes. The backend is
/// the host's FFI binding — Win32 user32 on Windows (T-41), NSPasteboard via
/// the ObjC runtime on macOS — so no MethodChannel or runner-side native code
/// is involved. The watcher depends on this provider through the abstract
/// [ClipboardInterface] contract (DIP).
final clipboardProvider = Provider<ClipboardInterface>((ref) {
  return PollingClipboard(
    backend: kHostIsWindows
        ? const WinPasteboardBackend()
        : const DarwinPasteboardBackend(),
  );
});

/// Injection point for the system-notification adapter (T-18 / US-T06).
///
/// Resolves to [DesktopNotification] over [LocalNotifierBackend]: the
/// local_notifier plugin drives Windows Toasts (T-45) and the macOS user
/// notification center from one Dart API, carrying the click callback into the
/// backend's [NotificationBackend.activations] stream. Typed against
/// [NotificationInterface] (DIP) so the [BroadcastHandler] and tests depend
/// only on the abstraction.
final notificationProvider = Provider<NotificationInterface>((ref) {
  return DesktopNotification(backend: LocalNotifierBackend());
});

/// Injection point for the system-tray adapter.
///
/// Resolves to [StatusItemTray] (T-19) on macOS or the NotifyIcon
/// [WindowsTray] (T-43, double-click summons) on Windows. Typed against
/// [TrayInterface] (DIP) so tests override with a fake tray. The Windows arm
/// gets the icon-extraction seams: tray_manager loads icons from a real file
/// path, so the bundled assets are written under the app support dir first.
final trayProvider = Provider<TrayInterface>((ref) {
  return kHostIsWindows
      ? WindowsTray(
          bundle: rootBundle,
          resolveBaseDir: getApplicationSupportDirectory,
        )
      : StatusItemTray();
});

// ---------------------------------------------------------------------------
// T-19: tray controller wiring (connection status → tray surface)
// ---------------------------------------------------------------------------

/// Persisted desktop window behaviour, wired to the app support dir.
///
/// A plain singleton rather than a provider: `main.dart` must read the
/// minimize-to-tray choice BEFORE the ProviderScope exists (the window
/// listener is installed in `main`), and the Settings toggle has to write the
/// very same file the boot read.
final WindowPreferences windowPreferences = WindowPreferences(
  resolveBaseDir: getApplicationSupportDirectory,
);

/// Resolves localized tray strings for the active platform locale.
///
/// The tray service has no [BuildContext]; this provider resolves
/// [AppLocalizations] through the generated locale lookup — the delegate's
/// `load` is a [SynchronousFuture], so there is nothing asynchronous to
/// await — and maps it to a [TrayL10n] bundle.
///
/// Deliberately SYNCHRONOUS (2026-12): as a FutureProvider it put an `await`
/// in the middle of [trayControllerProvider]'s first build, and that await
/// is what stranded the desktop arm (see [trayControllerProvider]).
final trayL10nProvider = Provider<TrayL10n>((ref) {
  final locale = PlatformDispatcher.instance.locale;
  return TrayL10n.fromAppLocalizations(lookupAppLocalizations(locale));
});

/// Builds the [TrayController] over the resolved l10n bundle.
///
/// The controller subscribes to [connectionStatusStreamProvider] and drives
/// [trayProvider]. Surface entry points publish [WindowIntent]s on the
/// [windowIntentBus]; the app shell (T-103) consumes them against the root
/// navigator.
///
/// Deliberately SYNCHRONOUS (2026-12 用户报告「快捷键不生效」, installed build,
/// 2 of 3 fresh-start paired sessions): this used to be a FutureProvider that
/// the startup arm took with a one-shot `ref.read(trayControllerProvider.future)`
/// — on a provider nothing listens to. Riverpod 2.6.1 cancels an in-flight
/// build the moment the provider or a dependency is invalidated and defers
/// the rebuild to the scheduler, which only rebuilds providers that HAVE
/// listeners; with none the rebuild is dropped, and the handed-out future
/// never completes and never errors. The tray then never started, and the
/// hotkey — armed after it — was never registered. A plain [Provider] has no
/// gap: the read either hands back a built controller or throws, so there is
/// nothing to strand.
final trayControllerProvider = Provider<TrayController>((ref) {
  final l10n = ref.watch(trayL10nProvider);
  // windowIntentBus is an app-global singleton: disposing this provider
  // (container teardown, Flutter hot restart) must NOT close it, or every
  // tray/hotkey entry point goes silently dead until the process restarts.
  // The explicit quit path (onQuit below) is the only legitimate close.
  final controller = TrayController(
    tray: ref.watch(trayProvider),
    statusStream: ref.watch(connectionStatusStreamProvider),
    l10n: l10n,
    onOpenPopup: () async {
      windowIntentBus.emit(
        const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
      );
    },
    onOpenFiles: () async {
      // Normal foreground window (like settings) — the file list is a
      // workspace surface, not a summon popup.
      windowIntentBus.emit(const WindowIntent(WindowRoutes.files));
    },
    onOpenAssistant: () async {
      // The 📎 chat/send surface — a normal window like files/settings.
      windowIntentBus.emit(const WindowIntent(WindowRoutes.assistant));
    },
    onOpenSettings: () async {
      windowIntentBus.emit(const WindowIntent(WindowRoutes.settings));
    },
    onRepairPairing: () async {
      windowIntentBus.emit(const WindowIntent(WindowRoutes.pairingGuide));
    },
    onQuit: () async {
      // Release resident surfaces, then exit (T-21 semantics).
      await ref.read(trayProvider).dispose();
      windowIntentBus.close();
      exit(0);
    },
    onShowToast: (message) async {
      final notifier = ref.read(notificationProvider);
      await notifier.notifyFile(title: 'QCopy', body: message);
    },
    onNavigateToPairing: () async {
      // Raised by the status stream (KICKED), not by a click: on a silent
      // login start the shell pushes this route without revealing the window
      // (登录项静默启动, 2026-12) — the toast already told the user.
      windowIntentBus.emit(
        const WindowIntent(WindowRoutes.pairingGuide, automatic: true),
      );
    },
  );
  // The status-stream override re-runs on the unpaired → paired transition
  // (it watches the config slot); this controller must unsubscribe then, or
  // two controllers feed the same native tray slot.
  ref.onDispose(controller.stop);
  return controller;
});

/// Global-hotkey accelerator that summons the history popup (D-F02):
/// `ctrl+k` on Windows, `cmd+k` (⌘K) elsewhere.
///
/// Consumed by the startup applier (`core/di/app_startup.dart`) when it arms
/// [hotkeyProvider]; the trigger publishes the history [WindowIntent] — the
/// exact dispatch the tray's open-popup entry uses (window_shell.dart
/// filters and routes it against the root navigator).
final String kHistoryHotkeyAccelerator = kHostIsWindows ? 'ctrl+k' : 'cmd+k';

/// Injects the [HotkeyInterface] implementation (T-21, D-F02).
///
/// Resolves to [GlobalHotkey] backed by the `hotkey_manager` plugin;
/// [kHistoryHotkeyAccelerator] is registered system-wide by the startup
/// applier to summon the history popup from any foreground application.
final hotkeyProvider = Provider<HotkeyInterface>((ref) {
  return GlobalHotkey();
});

/// Mounts the system-wide desktop hotkeys (T-21, D-F02).
///
/// Resolving this provider performs the registrations: the popup accelerator
/// (⌘K on macOS, Ctrl+K on Windows) summons the history popup and the settings
/// accelerator (⌘, / Ctrl+,) opens settings, both through the [windowIntentBus]
/// the app shell consumes. Registering while the OS already owns the
/// combination throws [HotkeyRegistrationException] — the startup applier
/// fault-isolates it so the rest of the resident chain still comes up.
final hotkeyMountProvider = FutureProvider<void>((ref) async {
  final hotkey = ref.watch(hotkeyProvider);
  await hotkey.register(popupHotkeyAccelerator, () {
    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
  });
  await hotkey.register(settingsHotkeyAccelerator, () {
    windowIntentBus.emit(const WindowIntent(WindowRoutes.settings));
  });
  ref.onDispose(() async {
    try {
      await hotkey.unregisterAll();
    } on Object {
      // Plugin already torn down with the process.
    }
  });
});

/// Injects the 「修改快捷键」controller (设置 → 快捷键, 2026-10): startup arms
/// the persisted popup accelerator through it, the settings page applies
/// changes through it, and the hint chips read the same
/// [popupHotkeySetting] it publishes.
final popupHotkeyControllerProvider = Provider<PopupHotkeyController>((ref) {
  return PopupHotkeyController(
    hotkey: ref.watch(hotkeyProvider),
    prefs: windowPreferences,
  );
});

/// Injects the 「搜索剪贴板」controller (设置 → 快捷键, 2026-12): startup
/// publishes the persisted in-app search accelerator through it, the settings
/// page applies changes through it, and the search keycap chips plus the
/// shell key listener read the same [searchHotkeySetting] it publishes.
///
/// Nothing here touches the OS — an in-app shortcut has nothing to register —
/// so, like [popupHotkeyControllerProvider], it is a plain [Provider]: the
/// startup arm gets a built controller or an error, never a future a dropped
/// rebuild could strand.
final searchHotkeyControllerProvider = Provider<SearchHotkeyController>((ref) {
  return SearchHotkeyController(prefs: windowPreferences);
});

/// Injects the auto-start service (T-21, D-F05).
///
/// Resolves to [AutostartService] (LaunchAgent plist) on macOS or the
/// registry Run-key [WindowsAutostartService] (T-44) on Windows; both share
/// the same implicit interface consumed by the settings layer.
final autostartProvider = Provider<AutostartService>((ref) {
  return kHostIsWindows ? WindowsAutostartService() : AutostartService();
});

/// Desktop resident receive pipeline (T-104 / US-T06): BROADCAST_CLIP →
/// dedup → system clipboard write + notification. Same contract the mobile
/// broadcast pipeline fulfils on Android; here the desktop arms from this
/// file supply clipboard/notifications.
///
/// Construction only — the startup applier (core/di/app_startup.dart, desktop
/// branch) calls [BroadcastHandler.start]; the desktop permission gate is a
/// no-op (broadcast_providers.dart), so file receipts surface as system
/// toasts instead of degrading to the in-app banner.
final desktopBroadcastHandlerProvider = Provider<BroadcastHandler>((ref) {
  final handler = BroadcastHandler(
    incoming: ref.watch(broadcastIncomingProvider),
    clipboard: ref.watch(clipboardProvider),
    notification: ref.watch(notificationProvider),
    dedupGuard: ref.watch(dedupGuardProvider),
    hasher: const Sha256Hasher(),
    // Received clips land in the cache + live feed (assistant chat shows
    // them in place, not only after the next resync).
    ledger: ref.watch(clipLedgerProvider),
    // Same rule as the mobile pipeline: a landed image is pulled through the
    // download engine so the chat shows the picture, not a file row.
    autoFetchImage: (item) =>
        ref.read(mobileDownloadServiceProvider).download(item),
  );
  ref.onDispose(handler.stop);
  return handler;
});
