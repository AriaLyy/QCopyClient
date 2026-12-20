/// The persistent two-pane shell (scheme E, 2026-10) — the ONE insertion
/// point between the window-intent layer and the Navigator.
///
/// The shell is NOT a routing system: it is a component wrapped around the
/// flat route stack. Every route still renders inside the Expanded pane;
/// the shell only adds the rail beside it. Width bands resolve through
/// [resolveShellMode] (window width + the desktop-host fact for the
/// 480–640 gap band only):
///
///   * `none`        → the child renders full-window; zero behavioural drift
///                     for phones and narrow windows (AC5).
///   * `iconRail`    → 72px icon strip beside the page (P1-1).
///   * `tablet`      → 212px rail (AC1 tablet band).
///   * `desktop`     → 236px rail (AC1 desktop band).
///
/// The resolved mode is injected below via [QCopyShellScope] so
/// `QCopyStyleProfile.showsRail` and the pages can react without re-measuring
/// the window.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/window_shell.dart'
    show panelWindowSession;
import 'package:qcopy_app/core/shell/capture_banner.dart';
import 'package:qcopy_app/core/shell/glass_titlebar.dart';
import 'package:qcopy_app/core/shell/mobile_tab_shell.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/shell/search_shortcut.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_nav_rail.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/shell/window_control.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show ConnectionStatusChip, connectionRetryProvider;
import 'package:qcopy_app/presentation/shared/glass/glass_backdrop.dart';
import 'package:qcopy_app/core/glass/glass_material.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surfaces.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer_overlay.dart';

/// Wraps the Navigator with the shell chrome when the window is wide enough.
class QCopyDesktopShell extends ConsumerWidget {
  /// Constructs the shell.
  ///
  /// [routeListenable] is the route-stack observer (fires on push/pop/
  /// remove/replace); [topRouteName] reads the visible route from the same
  /// observer — the rail derives its selection from it, no shadow state.
  const QCopyDesktopShell({
    required this.routeListenable,
    required this.topRouteName,
    required this.navigatorKey,
    required this.child,
    super.key,
  });

  /// Route-stack change source for the rail's selection.
  final Listenable routeListenable;

  /// Reads the topmost route name.
  final String? Function() topRouteName;

  /// Root navigator the rail's tab switches drive.
  final GlobalKey<NavigatorState> navigatorKey;

  /// The Navigator subtree (the child of MaterialApp.builder).
  final Widget child;

