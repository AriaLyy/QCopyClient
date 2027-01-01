/// Desktop window-intent consumer (T-103).
///
/// Subscribes to [windowIntentBus] on the desktop host and translates
/// intents into root-navigator navigation against the unified route table:
/// - popup kind (⌘K summary panel, 2026-10 Paste 版式): re-frames the window
///   into a bottom strip — full work-area width, pinned to the bottom edge,
///   frameless, always-on-top, transparent — WITHOUT revealing the resident
///   main window, and restores the old frame when the panel closes or the
///   window blurs away.
/// - normal kind: pushes the route as a regular foreground surface (the
///   resident window is brought forward).
///
/// The app is resident (main.dart hides the window on close), so normal
/// intents also bring the window forward: a tray menu item that pushed a
/// route into a hidden window would be invisible. The popup path is the
/// exception — its strip frame IS the summoned surface.
///
/// Registered only on desktop hosts (main.dart); no-op elsewhere.
library;
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/platform/desktop/auto_paste.dart';
import 'package:qcopy_app/platform/desktop/win_auto_paste.dart'
    show win32ForegroundIsOurs;
import 'package:qcopy_app/platform/desktop/dock_icon.dart';
import 'package:qcopy_app/platform/desktop/login_launch.dart';
import 'package:qcopy_app/platform/desktop/strip_window.dart';

/// Window-side state of the ⌘K surface (2026-10, Paste 版式): the SINGLE
/// window is re-framed into a bottom strip — full work-area width, pinned to
/// the bottom edge, frameless, always-on-top, transparent — for the panel's
/// lifetime, then put back.
///
/// A plain singleton rather than provider state because the blur→hide
/// residency path in `main.dart` must unstage it too: a hidden-but-staged
/// window would otherwise come back strip-shaped at the screen bottom on the
/// next normal summon.
class PanelWindowSession {
  PanelWindowSession._();

  /// App-wide session (the shell and main.dart's listener share it).
  static final PanelWindowSession instance = PanelWindowSession._();

  bool _staged = false;
  bool _wasVisible = false;
  bool _summoning = false;

  /// Whether the window's FRAME is currently strip-shaped (bottom bar,
  /// frameless, topmost, taskbar-skipped). The frame RESTORE is deferred:
  /// closing only hides — [restyleMain] puts the frame back right before the
  /// next main-window reveal, still while hidden. (2026-11 「收起后闪一下
  /// 主窗口」×3: every platform call between the strip being dismissed and
  /// the window leaving the screen was a chance to repaint the full chat
  /// page; with nothing but the hide left, there is nothing left to flash.)
  bool _frameIsStrip = false;
  Rect? _savedBounds;
  int _generation = 0;

  /// Whether [stageBottomStrip] is currently in flight.
  ///
  /// The staging itself hides the window and shows it again, and on Windows
  /// those two calls emit blur/focus — the blur handler treats "panel lost
  /// focus" as a dismissal, so it popped the freshly-pushed /history route
  /// 16ms after the summon and the strip resurfaced showing the page beneath
  /// (2026-10-31 Ctrl+K report). The blur path must stay silent while the
  /// summon is still being assembled.
  bool get summoning => _summoning;

  /// Listenable mirror of 「rail 必须缺席」: true from the moment staging
  /// begins until the frame is BACK to the main window's shape. The flip-back
  /// deliberately rides [restyleMain], not [restore] — a close keeps the
  /// strip-shaped frame while hidden (deferred restore, anti-flash), and
  /// flipping the shell back there relaid the 236px rail out inside the
  /// 320px-tall strip frame: the 2026-12 Esc RenderFlex overflow (w=236,
  /// h≤311). [restyleMain] restores the bounds first, still hidden, so the
  /// rail rebuilds with correct constraints before any show.
  final ValueNotifier<bool> stagedNotifier = ValueNotifier<bool>(false);

  /// Whether the strip frame is currently staged.
  bool get staged => _staged;

  /// The strip's on-screen visibility. The summary panel listens to it and
  /// plays its slide/fade in consequence — the window itself hides only after
  /// the reverse animation has played (see [restoreAndHide]).
  final ValueNotifier<bool> stripVisible = ValueNotifier<bool>(false);

  /// 「选中即自动填充」的记忆端：条打开瞬间记住此前的前台应用（必须在窗口
  /// 抢焦点之前，否则记住的是 QCopy 自己）。原生臂缺席时静默降级。
  final AutoPaste _autoPaste = AutoPaste();

  /// 召唤第一步的原子隐藏（可见主窗不闪主页）。
  final StripWindow _strip = StripWindow();

