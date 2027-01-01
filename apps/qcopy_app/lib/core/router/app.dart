/// Root widget for the QCopy mobile shell.
///
/// Wires the Clay Trust mobile themes ([QCopyTheme]), l10n delegates
/// ([AppLocalizations]) and the five-route table (UI design §2.1) into a
/// [MaterialApp]. The [StartupGate] below `home` branches the first launch
/// by pairing state (AC-T25-2).
///
/// T-34: the builder mounts the receive-pipeline UI surfaces above the
/// Navigator — the notification-tap deep-link ([NotificationTapRouter]) and
/// the foreground light toast ([BroadcastToastHost]) — and installs the
/// localized notification copy into [broadcastLabelsProvider]. The derived
/// stream providers degrade to AsyncError while the session-config seams
/// are still placeholders (pre-integration, same convention as T-28), so
/// the shell renders normally in tests and before full wiring.
///
/// AC-T25-3: theme tokens applied (no hardcoded HEX).
/// AC-T25-4: all user-visible strings sourced from ARB (no literals).
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/core/di/platform_providers.dart'
    show isDesktopHostProvider;
import 'package:qcopy_app/core/shell/mobile_shell.dart'
    show mobilePushRoute, mobileTabRoute;
import 'package:qcopy_app/platform/desktop/dock_icon.dart';
import 'package:window_manager/window_manager.dart';
import 'package:qcopy_app/core/di/sync_providers.dart'
    show sessionEventsProvider;
import 'package:qcopy_app/core/shell/shell_scaffold.dart';
import 'package:qcopy_app/services/sync_session.dart'
    show SessionEvent, SessionKeyUnavailable, SessionRevoked;
import 'package:qcopy_app/core/di/share_providers.dart'
    show scaffoldMessengerKeyProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/core/router/window_shell.dart';
import 'package:qcopy_app/features/files/file_list_page.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/history/popup/history_popup_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/queue/queue_page.dart';
import 'package:qcopy_app/features/onboarding/onboarding_page.dart';
import 'package:qcopy_app/features/revoked/revoked_page.dart';
import 'package:qcopy_app/features/assistant/assistant_search_page.dart';
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart'
    show settingsLocaleProvider, themeModeProvider;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/presentation/shared/widgets/broadcast_toast.dart';
import 'package:qcopy_app/presentation/shared/widgets/notification_tap_router.dart';
import 'package:qcopy_app/services/mobile_broadcast_service.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

// User-selected theme mode + language override live in the settings module
// since T-36 (the settings page is their only writer — desktop §5.2
// pattern); the shell only watches them below.

/// The app's navigator key.
///
/// Surfaces above the Navigator (notification-tap router) drive navigation
/// through this key; tests inject their own.
final appNavigatorKey = GlobalKey<NavigatorState>();

/// Pops the ⌘K summon surface off the route stack.
///
/// The strip HIDES its window on Esc / blur / copy — hiding alone used to
/// leave `/history` pushed, so the next Dock/reopen revealed the resident
/// window with the panel rendered as a full page (用户 2026-10: 「历史弹窗
/// 永远都是 paste 的样式，点 dock 进入的是聊天主页」). Popping at hide time
/// puts the stack back on the real surface (the assistant home), and the next
/// summon pushes a FRESH panel straight into the strip. Idempotent: it only
/// acts when the history surface is actually on top.
///
/// [navigatorKey] / [topRouteName] are the app globals; tests inject their
/// own harness.
void dismissHistorySurface({
  GlobalKey<NavigatorState>? navigatorKey,
  String? Function()? topRouteName,
}) {
  final navigator = (navigatorKey ?? appNavigatorKey).currentState;
  final String? Function() readTop =
      topRouteName ?? () => shellRouteTracker.topRouteName;
  if (navigator == null || readTop() != Routes.history) return;
  navigator.pop();
}

/// The terminal verdict a session-event state change must route on, or null
/// when nothing may be pushed (US-T08 AC8/AC9, BR-T08).
///
/// Pure decision — no Navigator access — so the `/revoked` redirect policy
/// is unit-testable. Returns the [SessionRevoked] / [SessionKeyUnavailable]
/// to act on, or null when:
///   * the state is loading — never a verdict. Rebuilding the session
///     (pairing-done re-arm, revoked-page 重试连接) makes Riverpod replay
///     the PREVIOUS event inside the new loading state
///     (`StreamProviderElement.create` → `asyncTransition(AsyncLoading(),
///     seamless: false)` keeps the last value). That is history: acting on
///     it bounced a freshly restored device straight back to /revoked
///     (2026-11-29), and the rebuild lands AFTER the re-arm returns, so
///     route order alone cannot keep it out.
///   * the state carries no terminal verdict, or
///   * the visible route already is a pairing surface (gate / revoked /
///     guide): the event is being handled there, never stack a second one.
SessionEvent? revokedRedirectFor(
  AsyncValue<SessionEvent> state, {
  required String? topRouteName,
}) {
  if (state.isLoading) return null;
  final event = state.valueOrNull;
  if (event is! SessionRevoked && event is! SessionKeyUnavailable) return null;
  const inPairingSurface = {
    Routes.boot,
    Routes.revoked,
    Routes.pairingGuide,
  };
  if (inPairingSurface.contains(topRouteName)) return null;
  return event;
}

