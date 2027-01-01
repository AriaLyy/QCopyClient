/// Entry point for the QCopy unified client (T-95/T-104).
///
/// Boot sequence:
/// 1. Flutter bindings.
/// 2. Desktop hosts: window_manager init (resident semantics — close hides
///    to tray) and the local_notifier handshake (macOS + Windows toasts).
///    Mobile: no extra host init.
/// 3. [QCopyApp] — unified route table; the startup gate drives pairing /
///    bootstrap per platform (desktop uses the same mobile composition root
///    with the desktop platform arms from `desktop_providers`).
///
/// A login auto-start launch (`--autostart`, see
/// `platform/desktop/login_launch.dart`) is a SILENT start: the runner skips
/// the first-frame reveal and the app stays in the tray until the user
/// summons a window. A manual launch is exactly what it was.
library;

import 'dart:async' show unawaited;
import 'dart:io' show Platform, exit;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show SystemChrome, SystemUiMode, SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/core/di/desktop_providers.dart'
    show autostartProvider, windowPreferences;
import 'package:qcopy_app/core/di/error_reporting.dart'
    show captureReportingError, closeErrorReporting, initErrorReporting;
import 'package:qcopy_app/core/di/sync_providers.dart'
    show connectionStatusOverrides;
import 'package:qcopy_app/core/router/app.dart'
    show QCopyApp, appNavigatorKey, dismissHistorySurface, shellRouteTracker;
import 'package:qcopy_app/core/router/routes.dart' show Routes;
import 'package:qcopy_app/core/router/window_shell.dart'
    show panelWindowSession;
import 'package:qcopy_app/core/shell/shell_mode.dart'
    show kQCopyShellTabletBreakpoint;
import 'package:qcopy_app/platform/desktop/dock_icon.dart';
import 'package:qcopy_app/platform/desktop/login_launch.dart';
import 'package:qcopy_app/platform/desktop/windows_start_menu_shortcut.dart';
import 'package:qcopy_app/services/window_preferences.dart'
    show minimizeToTraySetting;

/// Default window size for the boot window. Matches the B-final design
/// frame (qcopy-glass-B-final.html: 1280×800 desktop canvas); real surfaces
/// (history panel, settings, files) manage their own geometry.
const Size _kDefaultWindowSize = Size(1280, 800);

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();

  // First act after bindings: everything that fails later must reach a file,
  // and (only when SENTRY_DSN is compiled in) GlitchTip.
  await initErrorReporting();
  final logFile = await initFileLogging();
  // 登录项拉起 (2026-12): the switch comes from the auto-start entry the app
  // itself registered. Logged first thing — 「开机还是弹窗」is diagnosed from
  // whether this line says loginLaunch=true at all.
  final loginLaunch = launchedAtLogin(arguments);
  if (loginLaunch) loginLaunchSession.beginSilentStart();
  logPipeline(
    'boot',
    'QCopy client starting os=${Platform.operatingSystem} '
        'osVersion=${Platform.operatingSystemVersion} '
        'loginLaunch=$loginLaunch '
        'logFile=${logFile ?? "<console only>"}',
  );

  // Opt-in GlitchTip smoke test: build with
  // --dart-define=QCOPY_GLITCHTIP_SELF_TEST=true --dart-define-from-file=.env.local
  // to emit one synthetic error and exit before any window is created.
  if (const bool.fromEnvironment('QCOPY_GLITCHTIP_SELF_TEST')) {
    logPipeline('glitchtip.selftest', 'emitting synthetic error');
    await captureReportingError(
      Exception('QCopy client GlitchTip app smoke error'),
    );
    await closeErrorReporting();
    exit(0);
  }

  final isDesktop = Platform.isWindows || Platform.isMacOS;
  if (isDesktop) {
    await _initDesktopWindow();
    await _initDesktopNotifier();
    // 2026-12 之前写下的自启项不带登录开关：补上，下一次开机才是静默的。
    // Not awaited: it decides the NEXT login's behaviour, not this boot's.
    unawaited(_ensureSilentLoginStart());
  }
  if (Platform.isAndroid) unawaited(_initAndroidPhoneEdgeToEdge());

  // Not const: the overrides list replaces the kernel's placeholder
  // connection-status stream with the live session stream (US-T11 AC2/AC3)
  // and must be built at startup, outside the const scope.
  runApp(
    ProviderScope(
      overrides: connectionStatusOverrides(),
      child: const QCopyApp(),
    ),
  );
}

/// FR-3 mobile glass shell: edge-to-edge on PHONES, on every Android
/// release. Android 15+ forces it at targetSdk 35 anyway (the status and
/// nav bars draw over the app); opting in explicitly makes older releases
/// behave the same, so the shell's inset handling has ONE model. Larger
/// touch hosts (the tablet rail band) keep whatever the release defaults to.
Future<void> _initAndroidPhoneEdgeToEdge() async {
  try {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final logicalWidth = view.physicalSize.width / view.devicePixelRatio;
    if (logicalWidth >= kQCopyShellTabletBreakpoint) return;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ));
    logPipeline('boot', 'edge-to-edge armed (phone host, ${logicalWidth}dp)');
  } on Object catch (e, st) {
    logPipelineError('boot.edgeToEdge', e, st);
  }
}

