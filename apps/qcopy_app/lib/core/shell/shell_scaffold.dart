/// The persistent glass shell (液态玻璃 B 面板壳, 2026-12) — the ONE
/// insertion point between the window-intent layer and the Navigator.
///
/// The shell is NOT a routing system: it is a component wrapped around the
/// flat route stack. Layout follows the B-final sheet shell
/// (`sheetShell()` in qcopy-glass-pages.js):
///
///   * `none`        → the child renders full-window; zero behavioural drift
///                     for phones and narrow windows (AC5).
///   * `iconRail`    → the narrow window 档: full-bleed glass sheet with a
///                     64px icon dock beside the page.
///   * `tablet`      → 212px sidebar (touch tablet band).
///   * `desktop`     → 236px glass sidebar (B-final wide window 档).
///
/// Above the mode bands sit the shared layers: the aurora background at the
/// window root (what every glass surface refracts), the full-bleed glass
/// sheet (rounded 28, clipped by the frameless window corners), and the
/// unified 48px title bar. Focus routes (pairing guide / onboarding /
/// revoked) swap the sheet to its focus layout — no sidebar, no title bar,
/// just the 46×48 Win32 window buttons at the top-right corner.
///
/// The ⌘K strip keeps its special form: while [panelWindowSession.stagedNotifier]
/// is up, the Navigator spans the FULL window (no rail, no sheet) exactly as
/// before — the strip content renders over the aurora, which is what the
/// design's `pg=strip` float shell draws.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/data/glass/glass_providers.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/window_shell.dart'
    show panelWindowSession;
import 'package:qcopy_app/core/shell/capture_banner.dart';
import 'package:qcopy_app/core/shell/mobile_shell.dart';
import 'package:qcopy_app/core/shell/search_shortcut.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_nav_rail.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/glass/aurora_background.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_titlebar.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_window_buttons.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer_overlay.dart';

/// Routes that render as FOCUS surfaces: the sheet drops its sidebar and
/// title bar and the page fills it (B-final `FOCUS` set).
const Set<String> kGlassFocusRoutes = {
  Routes.pairingGuide,
  Routes.onboarding,
  Routes.revoked,
};

/// Dev preview hook (compile-time): `--dart-define=QCOPY_FORCE_MOBILE_SHELL=
/// true` mounts the FR-3 mobile shell on a desktop host. See the resolution
/// in [QCopyDesktopShell.build].
const bool kQCopyForceMobileShell =
    bool.fromEnvironment('QCOPY_FORCE_MOBILE_SHELL');

/// Whether the persistent shell is in its FR-3 mobile band — for surfaces
/// that render ABOVE the shell (SmartDialog overlays) and therefore cannot
/// read [QCopyShellScope]. Same resolution the shell itself applies,
/// including the dev preview hook.
bool mobileShellInForce(BuildContext context, WidgetRef ref) {
  if (kQCopyForceMobileShell) return true;
  return resolveShellMode(
        MediaQuery.sizeOf(context).width,
        isDesktopHost: ref.read(isDesktopHostProvider),
      ) ==
      QCopyShellMode.mobile;
}

/// Wraps the Navigator with the glass shell chrome when the window is wide
/// enough.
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDesktopHost = ref.watch(isDesktopHostProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        var mode = resolveShellMode(
          constraints.maxWidth,
          isDesktopHost: isDesktopHost,
        );
        // Dev preview hook: `--dart-define=QCOPY_FORCE_MOBILE_SHELL=true`
        // mounts the FR-3 phone shell on a desktop host, so the mobile
        // layout can be checked against a PAIRED account (emulators are
        // unpaired and only ever show the pairing placeholder). Compile-time
        // constant — no runtime flag, nothing to strip for release.
        if (kQCopyForceMobileShell) mode = QCopyShellMode.mobile;

        // Mobile / narrow band: the Navigator passes through untouched —
        // every legacy layout keeps its pre-shell behaviour (AC5).
        if (mode == QCopyShellMode.none) {
          return QCopyShellScope(mode: QCopyShellMode.none, child: child);
        }

        // FR-3 (2026-12-17): phone hosts mount the mobile glass shell.
        if (mode == QCopyShellMode.mobile) {
          return QCopyShellScope(
            mode: QCopyShellMode.mobile,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                _AuroraLayer(),
                SearchShortcut(
                  topRouteName: topRouteName,
                  child: MobileShell(
                    routeListenable: routeListenable,
                    topRouteName: topRouteName,
                    navigatorKey: navigatorKey,
                    child: child,
                  ),
                ),
                CaptureBannerLayer(
                  topRouteName: topRouteName,
                  navigatorKey: navigatorKey,
                ),
                const ImageViewerOverlayLayer(),
              ],
            ),
          );
        }

        return QCopyShellScope(
          mode: mode,
          // 需求 4：图片预览的蒙层要盖住整个应用（含左 rail），所以它必须是
          // rail 的**兄弟层**而不是 Navigator 里的路由。StackFit.passthrough
          // 保持布局零漂移。
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              // The aurora — the window-root canvas every glass surface
              // blurs and refracts.
              _AuroraLayer(),
              // The in-app search shortcut covers the sheet subtree (rail +
              // Navigator) — a focus inside the rail bubbles through it too.
              SearchShortcut(
                topRouteName: topRouteName,
                child: ValueListenableBuilder<bool>(
                  valueListenable: panelWindowSession.stagedNotifier,
                  builder: (context, stripStaged, _) {
                    if (stripStaged) {
                      // Paste 版式: the ⌘K strip owns the window — the
                      // navigator spans the FULL width over the aurora, no
                      // rail, no sheet (2026-10 user report).
                      return child;
                    }
                    return AnimatedBuilder(
                      animation: routeListenable,
                      builder: (context, _) {
                        final focus = kGlassFocusRoutes
                            .contains(topRouteName());
                        return focus
                            ? _GlassFocusSheet(child: child)
                            : _GlassSheetShell(
                                mode: mode,
                                routeListenable: routeListenable,
                                topRouteName: topRouteName,
                                navigatorKey: navigatorKey,
                                child: child,
                              );
                      },
                    );
                  },
                ),
              ),
              // 2026-12 同步大小限制 (T-7): the oversized-capture banner —
              // a top-right overlay ABOVE the page, below the image viewer.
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

/// The aurora layer: preset from the persisted provider, brightness from
/// the ambient theme.
class _AuroraLayer extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preset = ref.watch(glassPrefsProvider);
    return AuroraBackground(
      key: const Key('glass_aurora'),
      preset: preset,
      brightness: Theme.of(context).brightness,
    );
  }
}

