/// The mobile glass shell (液态玻璃 B FR-3).
///
/// Source of truth: the design kit `qcopy-glass-kit.css` — the base rules
/// `.mnav` / `.tabbar` / `.tbsearch` / `.composer.mob` and the
/// `.frame.mobile` overrides. Structure (kit `.frame.mobile`):
///
///   ┌──────────────────────────────────┐
///   │ [●已连接]        标题             │  ← top chrome ROW (transparent):
///   ├──────────────────────────────────┤     the hub status pill and the
///   │                                  │     capsule title, each in its
///   │             page content         │     place over the page — NO
///   │      (scrolls FULL-BLEED under   │     search button (one search
///   │       the chrome, kit `.pages`)  │     entry: the bottom-right circle)
///   │                                  │
///   │  [ +  输入文字…            (↑) ]  │  ← composer (chat page owns it)
///   │  (💬)  (📁)  (⭐)  (📤)      (🔍)  │  ← tab bar + droplet + search FAB
///   └──────────────────────────────────┘
///
/// Behaviour notes:
///   * Tab switching is a ROUTE operation — `pushNamedAndRemoveUntil(target,
///     (_) => false)`: the whole stack is replaced, exactly ONE route stays
///     (04-UI设计 §3.1「标签栏内切换无路由堆栈」). The system back key on a
///     tab page is therefore the root's back (「首次返回=最小化」), never a
///     jump to an earlier tab. The four tab routes ride a 150ms fade on a
///     phone host ([mobileTabRoute], 03-设计规范 §9「页面切换」).
///   * Pushed non-tab routes (viewer, pairing, onboarding…) render
///     full-window with the chrome unmounted. Settings is the exception:
///     the kit keeps the chrome there (title in the capsule, tab bar with
///     no droplet — shot t-C mobile settings); it is PUSHED over its tab,
///     so back returns to that tab.
///   * The capsule title follows the iOS large-title pattern (kit `.mtitle`
///     / `.ltitle`): hidden while the page sits at its top (the page shows
///     its own 34px large title inside the scrolling content), fading in
///     once the page scrolls past 44px. Chat is pinned to the newest
///     message, so it is always "scrolled"; settings has no large title.
///   * Edge-to-edge (Android 15+ forces it at targetSdk 35): every fixed
///     offset rides on the matching system inset, and the page subtree gets
///     the padding STRIPPED so descendants (SafeArea, ListView slivers) do
///     not apply it a second time.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/core/glass/glass_material_spec.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/mobile_tab_store.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart'
    show transferQueueControllerProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show
        connectionRetryProvider,
        liveConnectionStatusProvider,
        openConnectionDetailSheet;
import 'package:qcopy_app/presentation/shared/glass/glass_effects.dart'
    show GlassDroplet;
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show ConnectionState;

/// The tab destinations of the mobile shell, in bar order (PRD AS-2:
/// 聊天 / 文件 / 已收藏 / 传输队列, default 聊天).
const List<String> kMobileTabRoutes = [
  Routes.assistant,
  Routes.files,
  Routes.favorites,
  Routes.transferQueue,
];

/// Page transition duration of a tab switch (03-设计规范 §9: 150ms ease-out
/// fade, at most 8px travel).
const Duration kMobileTabFadeDuration = Duration(milliseconds: 150);

/// Builds a tab destination route for a phone host: the 150ms fade + 8px
/// rise (03-设计规范 §9). Honours the system reduced-motion setting
/// (03 §9.3, best practice).
///
/// When a route is PUSHED on top of a tab (settings, pairing guide), the tab
/// page dissolves on the first 40% of the push timeline ([mobilePushRoute]
/// materialises only afterwards). Two content pages must never cross-fade —
/// the 2026-12-20 device recording showed the settings rows and the chat
/// bubbles stacked in the same frames (用户「进入/退出设置页效果特别奇怪」).
/// Tab switches replace the flat stack, so their secondary never animates
/// and this stays the plain §9 fade.
PageRoute<void> mobileTabRoute({
  required WidgetBuilder builder,
  required RouteSettings settings,
}) {
  return PageRouteBuilder<void>(
    settings: settings,
    transitionDuration: kMobileTabFadeDuration,
    reverseTransitionDuration: kMobileTabFadeDuration,
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final t = Curves.easeOut.transform(animation.value);
      final covered = Curves.easeOut.transform(
        (secondaryAnimation.value / 0.4).clamp(0.0, 1.0),
      );
      return Opacity(
        opacity: t * (1 - covered),
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - t)),
          child: child,
        ),
      );
    },
  );
}