  /// Re-frames the window into the bottom strip and shows it.
  ///
  /// Summoning must NOT drag the main window out of hiding: the geometry is
  /// applied BEFORE `show()`, so a hidden window comes back as just the
  /// strip. A failure degrades to "no staging" — the surface still pushes.
  Future<void> stageBottomStrip() async {
    _summoning = true;
    try {
      // A re-summon invalidates any dismissal still playing its slide-out:
      // the generation check in [restoreAndHide] must see a newer number or
      // it would hide the strip this summon is re-using.
      _generation++;
      // 第一个平台调用必须是「原子隐藏」：主窗可见时，saveFrontmost /
      // isVisible 这类前置 await 每多一个就多闪一帧主页（用户两次报告）。
      // 前台应用的记忆在藏后补记 —— 藏掉自己若令前台易主，那个新前台本就
      // 是召唤者注意力的去向（MacosStripChannel doc）。
      _wasVisible = await _strip.hideAndSnapshot();
      // 最小化态必须在任何几何之前摘掉（仍隐藏、不可见）：否则条形
      // setBounds 落在图标态窗口上不生效，show() 走 SW_RESTORE 把窗口
      // 按旧的主窗位置弹回 —— 热键召唤变成居中主窗（2026-12 用户报告）。
      // getBounds 的快照也必须等它：图标态 getBounds 拿到的是 -32000
      // 的图标坐标，会把 _savedBounds 污染掉。
      await _strip.clearMinimizedWhileHidden();
      await _autoPaste.saveFrontmost();
      if (!_staged) {
        // Capture the main bounds ONCE per strip-shape cycle: while the
        // frame is strip-shaped (a close deferred the restore), getBounds
        // would answer the STRIP frame and permanently overwrite the main
        // window's saved geometry.
        if (!_frameIsStrip) {
          _savedBounds = await windowManager.getBounds();
        }
        _staged = true;
        stagedNotifier.value = true;
      }
      final display = await screenRetriever.getPrimaryDisplay();
      // Work area = the display minus its menu bar / Dock, when the platform
      // reports one; the raw display is the fallback.
      final origin = display.visiblePosition ?? Offset.zero;
      final workArea = display.visibleSize ?? display.size;
      final strip = Rect.fromLTWH(
        origin.dx,
        origin.dy + workArea.height - QCopyShellDimens.historyStripHeight,
        workArea.width,
        QCopyShellDimens.historyStripHeight,
      );
      // 条里没有红绿灯（Paste 的浮条也没有）：hidden 的标题栏只让内容顶到
      // 上边缘，按钮要显式关掉，否则三个按钮压在搜索框上。
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden,
          windowButtonVisibility: false);
      await windowManager.setBackgroundColor(Colors.transparent);
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSkipTaskbar(true);
      await windowManager.setBounds(strip);
      _frameIsStrip = true;
      await windowManager.show();
      await windowManager.focus();
      // The panel is now on screen: this flag drives its slide-in on a
      // re-summon and marks the summon as complete for the blur guard.
      //
      // WINDOWS ONLY: macOS never raised this flag before (its panel plays
      // the enter animation on mount), so flipping it there would replay the
      // slide-in on every summon. The Windows arm needs it because its
      // mount-time focus request is dropped while the window is still hidden.
      if (Platform.isWindows) stripVisible.value = true;
      // 2027-01-01 取证线：SetForegroundWindow 对后台进程有权限闸，被拒时
      // 条形照样在屏上，但键盘全死（击键继续进上一个前台应用，←/→/Enter/
      // Esc 全都「无反应」）。focus() 之后前台归谁，日志直接给判决。
      if (Platform.isWindows) {
        logPipeline('window.panel',
            'foreground after focus: ours=${win32ForegroundIsOurs()}');
      }
      logPipeline('window.panel',
          'staged frame=$strip wasVisible=$_wasVisible');
    } catch (e, st) {
      // A failed staging degrades to "no staging" — the surface still pushes.
      // Logged: a silently swallowed failure here read as "summon broke" for
      // a whole session (the strip is frame-shaped by whatever came before).
      logPipelineError('window.panel.stage', e, st);
    } finally {
      _summoning = false;
    }
  }

  /// Dismisses the strip with ONE platform call: the hide. 常驻态下条收起后
  /// 窗口一律回到隐藏(无论召唤前是否可见)—— 回到主页面只有一条路:托盘/
  /// Dock 明确唤起(走 [restyleMain])。
  ///
  /// The frame (taskbar / topmost / title bar / bounds) stays strip-shaped
  /// while hidden ON PURPOSE (2026-11 「收起后闪一下主窗口」×3): every earlier
  /// version that restored the frame at close time found some platform call
  /// repainting the full chat page before the window left the screen. With
  /// the hide as the ONLY call, there is nothing left to flash by
  /// construction. [restyleMain] puts the frame back before the next reveal,
  /// still behind the curtain of a hidden window.
  ///
  /// [stagedNotifier] follows the frame, not [_staged]: while the frame is
  /// (still) strip-shaped the rail must stay out — bringing it back here laid
  /// it out inside the 320px strip (2026-12 Esc overflow). Only a dismissal
  /// whose frame never became strip-shaped (a staging that failed mid-flight)
  /// flips the shell back immediately: the window is main-shaped, and leaving
  /// the notifier up would hide the rail for the rest of the session.
  Future<void> restore() async {
    var unstaged = false;
    if (_staged) {
      _staged = false;
      unstaged = true;
      // Only Windows ever raises stripVisible; on macOS this stays a no-op
      // write (ValueNotifier does not notify on an equal value).
      stripVisible.value = false;
    }
    try {
      await windowManager.hide();
    } catch (_) {
      // Headless / unsupported.
    }
    if (unstaged && !_frameIsStrip) stagedNotifier.value = false;
  }

  /// Puts the main-window frame back (taskbar / topmost / title bar /
  /// bounds) — called right BEFORE the window is revealed as the main
  /// window again (the reveal path), while it is still hidden, so the
  /// restore itself can never flash. A no-op when the frame was never
  /// strip-shaped.
  ///
  /// This is also where the nav rail comes back ([stagedNotifier]): the
  /// bounds are main-shaped again at that point, and the rebuild happens
  /// before any show() — restoring earlier (at close time, in [restore]) put
  /// the rail inside the strip-shaped frame instead (2026-12 Esc overflow).
  Future<void> restyleMain() async {
    if (!_frameIsStrip) return;
    _frameIsStrip = false;
    try {
      await windowManager.setSkipTaskbar(false);
      await windowManager.setAlwaysOnTop(false);
      // 液态玻璃 B: the app is frameless everywhere now — the reveal path
      // restores the HIDDEN title bar (the in-app 48px bar owns the chrome),
      // never the native one.
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden,
          windowButtonVisibility: false);
      // ⌘K staging set the clear color transparent (per-pixel alpha for the
      // strip's rounded corners). On the Windows runner that surface mode
      // composited the WHOLE main window at ~60% alpha onto the black HWND
      // backdrop — the reported 「灰蒙蒙的一片」. The main window paints its
      // aurora full-bleed, so it needs the opaque default clear color back.
      await windowManager.setBackgroundColor(Colors.black);
      final bounds = _savedBounds;
      if (bounds != null) await windowManager.setBounds(bounds);
    } catch (_) {
      // Headless / unsupported — nothing to restore into.
    }
    stagedNotifier.value = false;
  }

  /// The blur→hide residency path (main.dart, D-F03): the panel slides out
  /// first — the page watches [stripVisible] and plays the reverse — and the
  /// window hides + restores its frame only after that has played. A
  /// re-summon during the dismissal aborts via the generation check.
  ///
  /// Completes only when the window is actually OFF SCREEN (or was never
  /// staged) and returns whether the dismissal ran to the end: `false` means
  /// a re-summon interrupted it and the caller must NOT pop the route / hide
  /// the Dock icon — the strip is being re-used. Callers that pop the
  /// /history route should do so only AFTER this lands (隐藏后弹路由):
  /// popping while the strip is still visible repaints the page beneath
  /// (the chat home) inside the strip frame — the 「收起后闪一下主窗口」
  /// report, twice.
  Future<bool> restoreAndHide() async {
    if (!_staged) {
      try {
        await windowManager.hide();
      } catch (_) {
        // Headless / unsupported.
      }
      return true;
    }
    final gen = ++_generation;
    stripVisible.value = false; // page plays the slide-out
    await Future<void>.delayed(const Duration(milliseconds: 280));
    if (gen != _generation) return false; // re-summoned mid-dismissal
    await restore(); // ends hidden (常驻态), the frame is back for next time
    return true;
  }
}