/// Resident window semantics (UI design §4.2): close hides to tray; quit
/// goes through the tray menu.
Future<void> _initDesktopWindow() async {
  try {
    // The persisted choice must reach the notifier before any close can
    // happen — the listener below reads it, and it is the only reader.
    minimizeToTraySetting.value = await windowPreferences.loadMinimizeToTray();
    await windowManager.ensureInitialized();
    // Windows ONLY: the plugin creates its ITaskbarList COM object here, and
    // `setSkipTaskbar` (the ⌘K strip hides the taskbar entry) dereferences it
    // unconditionally — without this call, summoning the strip was an
    // access-violation crash (0xc0000005) 1s after Ctrl+K. The macOS runner
    // never hit that path and keeps its own boot sequence untouched.
    if (Platform.isWindows) {
      await windowManager.waitUntilReadyToShow();
    }
    // Liquid-glass B (T-10): the main window is frameless — the unified
    // title bar inside the panel replaces the system chrome.
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    await windowManager.setSize(_kDefaultWindowSize);
    // 液态玻璃 B (2026-12): frameless window — the unified in-app title bar
    // (48px, page title + round window buttons) replaces the native one on
    // every desktop surface. The ⌘K strip path already ran hidden-titlebar
    // sessions; restyleMain must now restore HIDDEN, not normal.
    try {
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
      // 液态玻璃 B (2026-12-17): fully frameless. `hidden` alone keeps an
      // 8px invisible resize inset around the client (window_manager's
      // NCCALCSIZE branch), so the sheet's rounded corners sat INSIDE an
      // outer square window rim — the double-corner artifact. setAsFrameless
      // zeroes that client inset while keeping WS_THICKFRAME, so edge
      // resizing still works (window_manager leaves hit-testing to
      // DefWindowProc when resizable).
      await windowManager.setAsFrameless();
    } on Object {
      // Headless / unsupported — the native title bar stays.
    }
    // 液态玻璃 B (2026-12): the window clear color must be OPAQUE on the
    // main surface. A transparent clear color (left over by a ⌘K strip
    // session or set by default on some runner paths) puts the whole
    // Flutter surface into per-pixel-alpha composition — on the Windows
    // runner that rendered EVERYTHING at ~60% alpha over the black HWND
    // backdrop: the reported 「灰蒙蒙的一片」. The main window paints the
    // aurora full-bleed; it never wants a see-through clear color.
    if (Platform.isWindows) {
      await windowManager.setBackgroundColor(Colors.black);
    }
    await windowManager.setTitle('QCopy');
    await windowManager.setPreventClose(true);
    windowManager.addListener(_ResidentWindowListener());
    // Read the flag back from the NATIVE side: a preventClose that never
    // reached the window delegate is exactly 「✕ quits the resident app」, and
    // the Dart-side call alone cannot tell those two apart.
    final nativePreventClose = await windowManager.isPreventClose();
    logPipeline(
        'boot',
        'window manager ready (close hides to tray='
            '${minimizeToTraySetting.value} nativePreventClose=$nativePreventClose)');
    // TEMP diagnostic (strip verification): what the window_manager actually
    // sees at boot.
    final diagVisible = await windowManager.isVisible();
    final diagBounds = await windowManager.getBounds();
    logPipeline(
        'boot.window.diag',
        'visible=$diagVisible bounds=${diagBounds.left},${diagBounds.top} '
            '${diagBounds.width}x${diagBounds.height}');
  } catch (e, st) {
    // Headless / unsupported environment — skip window setup.
    logPipelineError('boot.window', e, st);
  }
}

/// 把指向当前 exe 的旧自启条目补成「静默启动」命令 (2026-12)。
///
/// 2026-12 之前的版本只把 exe 路径写进 Run 键 / LaunchAgent，runner 无从
/// 判断这是登录项拉起 —— 不补的话，升级后的第一次开机照旧弹窗。启动时
/// 自愈一次：只升级本来就是这个 exe 的条目（调试包不会改写正式版的
/// 登录项），关着则不动。任何失败只记日志：它影响的是下一次开机，不该
/// 拖累这一次启动。
Future<void> _ensureSilentLoginStart() async {
  // The host → service choice lives in autostartProvider; a throwaway
  // container reads it without a second copy of that ternary here.
  final container = ProviderContainer();
  try {
    final updated = await container
        .read(autostartProvider)
        .ensureCurrentCommand(executablePath: Platform.resolvedExecutable);
    if (updated) {
      logPipeline(
          'boot.autostart', 'login entry updated → silent start next login');
    }
  } catch (e, st) {
    logPipelineError('boot.autostart', e, st);
  } finally {
    container.dispose();
  }
}