/// Builds a PUSHED phone route (settings): a sequenced dip through the
/// shell aurora. The covered tab dissolves on the first 40% of the timeline
/// ([mobileTabRoute]'s secondary fade), then this page materialises on the
/// remaining 60% with the ≤8px rise — the two contents never share a frame
/// with meaningful alpha. 250ms = a §9 duration token; pop retraces the
/// same path. Reduced-motion shows it directly.
PageRoute<void> mobilePushRoute({
  required WidgetBuilder builder,
  required RouteSettings settings,
}) {
  return PageRouteBuilder<void>(
    settings: settings,
    transitionDuration: const Duration(milliseconds: 250),
    reverseTransitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final t = Curves.easeOut.transform(
        ((animation.value - 0.4) / 0.6).clamp(0.0, 1.0),
      );
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - t)),
          child: child,
        ),
      );
    },
  );
}

/// The mobile glass shell. Wraps the Navigator the same way the desktop
/// sheet shell does; pushed non-tab routes render full-window.
class MobileShell extends ConsumerStatefulWidget {
  /// Constructs the shell.
  const MobileShell({
    required this.routeListenable,
    required this.topRouteName,
    required this.navigatorKey,
    required this.child,
    super.key,
  });

  /// Route-stack change source (drives the title / chrome visibility).
  final Listenable routeListenable;

  /// Reads the topmost route name.
  final String? Function() topRouteName;

  /// Root navigator the tab switches drive.
  final GlobalKey<NavigatorState> navigatorKey;

  /// The Navigator subtree.
  final Widget child;

  @override
  ConsumerState<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends ConsumerState<MobileShell>
    with WidgetsBindingObserver {
  /// The persisted tab (AC-2). 0 until the store answers.
  int _persistedIndex = 0;
  bool _persistedLoaded = false;
  bool _persistedApplied = false;

  /// The user picked a tab before the store answered — the stored value is
  /// stale and must not steer the startup landing.
  bool _userPicked = false;

  /// Capsule-title reveal (kit `.frame.scrolled`), scoped to the route whose
  /// scroll produced it so a tab switch always starts unrevealed.
  bool _scrolled = false;
  String? _scrolledRoute;

  /// Whether the soft keyboard was up at the previous metrics change.
  bool _imeWasUp = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(() async {
      final index = await ref.read(mobileTabStoreProvider).read();
      if (!mounted) return;
      setState(() {
        _persistedIndex = index;
        _persistedLoaded = true;
      });
    }());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Logs the window metrics every time the soft keyboard opens or closes —
  /// the numbers behind a「输入舱悬在键盘上方」report (2026-12-19): the IME
  /// inset the platform reports, next to the navigation inset and the view
  /// size. If the inset is larger than the keyboard that is visibly on
  /// screen, the input method's window carries a transparent strip of its
  /// own — nothing the app lays out.
  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final view = View.of(context);
    final imeUp = view.viewInsets.bottom > 0;
    if (imeUp == _imeWasUp) return;
    _imeWasUp = imeUp;
    String dp(double px) => (px / view.devicePixelRatio).toStringAsFixed(1);
    logPipeline(
      'shell.ime',
      '${imeUp ? 'up' : 'down'}'
          ' imeInset=${dp(view.viewInsets.bottom)}dp'
          ' navInset=${dp(view.viewPadding.bottom)}dp'
          ' view=${view.physicalSize.width.toStringAsFixed(0)}'
          'x${view.physicalSize.height.toStringAsFixed(0)}px',
    );
  }

