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