/// Initializes local_notifier for the desktop notification arm (T-18 / T-45).
///
/// Windows needs the setup handshake before the first Toast; on macOS the
/// plugin resolves to a local flag, so the same call keeps both hosts on one
/// code path.
Future<void> _initDesktopNotifier() async {
  try {
    if (Platform.isWindows) {
      // The shortcut carries the AUMID the taskbar/Toast identity resolves
      // through; a stale one (exe moved/renamed) must go before the plugin's
      // requireCreate pass so it is rebuilt against THIS exe.
      await WindowsStartMenuShortcut(
        appName: 'QCopy',
        currentExePath: Platform.resolvedExecutable,
        resolveBaseDir: getApplicationSupportDirectory,
      ).ensureTargetsCurrentExe();
    }
    await localNotifier.setup(appName: 'QCopy');
    logPipeline('boot', 'windows toast centre initialised');
  } catch (e, st) {
    // Headless / plugin unavailable — notifications degrade to no-ops.
    logPipelineError('boot.toasts', e, st);
  }
}

/// Hides the window on close instead of destroying the app — gated by the
/// 「点击关闭最小化到托盘」setting ([minimizeToTraySetting]): when the user
/// turns it off, the close button really quits (window destroy → app exit).
class _ResidentWindowListener implements WindowListener {
  @override
  void onWindowClose() {
    logPipeline('window.close',
        'resident listener fired (hide=${minimizeToTraySetting.value})');
    if (minimizeToTraySetting.value) {
      windowManager.hide();
      // 收进托盘 = 常驻态：Dock 图标一并收起，托盘是唯一入口。
      unawaited(dockIcon.setVisible(false));
    } else {
      // 「✕ 真的退出」: destroy, then leave deliberately. The macOS runner
      // answers applicationShouldTerminateAfterLastWindowClosed with false —
      // that is what lets the RESIDENT path survive ✕ at all — so closing the
      // last window no longer ends the process on its own.
      unawaited(windowManager.destroy().whenComplete(() => exit(0)));
    }
  }

  @override
  void onWindowFocus() {}

  @override
  void onWindowBlur() {
    // The summon itself hides/shows the window and those calls emit blur on
    // Windows — dismissing here would pop the panel it is still assembling
    // (2026-10-31 Ctrl+K: the strip came back showing the page beneath).
    // Windows-only: the macOS arm hides atomically without a stray blur, so
    // its dismissal behaviour stays exactly as before.
    if (Platform.isWindows && panelWindowSession.summoning) return;
    // D-F03: the history popup is a summon surface — it dismisses when focus
    // leaves (Esc / click elsewhere / blur). Other routes stay open.
    // #7: read the top route from the observer — the popUntil idiom in
    // topRouteName (routes.dart) pops the whole stack, so it must never run
    // against the live shell.
    final navigator = appNavigatorKey.currentState;
    if (navigator != null && shellRouteTracker.topRouteName == Routes.history) {
      // Paste 版式 (2026-10): the dismissal also un-stages the bottom-strip
      // frame — a blurred strip is dismissed, not parked. The route pops only
      // AFTER the window is actually hidden (2026-11 「收起后闪一下主窗口」
      // ×2): popping first repaints the chat home inside the still-visible
      // strip for the slide-out's whole 280ms. `false` = a re-summon
      // interrupted the dismissal — the strip is being re-used, pop nothing.
      unawaited(() async {
        final dismissed = await panelWindowSession.restoreAndHide();
        if (!dismissed) return;
        // …and the route goes with it: a hidden strip must never resurface as
        // a full page (Dock/reopen lands on the chat home instead).
        dismissHistorySurface();
        // 常驻态（2026-10）：窗口全部隐藏后 Dock 里不再展示 QCopy。
        unawaited(dockIcon.setVisible(false));
      }());
    }
  }

  @override
  void onWindowMaximize() {}

  @override
  void onWindowUnmaximize() {}

  @override
  void onWindowMinimize() {}

  @override
  void onWindowRestore() {
    // A restore while resident (window hidden / strip dismissed) is exactly
    // a flash source — 2026-11 收起闪主窗 investigation logging.
    logPipeline('window.event', 'restore');
  }

  @override
  void onWindowResize() {}

  @override
  void onWindowResized() {}

  @override
  void onWindowMove() {}

  @override
  void onWindowMoved() {}

  @override
  void onWindowEnterFullScreen() {}

  @override
  void onWindowLeaveFullScreen() {}

  @override
  void onWindowEvent(String eventName) {
    // Every native window event lands here — the strip dismissal must be
    // flash-free by construction, so any unexpected show/focus/restore
    // between close and hide is diagnosable from the log. The resize/move
    // family is skipped: a drag would flood the file with hundreds of lines.
    if (const {
      'resize',
      'resized',
      'move',
      'moved',
    }.contains(eventName)) return;
    logPipeline('window.event', eventName);
  }

  @override
  void onWindowDocked() {}

  @override
  void onWindowUndocked() {}
}