/// App-wide session (the shell and main.dart's window listener share it).
final panelWindowSession = PanelWindowSession.instance;

class WindowIntentShell extends StatefulWidget {
  const WindowIntentShell({
    super.key,
    required this.navigatorKey,
    required this.topRouteName,
    required this.child,
    this.loginLaunch,
  });

  final GlobalKey<NavigatorState> navigatorKey;

  /// Reads the VISIBLE route off the live route stack (the app's
  /// [NavigatorObserver]). Required: the shell sits above the Navigator, so
  /// this is the only honest answer to 「这条路由是不是已经在最上面」.
  final String? Function() topRouteName;

  final Widget child;

  /// 这次进程是否处于「登录项静默启动」——静默期间应用自动发起的唤起
  /// （[WindowIntent.automatic]）不把窗口带上屏（2026-12）。用户的手动
  /// 召唤不受影响，并且就此结束静默。默认取 App 级会话；测试注入自己的。
  final LoginLaunchSession? loginLaunch;

  /// The session in force (the app-wide one unless one was injected).
  LoginLaunchSession get _loginLaunch => loginLaunch ?? loginLaunchSession;

  @override
  State<WindowIntentShell> createState() => _WindowIntentShellState();
}

class _WindowIntentShellState extends State<WindowIntentShell> {
  StreamSubscription<WindowIntent>? _sub;

