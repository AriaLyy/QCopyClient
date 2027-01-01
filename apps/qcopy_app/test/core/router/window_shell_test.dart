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
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart'
    show isDesktopHostProvider;
import 'package:qcopy_app/core/di/sync_providers.dart'
    show syncLocalStoreProvider;
import 'package:qcopy_app/core/router/app.dart'
    show HistoryStripRoute, dismissHistorySurface;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/core/router/window_shell.dart';
import 'package:qcopy_app/core/shell/shell_scaffold.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/desktop/login_launch.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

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

/// The rail's pairing card / search panel read the local cache; these tests
/// never exercise data, so an empty store is enough (same double as the rail
/// band tests).
class _EmptyLocalStore implements LocalStore {
  @override
  Future<void> close() async {}

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<List<RecentItem>> getRecent(int limit) async => const [];

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<void> upsert(RecentItem record) async {}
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

/// Strip-channel method calls in order — the minimized-staging gate reads it.
final stripCalls = <String>[];

/// What the window_manager mock answers for `isMinimized` (the minimized-
/// summon tests flip this; setUp resets it).
bool wmMinimized = false;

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
      if (call.method == 'isMinimized') return wmMinimized;
      return null;
    })
    ..setMockMethodCallHandler(_dockChannel, (call) async => null)
    ..setMockMethodCallHandler(_stripChannel, (call) async {
      stripCalls.add(call.method);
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
  // The rail carries metric-sensitive intrinsic widgets (the pairing card's
  // verify chip). The default widget-test font draws every glyph ~1em wide,
  // which overflowed the transient strip-frame rebuilds regardless of
  // production truth — load the bundled MiSans/JetBrains Mono so the overflow
  // census runs on the metrics the desktop shell actually ships.
  setUpAll(() async {
    Future<void> load(String family, List<String> assets) async {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }

    await load('MiSans', [
      'assets/fonts/MiSans-Regular.ttf',
      'assets/fonts/MiSans-Medium.ttf',
      'assets/fonts/MiSans-Demibold.ttf',
    ]);
    await load('JetBrains Mono', [
      'assets/fonts/JetBrainsMono-Regular.ttf',
      'assets/fonts/JetBrainsMono-Medium.ttf',
    ]);
  });

  setUp(() {
    wmCalls.clear();
    stripCalls.clear();
    wmMinimized = false;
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

  // 2027-01-01 用户「用快捷键打开历史弹窗之后下次使用这个快捷键，应该要
  // 把历史弹窗给关掉，而不是重新打开」: the hotkey is now a TOGGLE. The
  // second press runs the blur-dismissal sequence (restoreAndHide → pop →
  // Dock icon off) instead of re-staging the strip.
  testWidgets('re-pressing the hotkey TOGGLES the open popup closed', (
      tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();
    expect(observer.topName, Routes.history);
    expect(panelWindowSession.staged, isTrue);

    wmCalls.clear();
    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pump(); // intent handler: restoreAndHide starts (280ms timer)
    await tester.pump(const Duration(milliseconds: 320)); // slide-out lands
    await tester.pumpAndSettle(); // route pop teardown

    expect(observer.topName, isNot(Routes.history),
        reason: '第二次热键必须收起历史弹窗（toggle），而不是保持打开');
    expect(observer.pushed, ['/', Routes.history],
        reason: 'toggle 只 pop，绝不能重复 push 第二条 /history');
    expect(panelWindowSession.staged, isFalse, reason: '条必须被解除');
    expect(wmCalls, contains('hide'), reason: '收起的唯一平台调用是 hide');
    // dockIcon.setVisible 是 macOS seam —— Windows 宿主上 no-op，此处不断言。
  });

  // The counterpart boundary: a press that lands while the Esc/blur slide-out
  // is still playing must RE-SUMMON (old semantics), not finish the close —
  // the user pressed the hotkey because they want the panel back.
  testWidgets('滑出动画中按热键 = 重新召唤，不收起 (2027-01-01)', (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle();
    expect(observer.topName, Routes.history);

    // 收起开始但不等待 —— 模拟 blur/Esc 触发的 280ms 滑出正在进行。
    final dismissal = panelWindowSession.restoreAndHide();
    expect(panelWindowSession.dismissing, isTrue);

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pumpAndSettle(); // re-summon path: gen bump aborts dismissal
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pumpAndSettle();

    expect(observer.topName, Routes.history,
        reason: '滑出中按热键必须重新召唤，路由不得被弹出');
    expect(panelWindowSession.staged, isTrue, reason: '重新召唤后条必须还在');
    expect(panelWindowSession.dismissing, isFalse);
    expect(await dismissal, isFalse,
        reason: '被重新召唤打断的旧收起必须返回 false（不弹路由、不隐藏）');

    // 单例跨用例共享 —— 把条收掉，别把 staged 状态泄给下一个用例。
    await panelWindowSession.restore();
    await panelWindowSession.restyleMain();
    panelWindowSession.stripVisible.value = false;
  });

  // #203 评审(574)：召唤流程 stage→push→endOfFrame→reveal 之间若发生
  // toggle-close（generation 推进 + 收起），悬着的 reveal 不得把正在滑出/
  // 已被隐藏的条窗重新 show 出来——否则屏幕残留一个无路由的透明条。
  testWidgets('召唤流程被 toggle-close 打断时放弃 reveal', (tester) async {
    final key = GlobalKey<NavigatorState>();
    final observer = _PushObserver();
    await tester.pumpWidget(_host(key, observer));

    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pump(); // 召唤意图：prepare 完成并推入路由（reveal 还悬着）
    expect(observer.topName, Routes.history);

    wmCalls.clear();
    windowIntentBus.emit(
      const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
    );
    await tester.pump(); // toggle-close 启动（280ms 收起定时器挂起）
    expect(panelWindowSession.dismissing, isTrue);

    await tester.pump(const Duration(milliseconds: 320)); // 收起落地；召唤的帧等待续体在此窗口恢复
    await tester.pumpAndSettle();

    expect(observer.topName, isNot(Routes.history),
        reason: '前置：toggle-close 已收起并弹出路由');
    expect(panelWindowSession.staged, isFalse);
    expect(wmCalls, isNot(contains('show')),
        reason: '被打断的召唤不得再 reveal——否则条被重新 show，'
            '残留无路由可显示的透明条');

    // 单例跨用例共享 —— 收掉残留状态。
    await panelWindowSession.restore();
    await panelWindowSession.restyleMain();
    panelWindowSession.stripVisible.value = false;
  });

  // 评审(575) 的 dismissing try/finally 修复无诚实测试 seam：
  // ChangeNotifier.notifyListeners 会捕获监听器异常改报 FlutterError（不向
  // notify 调用方传播），restore() 又自捕获平台通道错误——try 体内实际没有
  // 可从外部注入的抛出路径。造「必绿」的假测试不如不加，修复本体保留。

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

  // ---------------------------------------------------------------------------
  // 2026-12 用户报告「从历史弹窗点击 esc」→ RenderFlex OVERFLOWING
  // w=236.0, 0.0<=h<=311.0 —— ShellNavRail 的 Column 在条形窗口框架
  // (historyStripHeight=320) 里被重建。旧代码在 restore() 里翻回
  // stagedNotifier,而那一刻框架还原(restyleMain)被 2026-11 的防闪设计
  // 刻意推迟 —— rail 带着不滚动的高度内容被塞进 320 高的条里,溢出。
  //
  // 门控契约: rail 的回归只能骑在框架还原上。restyleMain 在窗口仍隐藏时
  // 把框架恢复成主窗尺寸,rail 在那之后、show() 之前重建 —— 约束正确,
  // 对用户不可见。
  // ---------------------------------------------------------------------------
  group('收起后 rail 不得在条形框架里重建 (2026-12 Esc overflow)', () {
    test('restore() 把 stagedNotifier 的翻转推迟到框架真正还原', () async {
      await panelWindowSession.stageBottomStrip();
      expect(panelWindowSession.stagedNotifier.value, isTrue);

      await panelWindowSession.restore();

      expect(panelWindowSession.staged, isFalse);
      expect(panelWindowSession.stagedNotifier.value, isTrue,
          reason: '此刻框架仍是条形(320 高)—— 翻回 false 就是把 rail '
              '塞进 w=236 h<=311 的约束里,正是用户报告的溢出');

      await panelWindowSession.restyleMain();

      expect(panelWindowSession.stagedNotifier.value, isFalse,
          reason: '框架已回主窗尺寸才放 rail 回来 —— 此刻窗口仍隐藏,'
              '重建落在 show() 之前,不会闪');
    });

    test('staging 半途失败(框架从未变条形)时 restore() 仍要放回 rail',
        () async {
      // 先把上一轮留下的条形框架标记清掉,restyleMain 幂等且无平台调用。
      await panelWindowSession.restyleMain();

      // 让 staging 在 setAlwaysOnTop 处失败:_staged 已置位、条形框架标记
      // 未置位 —— 框架其实还是主窗形状。
      final previous =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      previous.setMockMethodCallHandler(_windowManagerChannel, (call) async {
        wmCalls.add(call.method);
        if (call.method == 'getBounds') {
          return <String, double>{'x': 0, 'y': 0, 'width': 100, 'height': 100};
        }
        if (call.method == 'isVisible') return true;
        if (call.method == 'isMinimized') return false;
        if (call.method == 'setAlwaysOnTop') {
          throw PlatformException(code: 'test', message: 'staging boom');
        }
        return null;
      });
      addTearDown(_mockChannels);

      await panelWindowSession.stageBottomStrip();
      expect(panelWindowSession.staged, isTrue);
      expect(panelWindowSession.stagedNotifier.value, isTrue);

      await panelWindowSession.restore();

      expect(panelWindowSession.stagedNotifier.value, isFalse,
          reason: '框架从未变成条形,rail 可以(也必须)立即回来 —— '
              '否则主窗的 rail 会永久消失');
    });

    testWidgets('Esc 收起序列:rail 不在 320 高的条形框架中布局', (tester) async {
      final overflows = <FlutterErrorDetails>[];
      final bindingHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        if ('${details.exception}'.contains('overflowed')) {
          overflows.add(details);
        }
        bindingHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = bindingHandler);

      // 主窗尺寸(1080×760): rail 在。
      tester.view.physicalSize = const Size(1080, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_railShellHost());
      await tester.pump(); await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('shell_brand_row')), findsOneWidget);

      // ⌘K 召唤:窗口重排成全宽 × 320 的条,rail 让位。
      tester.view.physicalSize = const Size(1920, 320);
      await panelWindowSession.stageBottomStrip();
      await tester.pump(); await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('shell_brand_row')), findsNothing,
          reason: '条里不该有 rail(Paste 版式)');

      // Esc 收起:hide → pop → restore()。修复前这一刀把 rail 塞回
      // 1920×320 的框架里重建,溢出(用户报告 w=236 h<=311)。
      await panelWindowSession.restore();
      await tester.pump(); await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const Key('shell_brand_row')), findsNothing,
          reason: '框架还是条形,rail 必须继续缺席');
      expect(overflows, isEmpty,
          reason: 'restore 翻 stagedNotifier 时框架仍是条形 —— rail 会在 '
              '236 宽、≤311 高的约束里布局并溢出');

      // 下一次 reveal:restyleMain 把框架还原(仍隐藏)→ rail 回来,约束正确。
      tester.view.physicalSize = const Size(1080, 760);
      await panelWindowSession.restyleMain();
      await tester.pump(); await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('shell_brand_row')), findsOneWidget);
      expect(overflows, isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // 2026-12 用户报告「快捷键启动变成了中间窗口」:主窗被最小化后按热键,
  // 条形 setBounds 落在图标态窗口上(不改变还原位置),show() 走了
  // SW_RESTORE 分支,窗口按旧的主窗居中位置弹回 —— 13:47:06 日志
  // (hide → minimize → restore×2 → focus、无 show)+ 截图实锤。
  // 附带损伤:图标态 getBounds 把 -32000 存进 _savedBounds,污染下一次
  // 主窗还原。
  //
  // 门控契约:召唤的第一步之后、任何几何之前,必须用原生的
  // SetWindowPlacement(SW_HIDE) 把最小化态摘掉 —— 纯 Dart 的 restore()
  // 会把窗口显出来,违反召唤全程不可见主窗的防闪铁律。
  // ---------------------------------------------------------------------------
  group('最小化态召唤 (2026-12 热键弹出居中主窗)', () {
    testWidgets('通道臂在位;hide 后、几何前摘掉最小化态', (tester) async {
      wmMinimized = true;

      await panelWindowSession.stageBottomStrip();

      // 通道臂必须在位:Windows 的召唤第一步走原生 hideAndSnapshot
      // (原子隐藏),不能退回 isVisible+hide 两段式 —— 两段式在可见
      // 主窗上多一帧主页(缝合处文档里承认的 Windows 闪帧)。
      expect(stripCalls, contains('hideAndSnapshot'),
          reason: 'Windows 必须启用通道臂,否则召唤第一步不是原子隐藏');
      expect(wmCalls, isNot(contains('isVisible')),
          reason: '退回两段式就是召唤时闪一帧主页');

      // 最小化态必须在几何之前摘掉。
      expect(wmCalls, contains('setBounds'),
          reason: 'precondition: staging 应用了条形几何');
      expect(stripCalls, contains('clearMinimized'),
          reason: '隐藏态下必须摘掉最小化态 —— 否则 show() 变成 '
              'SW_RESTORE,窗口按旧 rcNormal(居中主窗)弹回');
      expect(stripCalls.indexOf('clearMinimized'),
          lessThan(wmCalls.indexOf('setBounds')),
          reason: '摘最小化必须发生在条形几何之前,否则 setBounds 对 '
              '图标态窗口不生效');

      expect(panelWindowSession.staged, isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // 2027-01-01 「启动历史弹窗时中间区域先闪一下主窗口再隐藏」根治：
  //   1) Windows 原生 prepareStrip 一次原子完成隐藏与条几何（NOACTIVATE），
  //      窗口在路由首帧画好之前绝不 show；
  //   2) /history 用零时长转场 + opaque，下层主页面第一帧起就不被绘制。
  // -------------------------------------------------------------------------
  group('历史条召唤防闪 (2027-01-01)', () {
    tearDown(() async {
      await panelWindowSession.restore();
      await panelWindowSession.restyleMain();
      panelWindowSession.stripVisible.value = false;
    });

    testWidgets('原生臂在位：先隐藏准备、推路由并画出隐藏首帧后才 showStrip',
        (tester) async {
      await panelWindowSession.restore();
      await panelWindowSession.restyleMain();

      final order = <String>[];
      final key = GlobalKey<NavigatorState>();
      final observer = _PushObserver();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(_stripChannel, (call) async {
          stripCalls.add(call.method);
          order.add('strip:${call.method}');
          if (call.method == 'prepareStrip') {
            return <String, Object>{
              'wasVisible': true,
              'x': 0.0, 'y': 720.0, 'width': 1920.0, 'height': 320.0,
              'savedX': 10.0, 'savedY': 10.0,
              'savedWidth': 1280.0, 'savedHeight': 800.0,
            };
          }
          if (call.method == 'showStrip') {
            // show 的那一刻：路由已推入、无 rail 条壳已生效（都在隐藏态备好）。
            expect(key.currentState, isNotNull);
            expect(observer.topName, Routes.history,
                reason: 'showStrip 必须在 /history 推入之后才允许调用');
            expect(panelWindowSession.stagedNotifier.value, isTrue,
                reason: 'showStrip 时条壳（无 rail）必须已生效');
            return true;
          }
          if (call.method == 'setTopmost') return true;
          return null;
        })
        ..setMockMethodCallHandler(_windowManagerChannel, (call) async {
          wmCalls.add(call.method);
          order.add('wm:${call.method}');
          if (call.method == 'getBounds') {
            return <String, double>{'x': 10, 'y': 10, 'width': 1280, 'height': 800};
          }
          if (call.method == 'isMinimized') return false;
          return null;
        });
      wmCalls.clear();
      stripCalls.clear();

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          navigatorObservers: [observer],
          builder: (context, child) => WindowIntentShell(
            navigatorKey: key,
            topRouteName: () => observer.topName,
            child: child ?? const SizedBox.shrink(),
          ),
          onGenerateRoute: (settings) => switch (settings.name) {
            Routes.history => HistoryStripRoute(
                settings: settings,
                onClose: () {},
                builder: (_) => const SizedBox(key: Key('strip_body')),
              ),
            _ => MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const SizedBox(key: Key('main_body')),
              ),
          },
          home: const SizedBox(key: Key('home_body')),
        ),
      );
      await tester.pumpAndSettle();

      windowIntentBus.emit(
        const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
      );
      await tester.pumpAndSettle();

      expect(order, contains('strip:prepareStrip'));
      expect(order, contains('strip:showStrip'));
      expect(order.indexOf('strip:prepareStrip'),
          lessThan(order.indexOf('strip:showStrip')));
      expect(wmCalls, isNot(contains('setBounds')),
          reason: '原生臂已在 prepareStrip 内设好条几何，不再走 window_manager');
      expect(wmCalls, isNot(contains('show')),
          reason: '原生臂走 showStrip，不重复调 windowManager.show');
      expect(find.byKey(const Key('strip_body')), findsOneWidget);
      expect(observer.topName, Routes.history);
    });

    test('HistoryStripRoute 零转场时长、opaque 立即生效', () {
      final r = HistoryStripRoute(
        settings: const RouteSettings(name: Routes.history),
        onClose: () {},
        builder: (_) => const SizedBox(),
      );
      expect(r.transitionDuration, Duration.zero);
      expect(r.reverseTransitionDuration, Duration.zero);
      expect(r.opaque, isTrue);
    });

    testWidgets('HistoryStripRoute 推入瞬间下层页面停止绘制（无 300ms 透出窗）',
        (tester) async {
      final key = GlobalKey<NavigatorState>();
      var paints = 0;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          home: CustomPaint(
            painter: _CountingPainter(() => paints++),
            child: const SizedBox.expand(),
          ),
          onGenerateRoute: (settings) => HistoryStripRoute(
            settings: settings,
            onClose: () {},
            builder: (_) => const SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final beforePush = paints;

      // 不 pump 的这一刻：push 已经同步完成 controller，opacity=opaque 立即生效。
      final pushFuture = key.currentState!.pushNamed(Routes.history);
      expect(paints, beforePush, reason: '尚未 pump 不应重绘');
      await tester.pump(); // frame 1 —— 若下层被绘制，paints 会增加
      final afterFirstFrame = paints;
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      expect(paints, afterFirstFrame,
          reason: '下层主页面在 /history 展示期间不得再绘制（不透进透明条窗）');

      key.currentState!.pop();
      await pushFuture;
      await tester.pumpAndSettle();
    });
  });
}

class _CountingPainter extends CustomPainter {
  _CountingPainter(this.onPaint);
  final VoidCallback onPaint;
  @override
  void paint(Canvas canvas, Size size) => onPaint();
  @override
  bool shouldRepaint(covariant _CountingPainter oldDelegate) => false;
}

/// 真实 shell(rail + navigator)的最小宿主 —— 条形收起时被溢出波及的正是
/// 这棵子树。页面本体保持空 Scaffold,只看 rail 的去留。
Widget _railShellHost() {
  final navigatorKey = GlobalKey<NavigatorState>();
  final routeListenable = ValueNotifier<String?>(Routes.assistant);
  return ProviderScope(
    overrides: [
      isDesktopHostProvider.overrideWithValue(true),
      syncLocalStoreProvider.overrideWithValue(_EmptyLocalStore()),
    ],
    child: MaterialApp(
      navigatorKey: navigatorKey,
      theme: QCopyTheme.lightTheme,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, navigation) => QCopyDesktopShell(
        routeListenable: routeListenable,
        topRouteName: () => routeListenable.value,
        navigatorKey: navigatorKey,
        child: navigation ?? const SizedBox.shrink(),
      ),
      home: const Scaffold(body: SizedBox()),
    ),
  );
}