/// Mirrors the shell navigator's route stack non-destructively (#7).
///
/// The shell needs the visible route name to decide whether a session event
/// may navigate (pairing surfaces suppress the redirect), but
/// `NavigatorState` exposes no current-route getter, and the
/// popUntil-with-false-predicate walk (`topRouteName` in routes.dart) actually
/// POPS every non-matching route on this Flutter version (`NavigatorState
/// .popUntil` calls `pop()` in its loop) — which is exactly what silenced the
/// #7 revocation redirect: the walk emptied the navigator right before
/// `pushNamed('/revoked')`. This observer mirrors push/pop/replace/remove
/// instead; it is mounted via `MaterialApp.navigatorObservers` below.
///
/// The singleton survives across runs (same idiom as [appNavigatorKey]); a
/// freshly mounted navigator is detected on its first push — disposed routes
/// from a previous run carry `navigator == null` — and the stale entries are
/// dropped before the new route is recorded.
final shellRouteTracker = ShellRouteTracker();

/// The route-stack observer behind [shellRouteTracker].
///
/// Scheme E (2026-10): the observer is also a [ChangeNotifier] — every stack
/// mutation notifies, and the shell rail derives its selected tab from
/// [topRouteName] through it (no shadow selection state: pairing / revoked /
/// history surfaces automatically clear the rail).
///
/// Notifications are DEFERRED to the end of the frame: `didPush`/`didPop`
/// fire while the Navigator is mid-build (initial-route mount, the startup
/// gate's redirect), and a listener calling markNeedsBuild in that window is
/// a framework assertion. Post-frame delivery keeps the rail exactly one
/// frame behind the stack — invisible at 60fps, and `ensureVisualUpdate`
/// guarantees the follow-up frame for out-of-frame intents (tray/hotkey).
class ShellRouteTracker extends NavigatorObserver with ChangeNotifier {
  final List<Route<dynamic>> _stack = <Route<dynamic>>[];

  /// Name of the topmost route, or null while no route is mounted.
  String? get topRouteName => _stack.isEmpty ? null : _stack.last.settings.name;

  int _lastIndexOf(Route<dynamic> route) =>
      _stack.lastIndexWhere((r) => identical(r, route));

  void _scheduleNotify() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (hasListeners) notifyListeners();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.removeWhere((r) => !identical(r.navigator, route.navigator));
    _stack.add(route);
    _scheduleNotify();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final index = _lastIndexOf(route);
    if (index >= 0) _stack.removeAt(index);
    _scheduleNotify();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final index = _lastIndexOf(route);
    if (index >= 0) _stack.removeAt(index);
    _scheduleNotify();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _lastIndexOf(oldRoute);
    if (index < 0) return;
    if (newRoute == null) {
      _stack.removeAt(index);
    } else {
      _stack[index] = newRoute;
    }
    _scheduleNotify();
  }
}

/// The app's tab destinations — the pages the desktop rail and the FR-3
/// mobile tab bar (`kMobileTabRoutes`, in core/shell/mobile_shell.dart)
/// switch between, in the same order.
const Map<String, WidgetBuilder> _tabPages = {
  Routes.assistant: _assistantPage,
  Routes.files: _filesPage,
  // 已收藏 (2026-12): a tab of its own — the same list page with its slice
  // fixed to the favorited clips.
  Routes.favorites: _favoritesPage,
  // 传输队列 (2026-12 同步大小限制): oversized captures awaiting a user
  // decision; the 传输队列 tab lands here.
  Routes.transferQueue: _queuePage,
};

Widget _assistantPage(BuildContext context) => const AssistantPage();
Widget _filesPage(BuildContext context) => const FileListPage();
Widget _favoritesPage(BuildContext context) =>
    const FileListPage(category: FileCategoryNav.favorite);
Widget _queuePage(BuildContext context) => const QueuePage();
Widget _settingsPage(BuildContext context) => const SettingsPage();

