// T-10 review follow-up (PR #196): lifecycle of the production WindowControl
// binding — the one-shot maximized sync at construction, event tracking, and
// listener detachment on dispose. The widget tests bind recording fakes (DIP,
// no method channels); these exercise the real WindowManagerControl over a
// mocked window_manager channel.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/shell/window_control.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('window_manager');

  // The channel uses the default StandardMethodCodec — the event message
  // must be encoded with it or the dispatch fails as "Message corrupted".
  const eventCodec = StandardMethodCodec();

  void mockMaximizedCall(bool? maximized) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isMaximized') return maximized;
      return null;
    });
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  // The plugin delivers state events as `onEvent` calls with an eventName
  // (window_manager's singleton registers its handler at construction, so
  // the dispatch reaches our listener without extra setup).
  Future<void> pushWindowEvent(WidgetTester tester, String eventName) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel.name,
      eventCodec.encodeMethodCall(
        MethodCall('onEvent', {'eventName': eventName}),
      ),
      (data) {},
    );
    await tester.pump();
  }

  testWidgets('constructor syncs the real maximized state once',
      (tester) async {
    mockMaximizedCall(true);
    final control = WindowManagerControl();
    addTearDown(control.dispose);

    await tester.pump(); // flush the one-shot sync future

    expect(
      control.maximized.value,
      isTrue,
      reason: 'a window booting maximized must show the restore affordance '
          'from first paint, not after the first state change',
    );
  });

  testWidgets('window events keep tracking the maximized state',
      (tester) async {
    mockMaximizedCall(false);
    final control = WindowManagerControl();
    addTearDown(control.dispose);
    await tester.pump();

    await pushWindowEvent(tester, 'maximize');
    expect(control.maximized.value, isTrue);

    await pushWindowEvent(tester, 'unmaximize');
    expect(control.maximized.value, isFalse);
  });

  testWidgets('dispose detaches the listener — events stop landing',
      (tester) async {
    mockMaximizedCall(false);
    final control = WindowManagerControl();
    await tester.pump();
    control.dispose();

    await pushWindowEvent(tester, 'maximize');

    expect(
      control.maximized.value,
      isFalse,
      reason: 'after dispose the listener must be gone — re-created provider '
          'instances (tests / hot reload) must not accumulate listeners',
    );
  });

  testWidgets('a missing window binding degrades to unmaximized (no throw)',
      (tester) async {
    // No mock: invokeMethod raises MissingPluginException — the constructor
    // must swallow it and keep the false default (headless hosts).
    final control = WindowManagerControl();
    addTearDown(control.dispose);
    await tester.pump();

    expect(control.maximized.value, isFalse);
    expect(tester.takeException(), isNull);
  });
}
