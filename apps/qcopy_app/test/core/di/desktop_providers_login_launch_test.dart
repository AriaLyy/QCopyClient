// 登录项静默启动 (2026-12 用户报告「开机启动时弹出窗口」) — KICKED wiring.
//
// `onNavigateToPairing` is raised by the app on its own (status stream →
// needsPairing), not by a user gesture. The intent it publishes has to say so
// (`automatic: true`), or the shell treats it as a summon and puts the
// pairing window on screen during a silent login start. The tray's own
// 「重新配对」 menu item IS a user gesture and must stay a summon.
//
// Separate from desktop_providers_test.dart on purpose: this file owns its
// doubles and stays independent of the suite over there.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/desktop_providers.dart';
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/services/tray_controller.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Lets the controller's await chain and the broadcast delivery drain.
Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  group('trayControllerProvider: KICKED is an automatic intent', () {
    late ProviderContainer container;
    late _RecordingTray tray;
    late StreamController<ConnectionStatus> status;
    late List<WindowIntent> intents;
    late StreamSubscription<WindowIntent> sub;

    setUp(() {
      tray = _RecordingTray();
      status = StreamController<ConnectionStatus>.broadcast();
      container = ProviderContainer(overrides: [
        trayProvider.overrideWithValue(tray),
        notificationProvider.overrideWithValue(_FakeNotification()),
        connectionStatusStreamProvider.overrideWith((ref) => status.stream),
      ]);
      intents = <WindowIntent>[];
      sub = windowIntentBus.stream.listen(intents.add);
    });

    tearDown(() async {
      await sub.cancel();
      container.dispose();
      await status.close();
    });

    test('the KICKED navigation publishes an AUTOMATIC pairing-guide intent',
        () async {
      final controller = container.read(trayControllerProvider);
      await controller.start();

      status.add(const ConnectionStatus(state: ConnectionState.needsPairing));
      await _pump();

      expect(intents, hasLength(1));
      expect(intents.single.route, WindowRoutes.pairingGuide);
      expect(intents.single.automatic, isTrue,
          reason: 'the app raised it — the shell must be able to keep the '
              'window hidden on a silent login start');
    });

    test('the tray 「重新配对」 item is a user summon (not automatic)', () async {
      final controller = container.read(trayControllerProvider);
      await controller.start();

      await controller.handleMenuAction(TrayMenuAction.repairPairing);
      await _pump();

      expect(intents.single.route, WindowRoutes.pairingGuide);
      expect(intents.single.automatic, isFalse,
          reason: 'same route, opposite origin: a click must reveal');
    });

    test('the other tray entries stay user summons', () async {
      final controller = container.read(trayControllerProvider);
      await controller.start();

      for (final action in [
        TrayMenuAction.openFiles,
        TrayMenuAction.openAssistant,
        TrayMenuAction.openSettings,
      ]) {
        await controller.handleMenuAction(action);
      }
      await _pump();

      expect(intents.map((intent) => intent.route), [
        WindowRoutes.files,
        WindowRoutes.assistant,
        WindowRoutes.settings,
      ]);
      expect(intents.every((intent) => !intent.automatic), isTrue);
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

/// NotificationInterface double: the KICKED toast must not reach a platform.
class _FakeNotification implements NotificationInterface {
  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  }) async {}

  @override
  Future<void> cancelAll() async {}
}