Widget _assistantSearchPage(BuildContext context) => const AssistantSearchPage();

/// `/history` summon strip route — NO Material page transition.
///
/// 2027-01-01 「启动历史弹窗时中间区域先闪主窗」根因之一：默认
/// `MaterialPageRoute` 在 forward 的 300ms 内强制 overlay entry `opaque=false`
/// （Flutter `TransitionRoute._handleStatusChanged`），而 `SummaryPanelPage`
/// 的 Scaffold 又是透明的 —— 条窗一显示，下面的设置页/聊天页就被画在
/// 正在淡入的历史卡片背后，直到转场结束才消失。
///
/// 这里把路由转场设为 0 时长并 `opaque: true`：Flutter 在 `Duration.zero`
/// 下同步把 controller 置为 completed → `opaque` 立即为 true → 下层路由
/// 从第一帧起就不进 Overlay 绘制树（`maintainState` 默认 true 保留其状态）。
/// 条面的滑入/淡入只由 `SummaryPanelPage` 自己的 `_enterController` 负责，
/// 铺在 aurora 之上而不是主页面之上；收起也在窗口隐藏后瞬时 pop，无反向残影。
class HistoryStripRoute extends MaterialPageRoute<void> {
  HistoryStripRoute({
    required RouteSettings settings,
    required VoidCallback onClose,
    WidgetBuilder? builder,
  }) : super(
          settings: settings,
          builder: builder ?? (_) => HistoryPopupPage(onClose: onClose),
        );

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  bool get opaque => true;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      child;
}

/// The top-level MaterialApp for QCopy mobile.
class QCopyApp extends ConsumerWidget {
  /// Constructs the app. Typically wrapped in a [ProviderScope] by main().
  const QCopyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // US-T08 AC8/AC9 · BR-T08: revocation and lost-key events must land on
    // /revoked from any surface — nothing used to navigate there. A fingerprint
    // mismatch deliberately stays on the settings banner (UI §6.4), so only the
    // two terminal events route. While the pairing flow is already on screen
    // (guide / scan / revoked itself) the event is surfaced there, not stacked.
    // Must stay in build(): LayoutBuilder's callback runs during layout, where
    // Riverpod rejects ref.listen (debugDoingBuild assertion).
    ref.listen(sessionEventsProvider, (previous, next) {
      // #7: non-destructive visibility check — the popUntil idiom in
      // topRouteName (routes.dart) pops the whole stack, so the tracker
      // observer mounted on the MaterialApp below is the source of truth.
      final current = shellRouteTracker.topRouteName;
      final event = revokedRedirectFor(next, topRouteName: current);
      if (event == null) return;
      final navigator = appNavigatorKey.currentState;
      if (navigator == null) return;
      logPipeline('router.revoked',
          '${event.runtimeType} on $current → ${Routes.revoked}');
      navigator.pushNamed(Routes.revoked);
    });

