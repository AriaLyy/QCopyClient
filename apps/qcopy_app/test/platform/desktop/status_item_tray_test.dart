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
import 'package:qcopy_sync/qcopy_sync.dart';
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

  group('StatusItemTray setMenu dot-colour mapping (native-menu colour fix)',
      () {
    // macOS NSMenuItems with a plain title cannot colour the "●" glyph, and
    // a disabled item renders grey. Same contract as the Windows adapter:
    // the semantic dotColour resolves to a '#RRGGBB' string in MenuItem.icon
    // (the vendored plugin renders it via attributedTitle), the row stays
    // un-greyed, and the glyph leaves the label.
    final methodCalls = <MethodCall>[];

    setUp(() {
      methodCalls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('tray_manager'),
        (MethodCall call) async {
          methodCalls.add(call);
          return null;
        },
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('tray_manager'), null);
    });

    Future<Map<dynamic, dynamic>?> itemByKey(String key) async {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final setCalls =
          methodCalls.where((c) => c.method == 'setContextMenu').toList();
      expect(setCalls, isNotEmpty);
      final menu = setCalls.last.arguments['menu'] as Map<dynamic, dynamic>;
      final items =
          (menu['items'] as List).cast<Map<dynamic, dynamic>>().toList();
      for (final item in items) {
        if (item['key'] == key) return item;
      }
      return null;
    }

    test('status row: dot hex in icon, row un-greyed, glyph stripped',
        () async {
      final tray =
          StatusItemTray(systemBrightness: () => Brightness.dark);
      await tray.setMenu(const [
        TrayMenuItem(
          label: '● Connected',
          action: '__status__',
          enabled: false,
          dotColor: TrayDotColor.online,
        ),
        TrayMenuItem(label: 'Quit', action: 'quit'),
      ]);

      final status = await itemByKey('__status__');
      expect(status!['icon'], '#4ADE80');
      expect(status['disabled'], isFalse);
      expect(status['label'], 'Connected');
    });

    test('status row hex follows system brightness (light tokens on light)',
        () async {
      final tray =
          StatusItemTray(systemBrightness: () => Brightness.light);
      await tray.setMenu(const [
        TrayMenuItem(
          label: '● Disconnected',
          action: '__status__',
          enabled: false,
          dotColor: TrayDotColor.offline,
        ),
      ]);

      expect((await itemByKey('__status__'))!['icon'], '#EF4444');
    });

    test('regular items keep label and carry no icon', () async {
      final tray = StatusItemTray(systemBrightness: () => Brightness.dark);
      await tray.setMenu(const [
        TrayMenuItem(label: 'Quit', action: 'quit'),
      ]);

      final quit = await itemByKey('quit');
      expect(quit!.containsKey('icon'), isFalse);
      expect(quit['label'], 'Quit');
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