/// The normal sheet layout: full-bleed glass sheet = sidebar + main column
/// (unified title bar + the pane that hosts the Navigator).
class _GlassSheetShell extends StatelessWidget {
  const _GlassSheetShell({
    required this.mode,
    required this.routeListenable,
    required this.topRouteName,
    required this.navigatorKey,
    required this.child,
  });

  final QCopyShellMode mode;
  final Listenable routeListenable;
  final String? Function() topRouteName;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final railWidth = switch (mode) {
      QCopyShellMode.desktop => QCopyShellDimens.railDesktopWidth,
      QCopyShellMode.tablet => QCopyShellDimens.railTabletWidth,
      QCopyShellMode.iconRail => QCopyGlassDimens.iconDockWidth,
      QCopyShellMode.none || QCopyShellMode.mobile => 0.0,
    };
    // The chrome owns its own Overlay: the shell renders ABOVE the
    // Navigator (MaterialApp.builder), so shell Tooltips/popups have no
    // Navigator Overlay to attach to — and Tooltips assert on that in
    // debug. This also fixes the collapsed-dock tooltips in production.
    //
    // The route listener lives INSIDE the entry's builder: an OverlayEntry
    // mounts once (initialEntries is ignored on later rebuilds of the
    // Overlay widget), so an entry created from the outer build would freeze
    // the title bar at the first frame's route — the reported "标题不显示".
    return Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (_) => AnimatedBuilder(
            animation: routeListenable,
            builder: (context, _) {
              final title = _titleFor(topRouteName(), l10n);
              return GlassSheet(
                key: const Key('qcopy_desktop_shell'),
                child: Row(
                  key: const Key('glass_sheet_row'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ShellNavRail(
                      mode: mode,
                      routeListenable: routeListenable,
                      topRouteName: topRouteName,
                      navigatorKey: navigatorKey,
                      width: railWidth,
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          GlassTitleBar(
                            key: const Key('glass_titlebar'),
                            title: title,
                          ),
                          const GlassTitleBarHairline(),
                          Expanded(child: child),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The focus layout (B-final `.sheet.focus`): the sheet-in flips to a
/// column, the sidebar and title bar drop out, and the 46×48 Win32 window
/// buttons sit at the top-right corner (B-final `.vB .fwin`).
class _GlassFocusSheet extends StatelessWidget {
  const _GlassFocusSheet({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (_) => Stack(
            key: const Key('glass_focus_shell'),
            children: [
              GlassSheet(child: child),
              if (customWindowControlsSupported)
                const Positioned(
                  top: 0,
                  right: 0,
                  child: GlassWin32WindowButtons(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The title-bar label for the visible route (聊天 / 文件 / 已收藏 /
/// 传输队列 / 设置); focus routes render no title bar at all.
String _titleFor(String? routeName, AppLocalizations l10n) =>
    switch (routeName) {
      Routes.assistant => l10n.shellTabChat,
      Routes.files => l10n.shellTabFiles,
      Routes.favorites => l10n.shellTabFavorites,
      Routes.transferQueue => l10n.shellTabQueue,
      Routes.settings => l10n.shellTabSettings,
      _ => '',
    };