    // One theme set for every platform: the *density* follows the window
    // width (style guide §11) — a phone-shaped viewport gets the compact
    // scale, a wide one the desktop scale. The platform never forks the look.
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= kQCopyWideBreakpoint;
        return _buildApp(desktop, ref);
      },
    );
  }

  /// Assembles the [MaterialApp] for the resolved density. Pure widget
  /// construction — only `ref.read` inside (no listen).
  Widget _buildApp(bool desktop, WidgetRef ref) {
    final phoneHost = !ref.read(isDesktopHostProvider);
    // D-F03: the popup is a summon surface — closing / copying hides the
    // window AND pops the route, so the hidden strip can never resurface as
    // a full page. The hide is AWAITED before the pop so popping never
    // repaints the chat home while the strip is still on screen.
    Future<void> closeHistory() async {
      try {
        await windowManager.hide();
      } catch (_) {
        // Headless / unsupported — pop anyway.
      }
      dismissHistorySurface();
      unawaited(dockIcon.setVisible(false));
    }

    return MaterialApp(
      navigatorKey: appNavigatorKey,
      // PM 决议①: foreground share feedback fires SnackBars from share-intent
      // callbacks through this key (no BuildContext available there). The key
      // object is stable per container, so read() in build is safe.
      scaffoldMessengerKey: ref.read(scaffoldMessengerKeyProvider),
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      // No debug banner over the phone shell (and its desktop preview): the
      // FR-3 chrome fills the top-right corner the banner sits on.
      debugShowCheckedModeBanner: !phoneHost && !kQCopyForceMobileShell,
      theme: desktop ? QCopyTheme.desktopLightTheme : QCopyTheme.lightTheme,
      darkTheme: desktop ? QCopyTheme.desktopDarkTheme : QCopyTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: ref.watch(settingsLocaleProvider),
      // #7: the shell listener reads the visible route from this observer
      // (see [shellRouteTracker] — topRouteName pops, so it is unusable).
      // FlutterSmartDialog.observer lets an open popup close with the route
      // underneath it (the assistant search dialog).
      navigatorObservers: [shellRouteTracker, FlutterSmartDialog.observer],
      // FR-3 (mobile glass shell): the four tab destinations of a PHONE host
      // ride the 150ms fade ([mobileTabRoute], 03-设计规范 §9) — resolved by
      // `onGenerateRoute` below, so they are absent from this map there (a
      // `routes` entry always wins over the generator). Every other host
      // and every other page keeps the stock MaterialPageRoute.
      routes: {
        // FR-3: on a PHONE host /settings pushes via the sequenced dip
        // (mobilePushRoute, onGenerateRoute below) and the tabs ride the
        // 150ms fade — instead of a stock zoom between two glass motions
        // (2026-12-20 用户反馈「进入设置页和退出设置页的效果特别奇怪」).
        if (!phoneHost) Routes.settings: (_) => const SettingsPage(),
        Routes.revoked: (_) => const RevokedPage(),
        // Routes.history 由 onGenerateRoute 的 HistoryStripRoute 提供
        // （零转场 + opaque，防止下层页面透进透明条窗）。
        Routes.pairingGuide: (_) => const PairingGuidePage(),
        Routes.onboarding: (_) => const OnboardingPage(),
        if (!phoneHost) ..._tabPages,
      },
      onGenerateRoute: (settings) {
        if (settings.name == Routes.history) {
          return HistoryStripRoute(
            settings: settings,
            onClose: closeHistory,
          );
        }
        if (!phoneHost) return null;
        final builder = settings.name == Routes.settings
            ? _settingsPage
            : settings.name == Routes.assistantSearch
                ? _assistantSearchPage
                : _tabPages[settings.name];
        final pushed =
            settings.name == Routes.settings ||
                settings.name == Routes.assistantSearch;
        return builder == null
            ? null
            : pushed
                // Pushed chrome page: the sequenced dip
                // ([mobilePushRoute]) — the covered tab dissolves
                // first, then the page materialises over the bare
                // aurora (2026-12-20 device recording: a plain fade
                // stacked the settings rows and the chat bubbles in
                // the same frames).
                ? mobilePushRoute(builder: builder, settings: settings)
                : mobileTabRoute(builder: builder, settings: settings);
      },
      home: const StartupGate(),
      // The assistant search popup is a SmartDialog, which needs its host
      // mounted above the Navigator (and below Localizations/Theme, which is
      // exactly where MaterialApp.builder runs).
      //
      // Scheme E: the persistent two-pane shell wraps the Navigator INSIDE
      // the window-intent layer — tray/hotkey intents keep working over the
      // shell, and the shell passes through untouched below the 480 band.
      builder: FlutterSmartDialog.init(
        builder: (context, child) {
          _scheduleNotificationLabelSync(context, ref);
          return WindowIntentShell(
            navigatorKey: appNavigatorKey,
            topRouteName: () => shellRouteTracker.topRouteName,
            child: QCopyDesktopShell(
              routeListenable: shellRouteTracker,
              topRouteName: () => shellRouteTracker.topRouteName,
              navigatorKey: appNavigatorKey,
              child: NotificationTapRouter(
                navigatorKey: appNavigatorKey,
                child:
                    BroadcastToastHost(child: child ?? const SizedBox.shrink()),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Installs the current locale's notification copy into the receive
  /// pipeline (the service is plain Dart with no BuildContext).
  ///
  /// Deferred to a post-frame callback: Riverpod forbids modifying a
  /// provider while the tree is building. Write-if-title-changed keeps the
  /// no-op cheap; the provider has no listeners, so it never rebuilds
  /// anything. [l10n] is captured before the callback — resolvers are
  /// plain objects and stay valid after unmount.
  void _scheduleNotificationLabelSync(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    if (ref.read(broadcastLabelsProvider).fileTitle ==
        l10n.notificationFileTitle) {
      return;
    }
    final labels = BroadcastNotificationLabels(
      fileTitle: l10n.notificationFileTitle,
      fileBody: (name, size, device) =>
          l10n.notificationFileBody(name, size, device),
      summaryTitle: (count) => l10n.notificationSummaryTitle(count),
      summaryBody: (names) =>
          l10n.notificationSummaryBody(names.take(3).join('、')),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(broadcastLabelsProvider.notifier).state = labels;
    });
  }
}
