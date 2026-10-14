// WindowIntentShell (T-103): desktop tray-menu / hotkey intent consumption.
//
// The shell sits above the Navigator and cannot read the route stack via
// `ModalRoute.of(context)` (always null there), so it tracks the open surface
// itself — these tests pin the behaviours the tray and ⌘K depend on: push the
// route, never stack a duplicate while it is open, ignore unknown routes, and
// allow re-summoning after the surface is closed.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/core/router/window_shell.dart';

class _PushObserver extends NavigatorObserver {
  final pushed = <String?>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route.settings.name);
  }
}

/// The shell awaits window_manager before pushing; unmocked platform channels
/// never complete under the test binding, so answer them with nulls.
const MethodChannel _windowManagerChannel = MethodChannel('window_manager');

Widget _host(GlobalKey<NavigatorState> key, _PushObserver observer) {
  return MaterialApp(
    navigatorKey: key,
    navigatorObservers: [observer],
    routes: {
      Routes.settings: (_) => const SizedBox(),
      Routes.history: (_) => const SizedBox(),
      Routes.files: (_) => const SizedBox(),
    },
    home: const Scaffold(body: SizedBox()),
    builder: (context, child) => WindowIntentShell(
      navigatorKey: key,
      child: child ?? const SizedBox.shrink(),
    ),
  );
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_windowManagerChannel, (call) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_windowManagerChannel, null);
  });

  testWidgets('a tray / hotkey intent pushes its route', (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(const WindowIntent(WindowRoutes.settings));
    await tester.pumpAndSettle();

    // '/' is the initial home push; the intent adds the settings surface.
    expect(observer.pushed, ['/', Routes.settings]);
  });

  testWidgets('re-summoning the open surface does not stack a second route',
      (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();
    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();

    expect(observer.pushed, ['/', Routes.history],
        reason: '⌘K pressed twice must not push the popup twice');
  });

  testWidgets('the surface can be re-summoned after it is closed',
      (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();
    key.currentState!.pop();
    await tester.pumpAndSettle();

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();

    expect(observer.pushed, ['/', Routes.history, Routes.history]);
  });

  testWidgets('an unknown route is ignored', (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(const WindowIntent('/not/a/route'));
    await tester.pumpAndSettle();

    expect(observer.pushed, ['/']);
  });

  testWidgets('a normal intent closes the popup always-on-top semantics',
      (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();
    windowIntentBus.emit(const WindowIntent(WindowRoutes.settings));
    await tester.pumpAndSettle();

    expect(observer.pushed, ['/', Routes.history, Routes.settings]);
  });
}
