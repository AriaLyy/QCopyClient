// WindowIntentShell (T-103): desktop tray-menu / hotkey intent consumption.
//
// The shell sits above the Navigator and cannot read the route stack via
// `ModalRoute.of(context)` (always null there), so the app injects its route
// observer as the 「现在最上面是哪条路由」 probe — these tests pin the behaviours
// the tray and ⌘K depend on: push the route, never stack a duplicate while it
// is open, re-push after the route is popped OR removed underneath the shell,
// and ignore unknown routes.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/router/app.dart' show dismissHistorySurface;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/core/router/window_shell.dart';

class _PushObserver extends NavigatorObserver {
  final pushed = <String?>[];
  final _stack = <Route<dynamic>>[];

  /// Mirrors `ShellRouteTracker.topRouteName` (what the app injects).
  String? get topName => _stack.isEmpty ? null : _stack.last.settings.name;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route.settings.name);
    _stack.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stack.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stack.remove(route);
}

/// The shell awaits window_manager before pushing; unmocked platform channels
/// never complete under the test binding, so answer them with nulls.
const MethodChannel _windowManagerChannel = MethodChannel('window_manager');
const MethodChannel _dockChannel = MethodChannel('com.qcopy.desktop/dock');
const MethodChannel _stripChannel = MethodChannel('com.qcopy.desktop/strip');
const MethodChannel _autoPasteChannel =
    MethodChannel('com.qcopy.desktop/auto_paste');
const MethodChannel _screenRetrieverChannel =
    MethodChannel('dev.leanflutter.plugins/screen_retriever');

void _mockChannels() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    ..setMockMethodCallHandler(_windowManagerChannel, (call) async {
      // getBounds must answer a real frame, or stageBottomStrip's snapshot
      // throws and the session never stages (the flash fix needs it staged).
      if (call.method == 'getBounds') {
        return <String, double>{
          'x': 0, 'y': 0, 'width': 100, 'height': 100,
        };
      }
      // StripWindow's non-macOS fallback asks isVisible first; a null answer
      // trips its `FutureOr<bool>` cast and staging never stages (the test
      // host is not macOS, so the native strip channel above is not used).
      if (call.method == 'isVisible') return true;
      return null;
    })
    ..setMockMethodCallHandler(_dockChannel, (call) async => null)
    ..setMockMethodCallHandler(_stripChannel, (call) async {
      if (call.method == 'hideAndSnapshot') {
        return <String, bool>{'wasVisible': false};
      }
      return null;
    })
    // Unmocked channels NEVER complete under the test binding — an awaited
    // saveFrontmost would hang the whole test.
    ..setMockMethodCallHandler(_autoPasteChannel, (call) async => null)
    // stageBottomStrip reads the work area to compute the strip frame.
    ..setMockMethodCallHandler(_screenRetrieverChannel, (call) async {
      if (call.method == 'getPrimaryDisplay') {
        return <String, dynamic>{
          'id': 'main',
          'size': <String, double>{'width': 1920, 'height': 1080},
          'visiblePosition': <String, double>{'dx': 0, 'dy': 0},
          'visibleSize': <String, double>{'width': 1920, 'height': 1040},
          'scaleFactor': 1.0,
        };
      }
      return null;
    });
}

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
      topRouteName: () => observer.topName,
      child: child ?? const SizedBox.shrink(),
    ),
  );
}

void main() {
  setUp(() {
    _mockChannels();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(_windowManagerChannel, null)
      ..setMockMethodCallHandler(_dockChannel, null)
      ..setMockMethodCallHandler(_stripChannel, null)
      ..setMockMethodCallHandler(_autoPasteChannel, null)
      ..setMockMethodCallHandler(_screenRetrieverChannel, null);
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

  testWidgets('a route REMOVED under the shell (rail navigation) still lets '
      'the next ⌘K push the panel', (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();
    // The rail switches with pushNamedAndRemoveUntil: the popup route is
    // REMOVED, not popped, so its pushNamed future never completes. A shell
    // that remembered 「history 还开着」 would then only re-frame the window
    // and the strip would show the page underneath it.
    key.currentState!.pushNamedAndRemoveUntil(
      Routes.files,
      (route) => route.isFirst,
    );
    await tester.pumpAndSettle();
    expect(observer.topName, Routes.files);

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();

    expect(observer.pushed,
        ['/', Routes.history, Routes.files, Routes.history],
        reason: '悬浮条必须重新显示 paste 面板，而不是底下的文件页');
    expect(observer.topName, Routes.history);
  });

  testWidgets('dismissHistorySurface pops the strip so Dock lands on home',
      (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();
    expect(observer.topName, Routes.history);

    // The hide path (Esc / blur) pops the summon surface — the route must not
    // stay parked under a hidden window.
    dismissHistorySurface(
      navigatorKey: key,
      topRouteName: () => observer.topName,
    );
    await tester.pumpAndSettle();
    expect(observer.topName, isNot(Routes.history));

    // A second call is a no-op (idempotent guard), and the NEXT ⌘K pushes a
    // fresh panel — the summon is always the Paste strip, never a page.
    dismissHistorySurface(
      navigatorKey: key,
      topRouteName: () => observer.topName,
    );
    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();
    expect(observer.pushed.last, Routes.history);
    expect(observer.topName, Routes.history);
  });

  testWidgets('托盘打开 文件/设置：条先还原成正常窗口 (2026-10)', (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    // 条处于挂着的状态（⌘K 召唤后）。
    await panelWindowSession.stageBottomStrip();
    expect(panelWindowSession.staged, isTrue);

    // 普通入口：必须先还原窗口形态，页面才能进正常窗口而不是 paste 条。
    windowIntentBus.emit(const WindowIntent(WindowRoutes.settings));
    await tester.pumpAndSettle();

    expect(panelWindowSession.staged, isFalse,
        reason: '普通入口必须把 paste 条还原成正常窗口');
    expect(observer.pushed.last, Routes.settings);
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
