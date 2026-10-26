// macOS NSStatusItem tray — the click-to-summon contract.
//
// tray_manager's macOS backend only STORES the context menu on
// `setContextMenu`; AppKit shows it for the duration of an explicit
// `popUpContextMenu` call (and detaches it on menuDidClose). The TrayIcon
// view also intercepts the status button's mouse events, so a click that
// never calls popUpContextMenu is a DEAD click — which is exactly how the
// macOS tray shipped: the ✕-hidden window had no tray way back.
//
// These tests drive the TrayListener hooks directly and assert the channel
// call lands, so the summon cannot silently regress again.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/status_item_tray.dart';
import 'package:qcopy_app/services/tray_controller.dart';
import 'package:tray_manager/tray_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <String>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('tray_manager'),
      (MethodCall call) async {
        calls.add(call.method);
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('tray_manager'), null);
  });

  /// Lets the fire-and-forget channel call reach the mock handler.
  Future<void> settled() =>
      Future<void>.delayed(const Duration(milliseconds: 1));

  group('StatusItemTray summon (macOS close-to-tray recovery)', () {
    test('the left click pops the context menu', () async {
      final tray = StatusItemTray();
      tray.onTrayIconMouseUp();
      await settled();

      expect(calls, contains('popUpContextMenu'),
          reason: 'without this the macOS tray icon is inert and a '
              '✕-hidden window cannot be summoned back');
    });

    test('the right click pops it too (menu-bar convention)', () async {
      final tray = StatusItemTray();
      tray.onTrayIconRightMouseUp();
      await settled();

      expect(calls, contains('popUpContextMenu'));
    });

    test('the press hooks stay inert — popping under a held button is '
        'dismissed by its own release', () async {
      final tray = StatusItemTray();
      tray.onTrayIconMouseDown();
      tray.onTrayIconRightMouseDown();
      await settled();

      expect(calls, isEmpty);
    });
  });

  group('StatusItemTray menu bridge', () {
    test('menu item clicks route through the action handler', () {
      final tray = StatusItemTray();
      final actions = <String>[];
      tray.setMenuActionHandler(actions.add);

      tray.onTrayMenuItemClick(MenuItem(key: TrayMenuAction.openAssistant));
      tray.onTrayMenuItemClick(MenuItem(key: '__status__'));
      tray.onTrayMenuItemClick(MenuItem(label: 'no key'));

      expect(actions, [TrayMenuAction.openAssistant]);
    });
  });
}
