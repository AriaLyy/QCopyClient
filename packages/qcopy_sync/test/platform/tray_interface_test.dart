// Tray menu status-row dot colour (RED gate for the native-menu colour fix).
//
// The tray context menu's status row ("● Connected") renders as a coloured
// dot + label. qcopy_sync stays host-framework-free, so the item carries a
// SEMANTIC colour (TrayDotColor); concrete adapters resolve it against their
// platform palette (the hex tokens live app-side, mirroring QCopyColors
// status*).
import 'package:test/test.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('TrayDotColor', () {
    test('exposes the three semantic status colours', () {
      expect(TrayDotColor.values, containsAll(<TrayDotColor>[
        TrayDotColor.online,
        TrayDotColor.reconnecting,
        TrayDotColor.offline,
      ]));
    });
  });

  group('TrayMenuItem.dotColor', () {
    test('regular items default to no dot colour', () {
      const item = TrayMenuItem(label: 'Quit', action: 'quit');
      expect(item.dotColor, isNull);
    });

    test('a status item carries its semantic dot colour', () {
      const item = TrayMenuItem(
        label: '● Connected',
        action: '__status__',
        enabled: false,
        dotColor: TrayDotColor.online,
      );
      expect(item.dotColor, TrayDotColor.online);
    });

    test('separators carry no dot colour', () {
      const item = TrayMenuItem.separator();
      expect(item.dotColor, isNull);
    });
  });
}