  /// The page's outermost vertical scroller crossed the reveal threshold.
  /// `depth == 0` keeps nested viewports (chip rows, tile carousels) out.
  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical || notification.depth != 0) {
      return false;
    }
    if (notification is! ScrollUpdateNotification &&
        notification is! ScrollEndNotification) {
      return false;
    }
    final next =
        notification.metrics.pixels > QCopyGlassDimens.mobileTitleRevealScroll;
    if (next != _scrolled) setState(() => _scrolled = next);
    return false;
  }

  /// Replaces the WHOLE stack with [target] (04-UI设计 §3.1「标签栏内切换无
  /// 路由堆栈」): exactly one route stays, so the system back key on a tab
  /// page is the root's back — 「首次返回=最小化」— never a jump to the
  /// previous tab.
  void _replaceStackWith(String target) {
    widget.navigatorKey.currentState?.pushNamedAndRemoveUntil(
      target,
      (route) => false,
    );
  }

  void _selectTab(int index) {
    _userPicked = true;
    if (index != _persistedIndex) {
      _persistedIndex = index;
      unawaited(ref.read(mobileTabStoreProvider).write(index));
    }
    final target = kMobileTabRoutes[index];
    if (widget.topRouteName() == target) return;
    _replaceStackWith(target);
  }

  void _steerToPersisted() {
    if (!mounted) return;
    final target = kMobileTabRoutes[_persistedIndex];
    if (widget.topRouteName() != target) _replaceStackWith(target);
  }

  /// The hub pill opens the stock connection sheet (retry / re-pair). It is
  /// no longer the route into Settings: since 2026-12-20 that is the
  /// top-right icon button.
  void _openStatusSheet() {
    // The shell sits ABOVE the Navigator, so its own context has no
    // Navigator ancestor: every route operation and the sheet itself go
    // through the navigator key.
    final navigator = widget.navigatorKey.currentState;
    final sheetContext = widget.navigatorKey.currentContext;
    if (navigator == null || sheetContext == null) return;
    unawaited(
      openConnectionDetailSheet(
        sheetContext,
        ref,
        onRetry: () => ref.read(connectionRetryProvider)(),
        onRepair: () => navigator.pushNamed(Routes.pairingGuide),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Edge-to-edge: the status bar and the gesture nav bar draw OVER the
    // app, so the chrome offsets ride on the matching system inset.
    final media = MediaQuery.of(context);
    final sysTop = media.padding.top;
    final sysBottom = media.padding.bottom;

    return AnimatedBuilder(
      animation: widget.routeListenable,
      builder: (context, _) {
        final topRoute = widget.topRouteName();
        final isTabRoute = kMobileTabRoutes.contains(topRoute);
        final hasChrome = isTabRoute || topRoute == Routes.settings;

        // AC-2: once the startup gate has settled on the default landing
        // (聊天) and the store says otherwise, steer to the stored tab —
        // exactly once, and never over a tab the user already picked.
        if (!_persistedApplied &&
            _persistedLoaded &&
            !_userPicked &&
            _persistedIndex != 0 &&
            topRoute == Routes.assistant) {
          _persistedApplied = true;
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _steerToPersisted());
        }

        // Every chrome decision derives from the live top route: the chrome
        // swaps its content in the SAME frame the page transition starts —
        // enter/exit settings rides the same 150ms fade as a tab switch
        // (app.dart, 2026-12-20「进入/退出设置页效果特别奇怪」), so a
        // delayed chrome would lag every navigation by two-odd frames.
        final shown = topRoute ?? '';
        final shownIsSettings = shown == Routes.settings;
        final shownTabIndex = kMobileTabRoutes.indexOf(shown);

        // A new route starts unrevealed (kit render(): `scrolled` reset).
        if (topRoute != _scrolledRoute) {
          _scrolledRoute = topRoute;
          _scrolled = false;
        }

        // Chrome routes: the page scroller spans the FULL window under the
        // floating chrome (kit `.pages`), so only the system insets are
        // reserved here — and stripped from the subtree's MediaQuery, or
        // every SafeArea / ListView sliver below would add them again.
        // The Navigator is GlobalKey'd (appNavigatorKey): the subtree
        // survives this wrapper swap with every route's state intact.
        final Widget content = hasChrome
            ? MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                child: Padding(
                  padding: EdgeInsets.only(top: sysTop, bottom: sysBottom),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: widget.child,
                  ),
                ),
              )
            : widget.child;

        final stack = Stack(
          fit: StackFit.expand,
          children: [
            content,
            // The chrome follows the top route one-for-one (see `shown`
            // above): on tab switches and on enter/exit settings the PAGE
            // carries the transition (150ms fade, `mobileTabRoute`), and the
            // chrome content swaps as that fade starts. The chrome never
            // animates on its own — a delayed/dipped chrome lagged every
            // navigation (tried 2026-12-20, reverted).
            if (hasChrome)
              Positioned.fill(
                child: Stack(
                  children: [
                    _TopChrome(
                      sysTop: sysTop,
                      title: _titleFor(shown, l10n),
                      titleVisible: shownIsSettings ||
                          shown == Routes.assistant ||
                          (_scrolled && _scrolledRoute == shown),
                      onOpenStatus: _openStatusSheet,
                      onOpenSettings: () => widget.navigatorKey.currentState
                          ?.pushNamed(Routes.settings),
                      showSettings: !shownIsSettings,
                    ),
                    _BottomChrome(
                      sysBottom: sysBottom,
                      selectedIndex: shownTabIndex,
                      onSelect: _selectTab,
                      // The dedicated mobile search page (2026-12-22 用户决定
                      // 「移动端增加专门的搜索页面处理搜索」): the circle pushes
                      // it — no floating panel, no kept filter.
                      onOpenSearch: () => widget.navigatorKey.currentState
                          ?.pushNamed(Routes.assistantSearch),
                    ),
                  ],
                ),
              ),
          ],
        );
        if (!hasChrome) return stack;
        // Edge-to-edge: on its chrome routes the app owns the system-bar
        // glyphs — dark icons over the light theme, light over dark.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: _systemUiStyle(Theme.of(context).brightness),
          child: stack,
        );
      },
    );
  }
}

