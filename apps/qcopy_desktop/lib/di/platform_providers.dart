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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_desktop/platform/macos_clipboard.dart';
import 'package:qcopy_desktop/platform/macos_hotkey.dart';
import 'package:qcopy_desktop/platform/macos_keystore.dart';
import 'package:qcopy_desktop/platform/macos_mdns.dart';
import 'package:qcopy_desktop/platform/macos_notification.dart';
import 'package:qcopy_desktop/platform/macos_tray.dart';
import 'package:qcopy_desktop/platform/keychain_backend.dart';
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

/// Injection point for the macOS system-notification adapter.
///
/// TODO(T-18): once `NotificationInterface` is added to qcopy_sync, retype
/// this provider accordingly.
final notificationProvider = Provider<MacosNotification>((ref) {
  return const MacosNotification();
});

/// Injection point for the macOS system-tray adapter.
///
/// TODO(T-19): wire [MacosTray] to the connection state machine and
/// `tray_manager` plugin.
final trayProvider = Provider<MacosTray>((ref) {
  return const MacosTray();
});

/// Injection point for the macOS global-hotkey adapter.
///
/// TODO(T-21): wire [MacosHotkey] to `hotkey_manager` for ⌘K / ⌘, shortcuts.
final hotkeyProvider = Provider<MacosHotkey>((ref) {
  return const MacosHotkey();
});
