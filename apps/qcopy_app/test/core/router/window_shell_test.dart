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
import 'package:qcopy_app/platform/desktop/login_launch.dart';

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

/// window_manager method calls in order — the un-staging order test reads it.
final wmCalls = <String>[];

void _mockChannels() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    ..setMockMethodCallHandler(_windowManagerChannel, (call) async {
      wmCalls.add(call.method);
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
      // window_manager's show() probes isMinimized first; a null answer
      // throws inside show() and the reveal silently skips show/focus.
      if (call.method == 'isMinimized') return false;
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

Widget _host(GlobalKey<NavigatorState> key, _PushObserver observer,
    {LoginLaunchSession? loginLaunch}) {
  return MaterialApp(
    navigatorKey: key,
    navigatorObservers: [observer],
    routes: {
      Routes.settings: (_) => const SizedBox(),
      Routes.history: (_) => const SizedBox(),
      Routes.files: (_) => const SizedBox(),
      Routes.pairingGuide: (_) => const SizedBox(),
    },
    home: const Scaffold(body: SizedBox()),
    builder: (context, child) => WindowIntentShell(
      navigatorKey: key,
      topRouteName: () => observer.topName,
      loginLaunch: loginLaunch ?? LoginLaunchSession(),
      child: child ?? const SizedBox.shrink(),
    ),
  );
}

void main() {
  setUp(() {
    wmCalls.clear();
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

  // Regression (2026-11 用户报告「收起后闪一下主窗口」×3): closing makes ONE
  // platform call — the hide. Every frame-restoring call at close time was a
  // chance to repaint the full chat page before the window left the screen;
  // with only the hide left there is nothing left to flash, by construction.
  testWidgets('un-staging makes exactly ONE call: hide', (tester) async {
    await panelWindowSession.stageBottomStrip();
    expect(panelWindowSession.staged, isTrue,
        reason: 'precondition: the strip must be staged (mocks feed staging)');
    wmCalls.clear();

    await panelWindowSession.restore();

    expect(wmCalls, ['hide'],
        reason: '收起的唯一平台调用是 hide —— 其它任何调用都可能闪主窗');
    expect(panelWindowSession.staged, isFalse);
  });

  // The deferred counterpart: restyleMain puts the frame back while the
  // window is STILL hidden — before any show.
  testWidgets('restyleMain restores the frame while hidden (no show)', (
      tester) async {
    await panelWindowSession.stageBottomStrip();
    await panelWindowSession.restore();
    wmCalls.clear();

    await panelWindowSession.restyleMain();

    expect(wmCalls, isNot(contains('show')),
        reason: 'the frame restore must stay behind the curtain of a hidden '
            'window');
    expect(
      wmCalls,
      containsAllInOrder(
          ['setSkipTaskbar', 'setAlwaysOnTop', 'setTitleBarStyle', 'setBounds']),
    );
  });

  // A normal intent (tray → settings) while the strip is up: restore (hide)
  // → restyle (hidden) → show. The reveal must never show the strip frame.
  testWidgets('a normal intent reveals a RESTYLED main window', (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();
    wmCalls.clear();

    windowIntentBus.emit(const WindowIntent(WindowRoutes.settings));
    await tester.pumpAndSettle();

    final showAt = wmCalls.indexOf('show');
    expect(showAt, greaterThanOrEqualTo(0), reason: 'the reveal must show');
    for (final m in [
      'setSkipTaskbar',
      'setAlwaysOnTop',
      'setTitleBarStyle',
      'setBounds',
    ]) {
      expect(wmCalls.indexOf(m), lessThan(showAt),
          reason: '$m must precede show — the reveal must never show the '
              'strip frame');
    }
    expect(observer.pushed.last, Routes.settings);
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

  // 登录项静默启动 (2026-12 用户报告「开机启动时弹出窗口，只要静默启动到
  // 托盘」): the runner keeps the window hidden on a login launch, and the
  // shell must not undo that for an intent the app raised on its own (the
  // KICKED → pairing guide navigation). Only a user's summon reveals.
  group('silent login start (2026-12)', () {
    const kicked = WindowIntent(WindowRoutes.pairingGuide, automatic: true);

    testWidgets('an automatic intent pushes its route but never reveals',
        (tester) async {
      final key = GlobalKey<NavigatorState>();
      final observer = _PushObserver();
      final session = LoginLaunchSession()..beginSilentStart();
      await tester.pumpWidget(_host(key, observer, loginLaunch: session));
      wmCalls.clear();

      windowIntentBus.emit(kicked);
      await tester.pumpAndSettle();

      expect(observer.pushed.last, Routes.pairingGuide,
          reason: 'the route still lands — the next reveal opens on the '
              'pairing guide instead of a stale page');
      expect(wmCalls, isNot(contains('show')),
          reason: 'a silent start must not put a window on screen');
      expect(session.silent, isTrue,
          reason: 'the app talking to itself is not the user summoning');
    });

    testWidgets('the same automatic intent still reveals on a manual launch',
        (tester) async {
      final key = GlobalKey<NavigatorState>();
      final observer = _PushObserver();
      await tester.pumpWidget(_host(key, observer));
      wmCalls.clear();

      windowIntentBus.emit(kicked);
      await tester.pumpAndSettle();

      expect(wmCalls, contains('show'),
          reason: 'AC-T19-4 (toast + pairing window) is unchanged when the '
              'user opened the app by hand');
      expect(observer.pushed.last, Routes.pairingGuide);
    });

    testWidgets('a user intent reveals during a silent start and ends it',
        (tester) async {
      final key = GlobalKey<NavigatorState>();
      final observer = _PushObserver();
      final session = LoginLaunchSession()..beginSilentStart();
      await tester.pumpWidget(_host(key, observer, loginLaunch: session));
      wmCalls.clear();

      windowIntentBus.emit(const WindowIntent(WindowRoutes.settings));
      await tester.pumpAndSettle();

      expect(wmCalls, contains('show'),
          reason: 'the tray / hotkey must bring the window up');
      expect(session.silent, isFalse);
    });

    testWidgets('a popup summon ends the silent start too', (tester) async {
      final key = GlobalKey<NavigatorState>();
      final observer = _PushObserver();
      final session = LoginLaunchSession()..beginSilentStart();
      await tester.pumpWidget(_host(key, observer, loginLaunch: session));

      windowIntentBus.emit(
        const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
      );
      await tester.pumpAndSettle();

      expect(session.silent, isFalse,
          reason: 'the strip is on screen — the user is in charge again');
    });

    testWidgets(
        'after the first summon the next automatic intent reveals as before',
        (tester) async {
      final key = GlobalKey<NavigatorState>();
      final observer = _PushObserver();
      final session = LoginLaunchSession()..beginSilentStart();
      await tester.pumpWidget(_host(key, observer, loginLaunch: session));

      windowIntentBus.emit(const WindowIntent(WindowRoutes.settings));
      await tester.pumpAndSettle();
      wmCalls.clear();

      windowIntentBus.emit(kicked);
      await tester.pumpAndSettle();

      expect(wmCalls, contains('show'),
          reason: 'silence is a login-start state, not a process lifetime');
      expect(observer.pushed.last, Routes.pairingGuide);
    });
  });
}