/// System-bar style of the mobile chrome routes (the bars themselves stay
/// transparent — see the edge-to-edge setup in main()).
SystemUiOverlayStyle _systemUiStyle(Brightness brightness) {
  final lightTheme = brightness == Brightness.light;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    // Android: the ICON brightness; iOS: the BAR brightness (opposite).
    statusBarIconBrightness: lightTheme ? Brightness.dark : Brightness.light,
    statusBarBrightness: lightTheme ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
    systemNavigationBarIconBrightness:
        lightTheme ? Brightness.dark : Brightness.light,
  );
}

String _titleFor(String? routeName, AppLocalizations l10n) =>
    switch (routeName) {
      Routes.assistant => l10n.shellTabChat,
      Routes.files => l10n.shellTabFiles,
      Routes.favorites => l10n.shellTabFavorites,
      Routes.transferQueue => l10n.shellTabQueue,
      Routes.settings => l10n.settingsTitle,
      // Kit TITLE.search = '聊天' — the search page IS the chat page in its
      // search state (2026-12-22 专门搜索页).
      Routes.assistantSearch => l10n.shellTabChat,
      _ => '',
    };

// ---------------------------------------------------------------------------
// Top chrome (kit `.mnav`)
// ---------------------------------------------------------------------------

enum _MnavSlot { pill, title, settings }

/// Lays the top row out like the kit: the status pill flush left, the
/// settings circle flush right, and the title centred ON THE SCREEN (kit
/// `.mtitle{left:50%}`) with a width that can never reach either side piece.
class _MnavLayout extends MultiChildLayoutDelegate {
  _MnavLayout({required this.gap});

  /// Minimum clearance between the title and a side piece (kit `.mnav` gap).
  final double gap;

