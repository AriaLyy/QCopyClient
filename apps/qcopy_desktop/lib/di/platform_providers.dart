/// Platform-interface dependency-injection layer for the QCopy desktop shell.
///
/// This is the DIP boundary: qcopy_sync depends on abstract interfaces
/// ([KeyStoreInterface], [MdnsInterface]); the desktop app provides the
/// concrete macOS implementations here, wired through Riverpod providers.
///
/// Two categories of providers exist:
///
/// 1. **Real implementations** (delivered): [MacosKeystore] (T-04) and
///    [MacosMdns] (T-13). These are production-ready.
///
/// 2. **Stub injection points** (TODO B6): [MacosClipboard] (T-17),
///    [MacosNotification] (T-18), [MacosTray] (T-19), [MacosHotkey] (T-21).
///    These are compile-only placeholders that throw [UnimplementedError] at
///    runtime. They exist so the DI graph is complete and the app compiles;
///    each is overridden by its real implementation when the corresponding
///    B6 task lands.
///
/// AC-T16-1: ProviderScope overrides inject macOS platform impl.
library;

import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_desktop/platform/macos_autostart.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/platform/macos_clipboard.dart';
import 'package:qcopy_desktop/platform/macos_hotkey.dart';
import 'package:qcopy_desktop/platform/macos_keystore.dart';
import 'package:qcopy_desktop/platform/macos_mdns.dart';
import 'package:qcopy_desktop/platform/macos_notification.dart';
import 'package:qcopy_desktop/platform/macos_tray.dart';
import 'package:qcopy_desktop/platform/keychain_backend.dart';
import 'package:qcopy_desktop/services/tray_controller.dart';
import 'package:qcopy_desktop/services/tray_l10n.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Backend seam (overridable in tests)
// ---------------------------------------------------------------------------

/// Keychain backend used by [keystoreProvider].
///
/// In production this resolves to [SecureStorageKeychainBackend] (macOS
/// Keychain). Tests override this provider with an in-memory double to
/// avoid platform channels.
final keychainBackendProvider = Provider<KeychainBackend>((ref) {
  return SecureStorageKeychainBackend();
});

// ---------------------------------------------------------------------------
// Real platform-interface providers (delivered)
// ---------------------------------------------------------------------------

/// Injects the macOS [KeyStoreInterface] implementation (T-04).
///
/// Resolves to [MacosKeystore] backed by the [keychainBackendProvider].
final keystoreProvider = Provider<KeyStoreInterface>((ref) {
  return MacosKeystore(backend: ref.watch(keychainBackendProvider));
});

/// Injects the macOS [MdnsInterface] implementation (T-13).
///
/// Resolves to [MacosMdns] using Bonjour via the `bonsoir` plugin.
final mdnsProvider = Provider<MdnsInterface>((ref) {
  return MacosMdns();
});

// ---------------------------------------------------------------------------
// Real platform-interface providers (delivered)
// ---------------------------------------------------------------------------

/// Injects the macOS [ClipboardInterface] implementation (T-17).
///
/// Resolves to [MacosClipboard] which polls NSPasteboard.changeCount via a
/// [PasteboardBackend]. The watcher ([ClipboardWatcher]) depends on this
/// provider through the abstract [ClipboardInterface] contract (DIP).
final clipboardProvider = Provider<ClipboardInterface>((ref) {
  return MacosClipboard();
});

/// Injection point for the macOS system-notification adapter (T-18 / US-T06).
///
/// Resolves to [MacosNotification] which wraps UNUserNotificationCenter via
/// a [NotificationBackend]. Typed against the [NotificationInterface] contract
/// (DIP) so the [BroadcastHandler] and tests depend only on the abstraction.
final notificationProvider = Provider<NotificationInterface>((ref) {
  return MacosNotification();
});

/// Injection point for the macOS system-tray adapter.
///
/// Resolves to [MacosTray] (T-19) implementing [TrayInterface]. Typed against
/// the interface (DIP) so tests override with a fake tray.
final trayProvider = Provider<TrayInterface>((ref) {
  return MacosTray();
});

// ---------------------------------------------------------------------------
// T-19: tray controller wiring (connection status → tray surface)
// ---------------------------------------------------------------------------

/// Resolves localized tray strings for the active platform locale.
///
/// The tray service has no [BuildContext]; this provider loads
/// [AppLocalizations] via the delegate (locale-only, no widget tree) and maps
/// it to a [TrayL10n] bundle.
final trayL10nProvider = FutureProvider<TrayL10n>((ref) async {
  final locale = PlatformDispatcher.instance.locale;
  final l10n = await AppLocalizations.delegate.load(locale);
  return TrayL10n.fromAppLocalizations(l10n);
});

/// Builds the [TrayController] once the l10n bundle is resolved.
///
/// The controller subscribes to [connectionStatusStreamProvider] and drives
/// [trayProvider]. Menu-action callbacks are TODO placeholders — the target
/// windows (history popup / settings / pairing) land in T-20+ and will replace
/// them. The controller is started/stopped by the app lifecycle task.
final trayControllerProvider = FutureProvider<TrayController>((ref) async {
  final l10n = await ref.watch(trayL10nProvider.future);
  return TrayController(
    tray: ref.watch(trayProvider),
    statusStream: ref.watch(connectionStatusStreamProvider),
    l10n: l10n,
    onOpenPopup: () async {
      // TODO(T-20): open the history popup window (⌘K equivalent).
    },
    onOpenSettings: () async {
      // TODO(T-22): open the settings window (⌘, equivalent).
    },
    onRepairPairing: () async {
      // TODO(T-20): open the pairing guide window.
    },
    onQuit: () async {
      // TODO(T-21): confirm + release hotkey/tray/connection, then quit.
    },
    onShowToast: (message) async {
      // TODO(T-18): route to the notification adapter.
    },
    onNavigateToPairing: () async {
      // TODO(T-20): focus the pairing guide window (KICKED flow).
    },
  );
});

/// Injects the macOS [HotkeyInterface] implementation (T-21, D-F02).
///
/// Resolves to [MacosHotkey] backed by the `hotkey_manager` plugin; ⌘K is
/// registered system-wide to summon the history popup from any foreground
/// application.
final hotkeyProvider = Provider<HotkeyInterface>((ref) {
  return MacosHotkey();
});

/// Injects the macOS auto-start service (T-21, D-F05).
///
/// Resolves to [AutostartService], which writes/removes the
/// `com.qcopy.desktop` LaunchAgent to toggle login auto-start.
final autostartProvider = Provider<AutostartService>((ref) {
  return AutostartService();
});
