// T-43: Windows NotifyIcon tray — double-click summon detection.
//
// trayManager itself is not exercised (no native tray in `flutter test`);
// these tests drive the TrayListener hooks directly with an injected clock
// to verify the two-click collapse into a single `open_popup` dispatch.
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/platform/windows_tray.dart';
import 'package:qcopy_desktop/services/tray_controller.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:tray_manager/tray_manager.dart';

class _FakeClock {
  DateTime _now = DateTime(2026, 10, 4, 12);
  DateTime Function() get call => () => _now;
  void advance(int ms) => _now = _now.add(Duration(milliseconds: ms));
}

void main() {
  group('WindowsTray double-click summon (AC-T43-1)', () {
    late WindowsTray tray;
    late _FakeClock clock;
    late List<String> actions;

    setUp(() {
      clock = _FakeClock();
      tray = WindowsTray(doubleClickWindow: const Duration(milliseconds: 500), clock: clock.call);
      actions = [];
      tray.setMenuActionHandler(actions.add);
    });

    test('two left-ups within 500ms dispatch exactly one open_popup', () {
      tray.onTrayIconMouseUp();
      clock.advance(200);
      tray.onTrayIconMouseUp();

      expect(actions, [TrayMenuAction.openPopup]);
    });

    test('two left-ups beyond 500ms do not summon', () {
      tray.onTrayIconMouseUp();
      clock.advance(600);
      tray.onTrayIconMouseUp();

      expect(actions, isEmpty);
    });

    test('triple click collapses to a single summon', () {
      tray.onTrayIconMouseUp();
      clock.advance(100);
      tray.onTrayIconMouseUp(); // summon
      clock.advance(100);
      tray.onTrayIconMouseUp(); // starts a new pair, no handler yet

      expect(actions, [TrayMenuAction.openPopup]);
    });

    test('single click stays inert (reserved Windows flyout)', () {
      tray.onTrayIconMouseUp();
      expect(actions, isEmpty);
    });
  });

  group('WindowsTray menu bridge (AC-T43-2)', () {
    test('menu item clicks route through the same action handler', () {
      final tray = WindowsTray();
      final actions = <String>[];
      tray.setMenuActionHandler(actions.add);

      tray.onTrayMenuItemClick(MenuItem(key: TrayMenuAction.quit));
      tray.onTrayMenuItemClick(MenuItem(key: '__status__'));

      expect(actions, [TrayMenuAction.quit]);
    });
  });

  group('WindowsTray state icon table (AC-T43-3)', () {
    test('covers all five TrayStates with win/ asset paths', () {
      for (final state in TrayState.values) {
        final path = WindowsTray.stateIcons[state];
        expect(path, isNotNull, reason: '$state missing icon');
        expect(path!.startsWith('assets/icons/win/'), isTrue);
      }
      expect(WindowsTray.reconnectFrames.length, 6);
    });
  });
}