  @override
  void performLayout(Size size) {
    final loose = BoxConstraints.loose(size);
    final pill = layoutChild(_MnavSlot.pill, loose);
    positionChild(_MnavSlot.pill, Offset(0, (size.height - pill.height) / 2));
    final settings = layoutChild(_MnavSlot.settings, loose);
    positionChild(
      _MnavSlot.settings,
      Offset(
        size.width - settings.width,
        (size.height - settings.height) / 2,
      ),
    );
    // The settings circle is a zero-size stand-in where it is hidden.
    final side = math.max(pill.width, settings.width) + gap;
    final title = layoutChild(
      _MnavSlot.title,
      BoxConstraints(
        maxWidth: math.max(0, size.width - 2 * side),
        maxHeight: size.height,
      ),
    );
    positionChild(
      _MnavSlot.title,
      Offset((size.width - title.width) / 2, (size.height - title.height) / 2),
    );
  }

  @override
  bool shouldRelayout(_MnavLayout oldDelegate) => oldDelegate.gap != gap;
}

/// The top chrome row (kit `.frame.mobile .mnav`): inset 18, top 14, 44 high
/// — the hub status pill, the capsule title and the settings circle. It
/// carries NO search button (2026-12-19 用户指令「不要顶部的搜索按钮了…
/// 没必要搞这么多搜索按钮」): the floating search circle at the bottom right
/// is the one search entry.
class _TopChrome extends StatelessWidget {
  const _TopChrome({
    required this.sysTop,
    required this.title,
    required this.titleVisible,
    required this.onOpenStatus,
    required this.onOpenSettings,
    required this.showSettings,
  });

  /// System status-bar inset (edge-to-edge).
  final double sysTop;

  /// The page title.
  final String title;

  /// Whether the capsule title is revealed (scroll / chat / settings).
  final bool titleVisible;

  /// Hub pill tap.
  final VoidCallback onOpenStatus;

  /// Settings circle tap.
  final VoidCallback onOpenSettings;

