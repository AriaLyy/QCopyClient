// T-43: Windows NotifyIcon tray — double-click summon detection.
//
// trayManager itself is not exercised (no native tray in `flutter test`);
// these tests drive the TrayListener hooks directly with an injected clock
// to verify the two-click collapse into a single chat-surface summon.
//
// The hooks driven are the *Down* ones: tray_manager's Windows backend maps
// NotifyIcon's WM_LBUTTONUP/WM_RBUTTONUP to onTrayIconMouseDown /
// onTrayIconRightMouseDown and never emits the `…MouseUp` callbacks.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/windows_tray.dart';
import 'package:qcopy_app/services/tray_controller.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:tray_manager/tray_manager.dart';

class _FakeClock {
  DateTime _now = DateTime(2026, 10, 4, 12);
  DateTime Function() get call => () => _now;
  void advance(int ms) => _now = _now.add(Duration(milliseconds: ms));
}

void main() {
  // rootBundle (the asset-existence regression test) needs the binding.
  TestWidgetsFlutterBinding.ensureInitialized();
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

    test('two left releases within 500ms dispatch exactly one chat summon', () {
      tray.onTrayIconMouseDown();
      clock.advance(200);
      tray.onTrayIconMouseDown();

      expect(actions, [TrayMenuAction.openAssistant]);
    });

    test('two left releases beyond 500ms do not summon', () {
      tray.onTrayIconMouseDown();
      clock.advance(600);
      tray.onTrayIconMouseDown();

      expect(actions, isEmpty);
    });

    test('triple click collapses to a single summon', () {
      tray.onTrayIconMouseDown();
      clock.advance(100);
      tray.onTrayIconMouseDown(); // summon
      clock.advance(100);
      tray.onTrayIconMouseDown(); // starts a new pair, no handler yet

      expect(actions, [TrayMenuAction.openAssistant]);
    });

    test('single click stays inert (reserved Windows flyout)', () {
      tray.onTrayIconMouseDown();
      expect(actions, isEmpty);
    });

    test('the never-emitted …MouseUp hooks stay inert on Windows', () {
      tray.onTrayIconMouseUp();
      clock.advance(100);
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

  group('WindowsTray setMenu dot-colour mapping (native-menu colour fix)', () {
    // The tray menu is a NATIVE Win32 menu (AppendMenuW): disabled items get
    // MF_GRAYED — grey text and, because "●" is a text glyph, a grey dot.
    // The mapping under test: a status item's semantic dotColour resolves to
    // a '#RRGGBB' string in MenuItem.icon (the vendored plugin renders it as
    // an alpha bitmap dot via MIIM_BITMAP), the row stops being greyed, and
    // the "●" glyph leaves the label (the bitmap replaces it).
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

    Future<List<Map<dynamic, dynamic>>> capturedMenuItems() async {
      await Future<void>.delayed(Duration.zero);
      final setCalls =
          methodCalls.where((c) => c.method == 'setContextMenu').toList();
      expect(setCalls, isNotEmpty);
      final menu = setCalls.last.arguments['menu'] as Map<dynamic, dynamic>;
      return (menu['items'] as List).cast<Map<dynamic, dynamic>>().toList();
    }

    Map<dynamic, dynamic>? itemByKey(
      List<Map<dynamic, dynamic>> items,
      String key,
    ) {
      for (final item in items) {
        if (item['key'] == key) return item;
      }
      return null;
    }

    test('status row: dot hex in icon, row un-greyed, glyph stripped',
        () async {
      final tray = WindowsTray(systemBrightness: () => Brightness.dark);
      await tray.setMenu(const [
        TrayMenuItem(
          label: '● Connected',
          action: '__status__',
          enabled: false,
          dotColor: TrayDotColor.online,
        ),
        TrayMenuItem(label: 'Quit', action: 'quit'),
      ]);
      final items = await capturedMenuItems();

      final status = itemByKey(items, '__status__')!;
      expect(status['icon'], '#4ADE80'); // QCopyColors.statusOnlineDark
      expect(status['disabled'], isFalse,
          reason: 'MF_GRAYED would grey the whole row incl. the dot');
      expect(status['label'], 'Connected',
          reason: 'the bitmap dot replaces the glyph — no double dot');
    });

    test('status row hex follows system brightness (light tokens on light)',
        () async {
      final tray = WindowsTray(systemBrightness: () => Brightness.light);
      await tray.setMenu(const [
        TrayMenuItem(
          label: '● Connected',
          action: '__status__',
          enabled: false,
          dotColor: TrayDotColor.online,
        ),
      ]);
      final items = await capturedMenuItems();

      expect(itemByKey(items, '__status__')!['icon'], '#16A34A');
    });

    test('regular items keep label/disabled and carry no icon', () async {
      final tray = WindowsTray(systemBrightness: () => Brightness.dark);
      await tray.setMenu(const [
        TrayMenuItem(label: 'Quit', action: 'quit'),
        TrayMenuItem(label: 'Repair pairing…', action: 'repair', enabled: false),
      ]);
      final items = await capturedMenuItems();

      final quit = itemByKey(items, 'quit')!;
      expect(quit.containsKey('icon'), isFalse);
      expect(quit['disabled'], isFalse);
      expect(quit['label'], 'Quit');

      final repair = itemByKey(items, 'repair')!;
      expect(repair.containsKey('icon'), isFalse);
      expect(repair['disabled'], isTrue);
    });

    test('separators pass through untouched', () async {
      final tray = WindowsTray(systemBrightness: () => Brightness.dark);
      await tray.setMenu(const [
        TrayMenuItem(label: 'Quit', action: 'quit'),
        TrayMenuItem.separator(),
      ]);
      final items = await capturedMenuItems();

      expect(items.last['type'], 'separator');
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

    test('the icon ICOs actually exist as bundled assets (the tray was '
        'invisible when they did not)', () async {
      final assets = <String>{
        WindowsTray.baseIconPath,
        ...WindowsTray.reconnectFrames,
        ...WindowsTray.stateIcons.values,
      };
      expect(assets.length, 11);
      for (final asset in assets) {
        final data = await rootBundle.load(asset);
        final bytes = data.buffer.asUint8List();
        expect(bytes.length, greaterThan(0), reason: asset);
        // ICO magic (reserved 0 + type 1) — LoadImage(LR_LOADFROMFILE) reads
        // .ico/.bmp/.cur only, and a failed load silently registers an
        // INVISIBLE icon (PNG was the original tray-invisible bug).
        expect(bytes.sublist(0, 4), [0x00, 0x00, 0x01, 0x00], reason: asset);
      }
    });

    test('icon extraction writes bundled bytes to a real file (LoadImage '
        'loads from disk, not the asset bundle)', () async {
      final temp = await Directory.systemTemp.createTemp('qcopy_tray_test');
      addTearDown(() => temp.delete(recursive: true));
      final bundle = _BytesAssetBundle({
        WindowsTray.baseIconPath: Uint8List.fromList(
          [0x00, 0x00, 0x01, 0x00, 1, 2, 3],
        ),
      });
      final tray = WindowsTray(
        bundle: bundle,
        resolveBaseDir: () async => temp,
      );

      // Extraction only — init() would touch the tray_manager plugin
      // channel, which has no native side in `flutter test`.
      final extractedPath = await tray.extractIcon(WindowsTray.baseIconPath);
      expect(extractedPath, isNotNull);
      final extracted = File(extractedPath!);
      // Forward slashes are valid on Windows too; only the name must match.
      expect(extracted.path.replaceAll('\\', '/'),
          endsWith('tray/tray_base.ico'));
      expect(await extracted.exists(), isTrue);
      expect(await extracted.readAsBytes(),
          [0x00, 0x00, 0x01, 0x00, 1, 2, 3]);
    });
  });
}

/// Asset bundle double over an in-memory map (no plugin channels involved).
class _BytesAssetBundle extends CachingAssetBundle {
  _BytesAssetBundle(this._data);

  final Map<String, Uint8List> _data;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _data[key];
    if (bytes == null) throw FlutterError('missing asset $key');
    return ByteData.view(bytes.buffer, 0, bytes.length);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      String.fromCharCodes(_data[key]!);
}
