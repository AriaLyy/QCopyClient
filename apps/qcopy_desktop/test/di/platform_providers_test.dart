// T-16 AC-T16-1: ProviderScope overrides inject macOS platform impl.
//
// Verifies that the production DI wiring resolves each platform-interface
// provider to its macOS implementation (or stub placeholder for B6 tasks).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/di/platform_providers.dart';
import 'package:qcopy_desktop/platform/keychain_backend.dart';
import 'package:qcopy_desktop/platform/macos_autostart.dart';
import 'package:qcopy_desktop/platform/macos_clipboard.dart';
import 'package:qcopy_desktop/platform/macos_notification.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('platform_providers DI resolution (AC-T16-1)', () {
    late ProviderContainer container;

    setUp(() {
      // Production overrides minus the real Keychain backend (platform
      // channels are unavailable in unit tests). We override only the
      // backend seam; the keystoreProvider itself still creates a
      // MacosKeystore, proving the wiring is correct.
      container = ProviderContainer(
        overrides: [
          keychainBackendProvider.overrideWithValue(_InMemoryKeychainBackend()),
        ],
      );
    });

    tearDown(() => container.dispose());

    test('keystoreProvider resolves to MacosKeystore (real impl, T-04)',
        () {
      final keystore = container.read(keystoreProvider);
      // MacosKeystore implements KeyStoreRepository which implements
      // KeyStoreInterface. The provider is typed as KeyStoreInterface.
      expect(keystore.runtimeType.toString(), contains('MacosKeystore'));
      expect(keystore, isA<KeyStoreInterface>());
    });

    test('mdnsProvider resolves to MacosMdns (real impl, T-13)', () {
      final mdns = container.read(mdnsProvider);
      expect(mdns.runtimeType.toString(), contains('MacosMdns'));
      expect(mdns, isA<MdnsInterface>());
    });

    test('clipboardProvider resolves to MacosClipboard (real impl, T-17)',
        () {
      final clipboard = container.read(clipboardProvider);
      expect(clipboard.runtimeType.toString(), contains('MacosClipboard'));
      expect(clipboard, isA<ClipboardInterface>());
    });

    test(
        'notificationProvider resolves to MacosNotification (real impl, T-18)',
        () {
      final notification = container.read(notificationProvider);
      expect(notification.runtimeType.toString(), contains('MacosNotification'));
      expect(notification, isA<NotificationInterface>());
    });

    test('trayProvider resolves to MacosTray (T-19, implements TrayInterface)',
        () {
      final tray = container.read(trayProvider);
      expect(tray.runtimeType.toString(), contains('MacosTray'));
      expect(tray, isA<TrayInterface>());
    });

    test('hotkeyProvider resolves to MacosHotkey (real impl, T-21)', () {
      final hotkey = container.read(hotkeyProvider);
      expect(hotkey.runtimeType.toString(), contains('MacosHotkey'));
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