  /// Whether the settings circle is shown (hidden on the settings route).
  final bool showSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Positioned(
      left: QCopyGlassDimens.mobileNavInset,
      right: QCopyGlassDimens.mobileNavInset,
      top: sysTop + QCopyGlassDimens.mobileNavTop,
      height: QCopyGlassDimens.mobileNavHeight,
      child: CustomMultiChildLayout(
        delegate: _MnavLayout(gap: QCopyGlassDimens.mobileNavGap),
        children: [
          LayoutId(
            id: _MnavSlot.pill,
            child: _HubPill(onTap: onOpenStatus),
          ),
          // Kit `.mtitle`: pointer-events none, fades over 250ms.
          LayoutId(
            id: _MnavSlot.title,
            child: IgnorePointer(
              child: Semantics(
                header: true,
                child: AnimatedOpacity(
                  key: const Key('mobile_capsule_title'),
                  opacity: titleVisible ? 1 : 0,
                  duration: QCopyGlassDimens.mobileTitleFade,
                  curve: Curves.easeOut,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    // kit: 17px / 650 / -.01em (Inter ships static weights:
                    // 600 is the nearest cut). Built on the THEME style: the
                    // shell lives above the Navigator, where debug builds
                    // default to WidgetsApp's red-monospace fallback style —
                    // a bare TextStyle would inherit its decorations.
                    style: theme.textTheme.titleMedium!.copyWith(
                      fontSize: QCopyGlassDimens.mobileTitleFontSize,
                      fontWeight: FontWeight.w600,
                      letterSpacing:
                          -0.01 * QCopyGlassDimens.mobileTitleFontSize,
                      height: 1,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Settings as an icon button at the top right (2026-12-20 用户指令
          // 「移动端的设置按钮移出来，放到右上角，设置按钮需要修改为一个
          // icon」). Hidden on the settings route itself — the tab bar or the
          // system back returns from there.
          LayoutId(
            id: _MnavSlot.settings,
            child: showSettings
                ? _GlassCircle(
                    key: const Key('mobile_settings_button'),
                    size: QCopyGlassDimens.mobileCircleSize,
                    radius: QCopyGlassDimens.mobileCircleRadius,
                    spec: GlassMaterialSpec.circle(theme.brightness),
                    semanticsLabel: l10n.settingsTitle,
                    onTap: onOpenSettings,
                    child: Icon(
                      Icons.settings_outlined,
                      size: 20,
                      color: theme.colorScheme.onSurface,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// The hub pill (kit `.g.hubpill.top`): a glass pill — status dot + label —
/// that opens the connection detail sheet.
class _HubPill extends ConsumerWidget {
  const _HubPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    // valueOrNull, not .value: an unpaired / bootstrapping graph degrades to
    // AsyncError by convention and must render as offline, never throw.
    final state = ref.watch(liveConnectionStatusProvider).valueOrNull?.state ??
        ConnectionState.offline;

    final (dot, ring, label) = switch (state) {
      ConnectionState.online => (
          QCopyGlassColors.dotOk,
          QCopyGlassColors.dotOkRing,
          l10n.statusOnline,
        ),
      ConnectionState.reconnecting => (
          QCopyGlassColors.dotWarn,
          QCopyGlassColors.dotWarnRing,
          l10n.statusReconnecting,
        ),
      _ => (
          QCopyGlassColors.dotBad,
          QCopyGlassColors.dotBadRing,
          l10n.statusOffline,
        ),
    };
    final dotSize = QCopyGlassDimens.mobileStatusDotSize;
    final ringWidth = QCopyGlassDimens.mobileStatusDotRing;

    return Semantics(
      button: true,
      label: '${l10n.stripTooltip}, $label',
      child: GlassSurface(
        spec: GlassMaterialSpec.pill(theme.brightness),
        radius: QCopyGlassDimens.mobileHubPillRadius,
        child: Material(
          color: Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('mobile_hub_pill'),
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: SizedBox(
              height: QCopyGlassDimens.mobileHubPillHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: QCopyGlassDimens.mobileHubPillPadH,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Kit `.dot`: 8px disc inside a 3px soft ring.
                    Container(
                      width: dotSize + 2 * ringWidth,
                      height: dotSize + 2 * ringWidth,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ring,
                      ),
                      child: Container(
                        width: dotSize,
                        height: dotSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: dot,
                        ),
                      ),
                    ),
                    const SizedBox(width: QCopyGlassDimens.mobileHubPillGap),
                    Text(
                      label,
                      maxLines: 1,
                      // Theme-based: this pill sits above the Navigator.
                      style: theme.textTheme.bodyMedium!.copyWith(
                        fontSize: QCopyGlassDimens.mobileHubPillFontSize,
                        height: 1,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One round glass button (kit `.g.mcirc`).
class _GlassCircle extends StatelessWidget {
  const _GlassCircle({
    required this.size,
    required this.radius,
    required this.spec,
    required this.onTap,
    required this.child,
    this.semanticsLabel,
    super.key,
  });

  final double size;
  final double radius;
  final GlassMaterialSpec spec;
  final VoidCallback onTap;
  final Widget child;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final button = Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: const CircleBorder(),
        // Kit `.nbtn:hover{background:var(--hover)}` — on touch the press
        // highlight is that wash (按压高光增强 150ms), no ink splash.
        splashColor: Colors.transparent,
        highlightColor: theme.brightness == Brightness.light
            ? QCopyGlassColors.hoverLight
            : QCopyGlassColors.hoverDark,
        onTap: onTap,
        child: SizedBox(width: size, height: size, child: Center(child: child)),
      ),
    );
    return GlassSurface(
      spec: spec,
      radius: radius,
      child: semanticsLabel == null
          ? button
          : Semantics(button: true, label: semanticsLabel, child: button),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom chrome (kit `.tabbar` + `.tbsearch`)
// ---------------------------------------------------------------------------

class _BottomChrome extends ConsumerWidget {
  const _BottomChrome({
    required this.sysBottom,
    required this.selectedIndex,
    required this.onSelect,
    required this.onOpenSearch,
  });

  /// System nav-bar inset (edge-to-edge).
  final double sysBottom;

  /// Selected tab, or -1 when no tab is selected (the settings route).
  final int selectedIndex;

  final ValueChanged<int> onSelect;
  final VoidCallback onOpenSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned(
          left: QCopyGlassDimens.mobileTabBarLeft,
          right: QCopyGlassDimens.mobileTabBarRightInset,
          bottom: sysBottom + QCopyGlassDimens.mobileTabBarBottom,
          height: QCopyGlassDimens.mobileTabBarHeight,
          child: _MobileTabBar(
            selectedIndex: selectedIndex,
            onSelect: onSelect,
          ),
        ),
        // The search circle lives on the chat tab only (2026-12-22 用户决定
        // 「只在聊天页显示圆钮」): it filters the chat stream, so on any other
        // tab it was a button with no visible effect. The bar keeps its
        // geometry — the right slot just sits empty there.
        if (selectedIndex >= 0 &&
            kMobileTabRoutes[selectedIndex] == Routes.assistant)
          Positioned(
            right: QCopyGlassDimens.mobileTabBarLeft,
            bottom: sysBottom + QCopyGlassDimens.mobileTabBarBottom,
            width: QCopyGlassDimens.mobileSearchFabSize,
            height: QCopyGlassDimens.mobileSearchFabSize,
            child: _GlassCircle(
              key: const Key('mobile_search_fab'),
              size: QCopyGlassDimens.mobileSearchFabSize,
              radius: QCopyGlassDimens.mobileSearchFabRadius,
              // Kit `.tbsearch` carries the `bar` lens tier.
              spec: GlassMaterialSpec.bar(theme.brightness),
              semanticsLabel:
                  AppLocalizations.of(context)!.assistantSearchTooltip,
              onTap: onOpenSearch,
              child: Icon(
                Icons.search,
                size: 20,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
      ],
    );
  }
}

/// The bottom tab bar (kit `.tabbar`): glass capsule + four 50px round icon
/// buttons + the shared [GlassDroplet] sliding between them (FR-8). Icons
/// only — the kit has no text labels; the selected glyph just recolours to
/// `--nav-on`. The queue tab carries the tri-state queue badge (kit `.nb`).
class _MobileTabBar extends ConsumerWidget {
  const _MobileTabBar({
    required this.selectedIndex,
    required this.onSelect,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  static const List<IconData> _icons = [
    Icons.chat_bubble_outline,
    Icons.folder_outlined,
    Icons.star_border,
    Icons.upload_outlined,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final labels = [
      l10n.shellTabChat,
      l10n.shellTabFiles,
      l10n.shellTabFavorites,
      l10n.shellTabQueue,
    ];
    final controller = ref.watch(transferQueueControllerProvider);
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final navOn =
        isLight ? QCopyGlassColors.navOnLight : QCopyGlassColors.navOnDark;

    return GlassBar(
      radius: QCopyGlassDimens.mobileTabBarRadius,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Kit `.tb-in{padding:0 7px}` + `justify-content:space-around`:
          // each 50px button centres in an equal cell of the padded track,
          // so the droplet (`.tabbar .sel{left:7px}`) travels one cell per
          // tab.
          final pad = QCopyGlassDimens.mobileTabBarPadH;
          final button = QCopyGlassDimens.mobileTabButtonSize;
          final cell =
              (constraints.maxWidth - 2 * pad) / kMobileTabRoutes.length;
          return ListenableBuilder(
            listenable: controller,
            builder: (context, _) => Stack(
              children: [
                // Droplet FIRST = painted underneath (kit `.tb-in` sits at
                // z-index 2 above `.sel`): it is an 88%-white disc and would
                // swallow the selected glyph if it came after the buttons.
                GlassDroplet(
                  target: selectedIndex < 0
                      ? null
                      : Rect.fromLTWH(
                          pad + cell * selectedIndex + (cell - button) / 2,
                          QCopyGlassDimens.mobileTabDropletTop,
                          button,
                          button,
                        ),
                  radius: QCopyGlassDimens.mobileTabButtonRadius,
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: Row(
                    children: [
                      for (var i = 0; i < kMobileTabRoutes.length; i++)
                        Expanded(
                          child: Center(
                            child: _TabButton(
                              index: i,
                              icon: _icons[i],
                              label: labels[i],
                              selected: i == selectedIndex,
                              navOn: navOn,
                              badge: i == kMobileTabRoutes.length - 1
                                  ? _queueBadge(
                                      context,
                                      pending: controller.pendingCount,
                                      active: controller.activeCount,
                                    )
                                  : null,
                              onTap: () => onSelect(i),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// One 50px tab button (kit `.tabbar .nbtn`) with its optional corner badge.
class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.index,
    required this.icon,
    required this.label,
    required this.selected,
    required this.navOn,
    required this.badge,
    required this.onTap,
  });

  final int index;
  final IconData icon;
  final String label;
  final bool selected;
  final Color navOn;
  final Widget? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final size = QCopyGlassDimens.mobileTabButtonSize;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('mobile_tab_$index'),
          customBorder: const CircleBorder(),
          splashColor: Colors.transparent,
          highlightColor: isLight
              ? QCopyGlassColors.hoverLight
              : QCopyGlassColors.hoverDark,
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              children: [
                Center(
                  child: Icon(
                    icon,
                    size: QCopyGlassDimens.mobileTabIconSize,
                    color:
                        selected ? navOn : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (badge != null)
                  Positioned(
                    top: QCopyGlassDimens.mobileBadgeOffset,
                    right: QCopyGlassDimens.mobileBadgeOffset,
                    child: badge!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The queue tab badge (kit `.nb`): a 15px solid pill, 9.5px / 600 white
/// label. Same tri-state semantics as the desktop rail's badge — pending
/// decisions → amber (`--warn`) count; else in-flight transfers → primary
/// 「N 传」; nothing → no badge.
Widget? _queueBadge(
  BuildContext context, {
  required int pending,
  required int active,
}) {
  if (pending <= 0 && active <= 0) return null;
  final theme = Theme.of(context);
  final isLight = theme.brightness == Brightness.light;
  final String text;
  final Color background;
  if (pending > 0) {
    text = '$pending';
    background = QCopyGlassColors.badge;
  } else {
    text = AppLocalizations.of(context)!.queueBadgeActive(active);
    background =
        isLight ? QCopyGlassColors.navOnLight : QCopyGlassColors.navOnDark;
  }
  return Container(
    key: const Key('mobile_queue_badge'),
    height: QCopyGlassDimens.mobileBadgeHeight,
    constraints: BoxConstraints(minWidth: QCopyGlassDimens.mobileBadgeMinWidth),
    padding: const EdgeInsets.symmetric(
      horizontal: QCopyGlassDimens.mobileBadgePadH,
    ),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(QCopyGlassDimens.mobileBadgeRadius),
    ),
    child: Text(
      text,
      maxLines: 1,
      style: theme.textTheme.labelSmall!.copyWith(
        fontSize: QCopyGlassDimens.mobileBadgeFontSize,
        height: 1,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Shared with the tab pages
// ---------------------------------------------------------------------------

/// The in-content page title of the iOS large-title pattern (kit `.ltitle`):
/// 34px / 700, padding 4 / 4 / 12. The tab pages render it as the FIRST item
/// of their scrolling content on the mobile shell; it scrolls away with the
/// page while the capsule title (kit `.mtitle`) fades in above it.
class MobileLargeTitle extends StatelessWidget {
  /// Constructs the large title.
  ///
  /// [bottomPadding] defaults to the kit's 12px. A page that stacks a
  /// touch-target-bound control right below (the filter chips) passes 0 and
  /// lends that spacing to the control's own top padding instead — same
  /// pixels, a 48px hit cell.
  const MobileLargeTitle(this.title, {super.key, this.bottomPadding});

  /// The page title.
  final String title;

  /// Space below the title text (kit: 12px).
  final double? bottomPadding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        QCopySpacing.space1,
        QCopyGlassDimens.mobileLargeTitlePadTop,
        QCopySpacing.space1,
        bottomPadding ?? QCopyGlassDimens.mobileLargeTitlePadBottom,
      ),
      child: Semantics(
        header: true,
        child: Builder(
          builder: (context) => Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineMedium!.copyWith(
                  fontSize: QCopyGlassDimens.mobileLargeTitleSize,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.025 * QCopyGlassDimens.mobileLargeTitleSize,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
          ),
        ),
      ),
    );
  }
}
