// T-19 RED: TrayController tests. Tech spec §8 T-19 / UI §4 / AC-T19-1..4.
//
// Seam under test: TrayController — translates a [ConnectionStatus] stream
// into [TrayInterface] calls (status dot, tooltip, context menu) and routes
// context-menu actions + KICKED handling.
//
// The tray adapter is faked; the status stream is a controlled
// StreamController. No platform code runs here.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/tray_controller.dart';
import 'package:qcopy_app/services/tray_l10n.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  late FakeTray tray;
  late StreamController<ConnectionStatus> status;
  late List<String> toasts;
  late List<String> navigations;
  late List<String> actions;
  late TrayController controller;

  setUp(() {
    tray = FakeTray();
    status = StreamController<ConnectionStatus>.broadcast();
    toasts = [];
    navigations = [];
    actions = [];
    controller = TrayController(
      tray: tray,
      statusStream: status.stream,
      l10n: TrayL10n.fixtures(),
      onOpenPopup: () async => actions.add('openPopup'),
      onOpenFiles: () async => actions.add('openFiles'),
      onOpenAssistant: () async {},
      onOpenSettings: () async => actions.add('openSettings'),
      onRepairPairing: () async => actions.add('repairPairing'),
      onQuit: () async => actions.add('quit'),
      onShowToast: (message) async => toasts.add(message),
      onNavigateToPairing: () async => navigations.add('pairing'),
    );
  });

  tearDown(() async {
    await controller.stop();
    await status.close();
  });

  // Helper: pump pending microtasks so async tray calls settle.
  Future<void> pump() => Future<void>.delayed(Duration.zero);

  group('AC-T19-1: status dot maps to tray state', () {
    test('online status sets the green/online dot', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();

      // start() renders an initial offline first; the online event wins.
      expect(tray.states.last, TrayState.online);
    });

    test('reconnecting status sets the yellow/reconnecting dot', () async {
      await controller.start();
      status.add(const ConnectionStatus(
        state: ConnectionState.reconnecting,
        reconnectAttempt: 1,
        secondsToNextRetry: 3,
      ));
      await pump();

      expect(tray.states.last, TrayState.reconnecting);
    });

    test('offline status sets the red/offline dot', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await pump();

      expect(tray.states.last, TrayState.offline);
    });

    test('default status before any event is offline', () async {
      await controller.start();
      await pump();

      // The tray initialises to offline before the first status arrives.
      expect(tray.states, contains(TrayState.offline));
    });
  });

  group('AC-T19-3: tooltip reflects status + reconnect progress', () {
    test('online tooltip is the plain connected string', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();

      expect(tray.tooltips.last, 'QCopy — Connected');
    });

    test('reconnecting tooltip includes attempt + countdown', () async {
      await controller.start();
      status.add(const ConnectionStatus(
        state: ConnectionState.reconnecting,
        reconnectAttempt: 2,
        secondsToNextRetry: 4,
      ));
      await pump();

      expect(
        tray.tooltips.last,
        'QCopy — Reconnecting… (attempt 2, retry in 4s)',
      );
    });

    test('reconnecting tooltip without countdown shows attempt only', () async {
      await controller.start();
      status.add(const ConnectionStatus(
        state: ConnectionState.reconnecting,
        reconnectAttempt: 1,
      ));
      await pump();

      expect(
        tray.tooltips.last,
        'QCopy — Reconnecting… (attempt 1)',
      );
    });

    test('offline tooltip mentions offline sync', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await pump();

      expect(
        tray.tooltips.last,
        'QCopy — Disconnected · offline changes will sync after reconnect',
      );
    });
  });

  group('AC-T19-2: context-menu items', () {
    test('online menu has open-popup / pause / settings / repair / quit', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();

      final labels = tray.lastMenuLabels;
      expect(labels, contains('Open history popup'));
      expect(labels, contains('Files'));
      expect(labels, contains('Pause sync'));
      expect(labels, contains('Settings…'));
      expect(labels, contains('Repair pairing…'));
      expect(labels, contains('Quit QCopy'));
      // Read-only connected status row.
      expect(labels, contains('● Connected'));
    });

    test('offline menu shows disconnected status row', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await pump();

      expect(tray.lastMenuLabels, contains('● Disconnected'));
    });

    test('menu contains separators between groups', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();

      final menu = tray.lastMenu!;
      final separatorCount = menu.where((i) => i.isSeparator).length;
      expect(separatorCount, greaterThanOrEqualTo(3));
    });

    test('paused menu swaps pause for resume and shows paused status', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();
      await controller.togglePause();
      await pump();

      final labels = tray.lastMenuLabels;
      expect(labels, contains('Resume sync'));
      expect(labels, isNot(contains('Pause sync')));
      expect(labels, contains('● Paused'));
    });
  });

  group('AC-T19-4: KICKED → red dot + toast + navigate to pairing', () {
    test('needsPairing shows offline/red dot, toast, and navigates', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();
      tray.clear();

      status.add(const ConnectionStatus(state: ConnectionState.needsPairing));
      await pump();

      // Brief red/offline dot per UI §4.3.
      expect(tray.states, contains(TrayState.offline));
      expect(toasts, ['This device was blacklisted or removed']);
      expect(navigations, ['pairing']);
    });
  });

  group('pause toggle (AC-T19-1 paused state)', () {
    test('togglePause sets paused dot + paused tooltip', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();

      await controller.togglePause();
      await pump();

      expect(controller.isPaused, isTrue);
      expect(tray.states, contains(TrayState.paused));
      expect(tray.tooltips.last, 'QCopy — Sync paused');
    });

    test('resuming returns to the live connection state', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();
      await controller.togglePause();
      await pump();

      tray.clear();
      await controller.togglePause();
      await pump();

      expect(controller.isPaused, isFalse);
      expect(tray.states, contains(TrayState.online));
    });

    test('while paused, a new online status does not override the paused dot',
        () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await pump();
      await controller.togglePause();
      await pump();
      tray.clear();

      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();

      expect(tray.states, [TrayState.paused]);
    });
  });

  group('status row dot colour (native-menu colour fix)', () {
    // The tray context menu's status row must carry a semantic dot colour so
    // native adapters can render the "●" glyph in state colour instead of the
    // system disabled-grey (the dot is plain menu text in a MF_GRAYED row).
    TrayMenuItem? statusItem(List<TrayMenuItem> menu) =>
        menu.where((i) => i.action == '__status__').single;

    test('online status row carries the online dot colour', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();

      expect(statusItem(tray.lastMenu!)!.dotColor, TrayDotColor.online);
    });

    test('reconnecting status row carries the reconnecting dot colour',
        () async {
      await controller.start();
      status.add(const ConnectionStatus(
        state: ConnectionState.reconnecting,
        reconnectAttempt: 1,
        secondsToNextRetry: 3,
      ));
      await pump();

      expect(
        statusItem(tray.lastMenu!)!.dotColor,
        TrayDotColor.reconnecting,
      );
    });

    test('offline status row carries the offline dot colour', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await pump();

      expect(statusItem(tray.lastMenu!)!.dotColor, TrayDotColor.offline);
    });

    test('paused status row maps to the offline (red) dot colour', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();
      await controller.togglePause();
      await pump();

      expect(statusItem(tray.lastMenu!)!.dotColor, TrayDotColor.offline);
    });

    test('kicked flow renders the offline (red) dot colour', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();
      tray.clear();

      status.add(const ConnectionStatus(state: ConnectionState.needsPairing));
      await pump();

      expect(statusItem(tray.lastMenu!)!.dotColor, TrayDotColor.offline);
    });

    test('regular menu items carry no dot colour', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();

      final others =
          tray.lastMenu!.where((i) => i.action != '__status__').toList();
      expect(others, isNotEmpty);
      for (final item in others) {
        expect(item.dotColor, isNull, reason: 'item: ${item.label}');
      }
    });

    test('status row keeps its "●" label glyph as bitmap fallback', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();

      // The glyph stays in the label: adapters strip it only when the native
      // dot rendering is active, so an un-patched native side degrades to the
      // current text look instead of losing the dot.
      expect(statusItem(tray.lastMenu!)!.label, '● Connected');
    });
  });

  group('menu action routing', () {
    test('open_popup invokes the open-popup callback', () async {
      await controller.start();
      await controller.handleMenuAction(TrayMenuAction.openPopup);
      expect(actions, ['openPopup']);
    });

    test('open_files invokes the open-files callback', () async {
      await controller.start();
      await controller.handleMenuAction(TrayMenuAction.openFiles);
      expect(actions, ['openFiles']);
    });

    test('open_settings invokes the settings callback', () async {
      await controller.start();
      await controller.handleMenuAction(TrayMenuAction.openSettings);
      expect(actions, ['openSettings']);
    });

    test('repair_pairing invokes the repair callback', () async {
      await controller.start();
      await controller.handleMenuAction(TrayMenuAction.repairPairing);
      expect(actions, ['repairPairing']);
    });

    test('quit invokes the quit callback', () async {
      await controller.start();
      await controller.handleMenuAction(TrayMenuAction.quit);
      expect(actions, ['quit']);
    });

    test('toggle_pause toggles the paused state', () async {
      await controller.start();
      await controller.handleMenuAction(TrayMenuAction.togglePause);
      expect(controller.isPaused, isTrue);
      await controller.handleMenuAction(TrayMenuAction.togglePause);
      expect(controller.isPaused, isFalse);
    });

    test('unknown action is ignored without throwing', () async {
      await controller.start();
      await controller.handleMenuAction('bogus');
      expect(actions, isEmpty);
    });
  });

  group('lifecycle', () {
    test('start subscribes; stop cancels the subscription', () async {
      await controller.start();
      status.add(const ConnectionStatus(state: ConnectionState.online));
      await pump();
      final countBefore = tray.states.length;

      await controller.stop();
      // Events after stop must not reach the tray.
      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await pump();

      expect(tray.states.length, countBefore);
    });

    test('menu-action handler is registered with the tray on start', () async {
      await controller.start();
      expect(tray.menuHandlerRegistered, isTrue);
    });
  });
}

/// Records every [TrayInterface] call for assertion.
class FakeTray implements TrayInterface {
  final List<TrayState> states = [];
  final List<String> tooltips = [];
  final List<List<TrayMenuItem>> menus = [];
  void Function(String action)? handler;
  bool menuHandlerRegistered = false;

  void clear() {
    states.clear();
    tooltips.clear();
    menus.clear();
  }

  List<String>? get lastMenuLabels =>
      menus.isEmpty ? null : menus.last.map((i) => i.label).toList();

  List<TrayMenuItem>? get lastMenu => menus.isEmpty ? null : menus.last;

  @override
  Future<void> init() async {}

  @override
  Future<void> setState(TrayState state) async {
    states.add(state);
  }

  @override
  Future<void> setTooltip(String tooltip) async {
    tooltips.add(tooltip);
  }

  @override
  Future<void> setMenu(List<TrayMenuItem> items) async {
    menus.add(List.unmodifiable(items));
  }

  @override
  void setMenuActionHandler(void Function(String action)? handler) {
    menuHandlerRegistered = true;
    this.handler = handler;
  }

  @override
  Future<void> dispose() async {}
}