  /// The unified title bar's page title: the l10n label of the shell tab
  /// representing the topmost route (empty on surfaces without a tab —
  /// pairing / onboarding / revoked / viewer keep a bare bar).
  String _tabTitle(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tab = shellTabForRoute(topRouteName());
    if (tab == null) return '';
    return switch (tab) {
      ShellTab.chat => l10n.shellTabChat,
      ShellTab.files => l10n.shellTabFiles,
      ShellTab.favorites => l10n.shellTabFavorites,
      ShellTab.queue => l10n.shellTabQueue,
      ShellTab.settings => l10n.shellTabSettings,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDesktopHost = ref.watch(isDesktopHostProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final mode = resolveShellMode(
          constraints.maxWidth,
          isDesktopHost: isDesktopHost,
        );

        // Mobile band (phones and tablets): the Navigator mounts inside the
        // T-3 mobile tab shell — four glass tabs, bar hidden on focus
        // surfaces (pairing / onboarding / revoked / viewer / ⌘K strip).
        if (mode == QCopyShellMode.none) {
          // Liquid-glass B mobile band (T-5): the aurora backdrop fills the
          // window and the tab shell rides a full-screen glass panel with
          // rounded top/bottom corners (B mobile design).
          return QCopyShellScope(
            mode: QCopyShellMode.none,
            child: GlassBackdrop(
              child: AnimatedBuilder(
                animation: routeListenable,
                builder: (context, _) => GlassPanel(
                  recipe: GlassRecipe.panel,
                  brightness: Theme.of(context).brightness,
                  radius: QCopyGlassTokens.radiusPanelMobileTop,
                  child: MobileTabShell(
                    barVisible: shellTabForRoute(topRouteName()) != null &&
                        !panelWindowSession.stagedNotifier.value,
                    child: child,
                  ),
                ),
              ),
            ),
          );
        }

        final railWidth = switch (mode) {
          QCopyShellMode.desktop => QCopyShellDimens.railDesktopWidth,
          QCopyShellMode.tablet => QCopyShellDimens.railTabletWidth,
          QCopyShellMode.iconRail => QCopyShellDimens.railIconWidth,
          QCopyShellMode.narrowDock => QCopyShellDimens.railDockWidth,
          QCopyShellMode.none => 0.0,
        };

        return QCopyShellScope(
          mode: mode,
          // 需求 4：图片预览的蒙层要盖住整个应用（含左 rail），所以它必须是
          // rail 的**兄弟层**而不是 Navigator 里的路由——路由只会渲染在
          // Expanded 的内容区里。StackFit.passthrough 让 Rail+Navigator 拿到的
          // 约束与未加 Stack 前完全一致（布局零漂移）；没有请求时蒙层是零尺寸
          // 占位，不参与布局也不挡点击。
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              // The in-app search shortcut covers rail + Navigator — the
              // subtree that carries the rail's search entry — and NOT the
              // image viewer layer below: a full-screen viewer keeps its own
              // keys. It wraps the Row from the outside so a focus inside the
              // rail bubbles through it too.
              ValueListenableBuilder<bool>(
                valueListenable: panelWindowSession.stagedNotifier,
                builder: (context, stripStaged, _) {
                  final row = Row(
                    key: const Key('qcopy_desktop_shell'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!stripStaged) ...[
                        ShellNavRail(
                          mode: mode,
                          routeListenable: routeListenable,
                          topRouteName: topRouteName,
                          navigatorKey: navigatorKey,
                          width: railWidth,
                        ),
                        // Hairline divider between rail and page (fluent
                        // family).
                        VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color:
                              Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ],
                      // Liquid-glass B (T-10): the unified title bar rides the
                      // content pane's top on the wide band — title + live
                      // status + window buttons; staged strips keep the
                      // full-bleed navigator.
                      Expanded(
                        child: stripStaged
                            ? child
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  GlassTitleBar(
                                    title: _tabTitle(context),
                                    controller: ref.watch(windowControlProvider),
                                    status: ConnectionStatusChip(
                                      // The chip sits ABOVE the Navigator —
                                      // the sheet must open from below it.
                                      navigatorKey: navigatorKey,
                                      onRetry: () => ref
                                          .read(connectionRetryProvider)(),
                                      onRepair: () => navigatorKey.currentState
                                          ?.pushNamed(Routes.pairingGuide),
                                    ),
                                  ),
                                  Expanded(child: child),
                                ],
                              ),
                      ),
                    ],
                  );
                  // Paste 版式 (2026-10): while the ⌘K strip owns the window,
                  // the navigator spans the FULL window edge-to-edge — no
                  // aurora, no glass panel margin (the strip IS the glass).
                  if (stripStaged) {
                    return SearchShortcut(
                      topRouteName: topRouteName,
                      child: row,
                    );
                  }
                  // Liquid-glass B (T-4, full-bleed per 2026-12-14 user
                  // correction): the aurora backdrop fills the window and the
                  // glass panel covers it edge-to-edge — NO inset margin; the
                  // aurora shows through the frost only.
                  return SearchShortcut(
                    topRouteName: topRouteName,
                    child: GlassBackdrop(
                      child: GlassPanel(
                        recipe: GlassRecipe.panel,
                        brightness: Theme.of(context).brightness,
                        radius: 0,
                        child: row,
                      ),
                    ),
                  );
                },
              ),
              // 2026-12 同步大小限制 (T-7): the oversized-capture banner —
              // a top-right overlay ABOVE the page, below the image viewer.
              // Zero-size unless a capture fires while off the queue page.
              CaptureBannerLayer(
                topRouteName: topRouteName,
                navigatorKey: navigatorKey,
              ),
              const ImageViewerOverlayLayer(),
            ],
          ),
        );
      },
    );
  }
}