  bool _popupActive = false;

  /// Desktop surfaces an intent may open.
  static const Set<String> _surfaces = {
    Routes.settings,
    Routes.pairingGuide,
    Routes.history,
    Routes.files,
    Routes.assistant,
  };

  @override
  void initState() {
    super.initState();
    _sub = windowIntentBus.stream.listen(_onIntent);
  }

  Future<void> _onIntent(WindowIntent intent) async {
    final navigator = widget.navigatorKey.currentState;
    if (navigator == null) {
      logPipeline('window.intent', 'dropped ${intent.route} — no navigator');
      return;
    }
    if (!_surfaces.contains(intent.route)) {
      logPipeline('window.intent',
          'dropped ${intent.route} — not a desktop surface');
      return;
    }
    final topBefore = widget.topRouteName();
    logPipeline('window.intent',
        'route=${intent.route} kind=${intent.kind.name} top=$topBefore');

    // 登录项静默启动 (2026-12): the runner left the window hidden on purpose.
    // An intent the app raised on its own (KICKED → pairing guide) must not
    // undo that — no reveal, no un-staging. The route still lands below, so
    // the next real summon opens on the pairing guide instead of a stale page.
    final silent = intent.automatic && widget._loginLaunch.silent;

    // Paste 版式 (2026-10): a popup intent re-frames the window into the
    // bottom strip WITHOUT revealing the resident main window — staging
    // applies the geometry first and shows only the strip. Normal intents
    // still bring the resident window forward.
    final isPopup = intent.kind == WindowKind.popup;
    if (silent) {
      logPipeline('window.intent',
          'reveal suppressed — silent login start (${intent.route})');
    } else if (isPopup) {
      // Unawaited: the route push must not wait on a chain of window-manager
      // platform calls; stage's own try/catch absorbs their failures.
      unawaited(panelWindowSession.stageBottomStrip());
    } else {
      // 普通入口永远落在正常窗口：条还挂着（⌘K 召唤中）时先收掉它，再在
      // 隐藏状态下还原主窗框架，否则 文件/设置 就被塞进 paste 条里
      // （用户 2026-10）。
      if (panelWindowSession.staged) await panelWindowSession.restore();
      await _revealWindow();
    }
    // A user gesture is the end of a silent start, whichever way it came in
    // (tray click, hotkey, notification tap, ⌘K strip).
    if (!intent.automatic) widget._loginLaunch.endSilentStart();

    // 「已经在最上面」必须问真实路由栈。自己记一份「当前 surface」会撒谎：
    // rail 切页走 pushNamedAndRemoveUntil，被 REMOVE 掉的浮窗路由不会完成
    // pushNamed 的 future（Navigator 只在 pop 时 complete），于是那个值永远
    // 停在 /history —— 之后的 ⌘K 就只重排了窗口、不再推页面，条里露出的是
    // 底下的文件页（用户 2026-10 的「历史悬浮窗不是 paste 的 UI」）。
    if (widget.topRouteName() == intent.route) {
      logPipeline('window.intent',
          'skipped push — ${intent.route} already on top');
      return;
    }

    _popupActive = isPopup;
    await _setAlwaysOnTop(isPopup);

    try {
      await navigator.pushNamed(intent.route);
      logPipeline('window.intent', 'pushed ${intent.route} (closed)');
    } finally {
      // pushNamed completes when the route is popped (or removed).
      if (_popupActive) {
        _popupActive = false;
        await _setAlwaysOnTop(false);
      }
      if (isPopup) await panelWindowSession.restore();
    }
  }

  /// Shows and focuses the resident window.
  Future<void> _revealWindow() async {
    try {
      // Back to a regular app BEFORE the window takes focus, so the Dock
      // icon and activation behave normally again (tray-resident = accessory).
      await dockIcon.setVisible(true);
      // Strip → main frame swap happens while STILL hidden: the reveal must
      // never show a strip-sized or titlebar-less main window (the deferred
      // counterpart of the close path's hide-only rule).
      await panelWindowSession.restyleMain();
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {
      // Headless / unsupported environment — navigation still works.
    }
  }

  /// Popup semantics: keep the single window but give it the always-on-top
  /// tool-window behavior while the popup route shows.
  Future<void> _setAlwaysOnTop(bool value) async {
    try {
      await windowManager.setAlwaysOnTop(value);
    } catch (_) {
      // Headless / unsupported — the surface shows, just unfloated.
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
