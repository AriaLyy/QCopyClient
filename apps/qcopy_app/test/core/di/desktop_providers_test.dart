// T-16 AC-T16-1: ProviderScope overrides inject macOS platform impl.
//
import 'dart:io';
// Verifies that the production DI wiring resolves each platform-interface
// provider to its macOS implementation (or stub placeholder for B6 tasks).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/desktop_providers.dart';
import 'package:qcopy_app/platform/desktop/keychain_backend.dart';
import 'package:qcopy_app/platform/desktop/macos_autostart.dart';
import 'package:qcopy_app/platform/desktop/clipboard_poller.dart';
import 'package:qcopy_app/platform/desktop/desktop_notification.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('platform_providers DI resolution (AC-T16-1)', () {
    late ProviderContainer container;

    setUp(() {
      // Production overrides minus the real Keychain backend (platform
      // channels are unavailable in unit tests). We override only the
      // backend seam; the keystoreProvider itself still creates a
      // SecureKeystore, proving the wiring is correct.
      container = ProviderContainer(
        overrides: [
          keychainBackendProvider.overrideWithValue(_InMemoryKeychainBackend()),
        ],
      );
    });

    tearDown(() => container.dispose());

    test('keystoreProvider resolves to SecureKeystore (real impl, T-04)',
        () {
      final keystore = container.read(keystoreProvider);
      // SecureKeystore implements KeyStoreRepository which implements
      // KeyStoreInterface. The provider is typed as KeyStoreInterface.
      expect(keystore.runtimeType.toString(), contains('SecureKeystore'));
      expect(keystore, isA<KeyStoreInterface>());
    });

    test('mdnsProvider resolves to BonjourMdns (real impl, T-13)', () {
      final mdns = container.read(mdnsProvider);
      expect(mdns.runtimeType.toString(), contains('BonjourMdns'));
      expect(mdns, isA<MdnsInterface>());
    });

    test('clipboardProvider resolves to PollingClipboard (real impl, T-17)',
        () {
      final clipboard = container.read(clipboardProvider);
      expect(clipboard.runtimeType.toString(), contains('PollingClipboard'));
      expect(clipboard, isA<ClipboardInterface>());
    });

    test(
        'notificationProvider resolves to DesktopNotification (real impl, T-18)',
        () {
      final notification = container.read(notificationProvider);
      expect(notification.runtimeType.toString(), contains('DesktopNotification'));
      expect(notification, isA<NotificationInterface>());
    });

    test(
        'trayProvider resolves to the host tray (T-19 StatusItemTray / '
        'T-43 WindowsTray, implements TrayInterface)', () {
      final tray = container.read(trayProvider);
      final expected =
          Platform.isWindows ? contains('WindowsTray') : contains('StatusItemTray');
      expect(tray.runtimeType.toString(), expected);
      expect(tray, isA<TrayInterface>());
    });

    test('hotkeyProvider resolves to GlobalHotkey (real impl, T-21)', () {
      final hotkey = container.read(hotkeyProvider);
      expect(hotkey.runtimeType.toString(), contains('GlobalHotkey'));
      expect(hotkey, isA<HotkeyInterface>());
    });

    test('autostartProvider resolves to AutostartService (real impl, T-21)',
        () {
      final autostart = container.read(autostartProvider);
      expect(autostart.runtimeType.toString(), contains('AutostartService'));
      expect(autostart, isA<AutostartService>());
    });
  });
}

/// In-memory KeychainBackend double for unit tests (no platform channels).
class _InMemoryKeychainBackend implements KeychainBackend {
  final Map<String, String> _store = {};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async => _store[key] = value;

  @override
  Future<void> delete(String key) async => _store.remove(key);
}
