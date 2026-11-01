// DockIcon — the tray-resident seam flips the macOS activation policy.
//
// The channel is the contract: `setVisible {visible}` reaches the native arm
// on macOS, and a disabled seam (other hosts) never touches the channel.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/dock_icon.dart';

const MethodChannel _dockChannel = MethodChannel('com.qcopy.desktop/dock');

void main() {
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_dockChannel, null);
  });

  testWidgets('setVisible forwards to the native arm', (tester) async {
    final calls = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_dockChannel, (call) async {
      if (call.method == 'setVisible') {
        calls.add(call.arguments['visible'] as bool);
      }
      return true;
    });

    // Pin the seam ON: the production default follows the host (macOS only),
    // and this contract is about the channel round-trip.
    final dock = DockIcon(enabled: true);
    await dock.setVisible(false);
    await dock.setVisible(true);

    expect(calls, [false, true],
        reason: 'hidden windows → no Dock icon; a real reveal → back');
  });

  testWidgets('a disabled seam is a no-op (non-macOS hosts)', (tester) async {
    var called = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_dockChannel, (call) async {
      called++;
      return true;
    });

    final dock = DockIcon(enabled: false);
    await dock.setVisible(false);

    expect(called, 0);
    expect(dock.enabled, isFalse);
  });
}
