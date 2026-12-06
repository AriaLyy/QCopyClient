// T-16 AC-T16-1: ProviderScope overrides inject macOS platform impl.
//
import 'dart:io';
// Verifies that the production DI wiring resolves each platform-interface
// provider to its macOS implementation (or stub placeholder for B6 tasks).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/core/di/desktop_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart'
    show secureStorageBackendProvider, keystoreProvider;
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/platform/discovery/lan_mdns.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:qcopy_app/platform/desktop/macos_autostart.dart';
import 'package:qcopy_app/services/broadcast_handler.dart';
import 'package:qcopy_app/services/popup_hotkey.dart';
import 'package:qcopy_app/services/search_hotkey.dart';
import 'package:qcopy_app/services/tray_controller.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('platform_providers DI resolution (AC-T16-1)', () {
    late ProviderContainer container;

    setUp(() {
      // Production overrides minus the real secret store (platform
      // channels are unavailable in unit tests). We override only the
      // backend seam; the keystoreProvider itself still creates a
      // SecureKeystore, proving the wiring is correct.
      container = ProviderContainer(
        overrides: [
          secureStorageBackendProvider
              .overrideWithValue(_InMemorySecretStore()),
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

    test('mdnsProvider resolves to LanMdns over the system Bonjour backend',
        () {
      final mdns = container.read(mdnsProvider);
      expect(mdns, isA<LanMdns>());
      expect((mdns as LanMdns).backendIds, ['bonsoir']);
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

  group('shortcut controller providers (设置 → 快捷键)', () {
    // 2026-12: the startup arm takes both controllers with a one-shot
    // `ref.read` on providers nothing listens to — the exact shape that
    // stranded the tray while it was a FutureProvider. They must stay
    // synchronous: the read hands back a built controller or throws, never a
    // future a dropped rebuild could leave pending forever.
    test('both controllers resolve synchronously on an unlistened provider',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final Object popup = container.read(popupHotkeyControllerProvider);
      final Object search = container.read(searchHotkeyControllerProvider);

      expect(popup, isA<PopupHotkeyController>());
      expect(search, isA<SearchHotkeyController>());
    });
  });

  group('desktopBroadcastHandlerProvider (desktop inbound receipts, #19)', () {
    test('composes BroadcastHandler from the desktop arms; arming is left to '
        'the startup applier', () {
      final container = ProviderContainer(overrides: [
        broadcastIncomingProvider
            .overrideWithValue(const Stream<MessageEnvelope>.empty()),
        clipboardProvider.overrideWithValue(_RecordingClipboard()),
        notificationProvider.overrideWithValue(_FakeNotification()),
      ]);
      addTearDown(container.dispose);

      final handler = container.read(desktopBroadcastHandlerProvider);
      expect(handler, isA<BroadcastHandler>());
      expect(handler.isRunning, isFalse,
          reason: 'the wiring constructs only; StartupApplier starts it');
    });
  });

  group('trayControllerProvider surface intents (desktop shell)', () {
    // 2026-12 用户报告「快捷键不生效」: the startup arm took the controller
    // with a one-shot `ref.read(trayControllerProvider.future)` on a provider
    // nobody listens to. Riverpod 2.6.1 cancels an in-flight build the moment
    // the provider or a dependency is invalidated and DEFERS the rebuild to
    // the scheduler — which only rebuilds providers that have listeners. With
    // none, the rebuild is dropped and the handed-out future never completes
    // and never errors. A synchronous read has nothing to strand.
    test('exposes the controller synchronously — no future a dropped rebuild '
        'could strand', () {
      final container = ProviderContainer(overrides: [
        trayProvider.overrideWithValue(_RecordingTray()),
      ]);
      addTearDown(container.dispose);

      final Object exposed = container.read(trayControllerProvider);

      expect(exposed, isA<TrayController>(),
          reason: 'reading the controller must not hand back a pending '
              'AsyncValue on a provider no one listens to');
    });

    test('the "files" menu entry publishes the /files window intent on the '
        'shared bus as a NORMAL window', () async {
      final container = ProviderContainer(overrides: [
        trayProvider.overrideWithValue(_RecordingTray()),
      ]);
      addTearDown(container.dispose);

      final controller = container.read(trayControllerProvider);
      final intents = <WindowIntent>[];
      final sub = windowIntentBus.stream.listen(intents.add);
      addTearDown(sub.cancel);

      await controller.handleMenuAction(TrayMenuAction.openFiles);
      await Future<void>.delayed(Duration.zero);

      expect(intents, hasLength(1));
      expect(intents.single.route, WindowRoutes.files);
      expect(intents.single.kind, WindowKind.normal,
          reason: 'files is a workspace window (like settings), not a popup');
    });
  });
}

/// TrayInterface double: the controller only registers a handler + renders
/// states/menus; the platform channels are never touched here.
class _RecordingTray implements TrayInterface {
  @override
  Future<void> init() async {}

  @override
  Future<void> setState(TrayState state) async {}

  @override
  Future<void> setTooltip(String tooltip) async {}

  @override
  Future<void> setMenu(List<TrayMenuItem> items) async {}

  @override
  void setMenuActionHandler(void Function(String action)? handler) {}

  @override
  Future<void> dispose() async {}
}

/// ClipboardInterface double for the handler-wiring test (no platform).
class _RecordingClipboard implements ClipboardInterface {
  final List<String> writes = [];

  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();

  @override
  void writeText(String text) => writes.add(text);

  @override
  Stream<int> get changeCount => const Stream<int>.empty();
}

/// NotificationInterface double for the handler-wiring test (no platform).
class _FakeNotification implements NotificationInterface {
  final List<Map<String, Object?>> calls = [];

  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    calls.add({'title': title, 'body': body, 'storageKey': storageKey});
  }

  @override
  Future<void> cancelAll() async {}
}

/// In-memory KeychainBackend double for unit tests (no platform channels).
class _InMemorySecretStore implements SecureStorageBackend {
  final Map<String, String> _store = {};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async => _store[key] = value;

  @override
  Future<void> delete(String key) async => _store.remove(key);
}
