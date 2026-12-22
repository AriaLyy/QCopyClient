/// Shell-mode resolution for the QCopy two-pane frame (scheme E, 2026-10).
///
/// The shell is a persistent component wrapped around the Navigator (not a
/// routing system). Which chrome it renders is resolved from the WINDOW width
/// plus one host fact (pointer-driven desktop vs touch-driven phone) used
/// ONLY inside the 480–640 gap band, where width alone cannot distinguish a
/// narrow desktop window from a large phone (style guide §11: width drives
/// layout; the host fact never forks a screen into two implementations).
///
/// Width bands (logical pixels), 液态玻璃 B (2026-12, 04-UI设计 §2):
///   * `< 480`            → [QCopyShellMode.none] (mobile layout, zero drift)
///   * `480 – 639`        → desktop host: [QCopyShellMode.iconRail] (64px
///                          glass icon dock), phone host: none
///   * `640 – 899`        → desktop host: [QCopyShellMode.iconRail] (the
///                          B-final narrow window 档), touch host: tablet
///   * `>= 900`           → [QCopyShellMode.desktop] (236px glass sidebar)
library;

import 'package:qcopy_app/core/glass/narrow_breakpoint.dart'
    show kGlassNarrowBreakpoint;
import 'package:qcopy_app/core/router/routes.dart';

/// Which chrome the persistent shell renders for the current window.
enum QCopyShellMode {
  /// No shell chrome — the Navigator renders full-window. Since FR-3
  /// (2026-12-17) production phones resolve to [mobile] instead; `none`
  /// remains for direct mode injection in tests and extreme cases.
  none,

  /// FR-3 (2026-12-17): the mobile glass shell — top hub capsule (mnav),
  /// bottom tab bar with the droplet indicator, floating search circle.
  /// Tab switching swaps the page content without a route stack.
  mobile,

  /// Desktop narrow window: the rail collapses to a 64px glass icon dock.
  iconRail,

  /// Tablet / small touch window: the full rail at its 212px width.
  tablet,

  /// Full desktop window: the full rail at its 236px width.
  desktop,
}

/// Window width below which no shell is mounted (same value as the mobile
/// regular breakpoint — the shell simply never shows under it).
const double kQCopyShellNarrowBreakpoint = 480;

/// Window width where the shell switches from the icon rail to the full
/// narrow rail (the "启用" threshold of the 64px icon strip on the phone
/// host; on the desktop host the icon dock spans 480–899 per B-final).
const double kQCopyShellTabletBreakpoint = 640;

/// Window width where the glass sidebar widens to the desktop width (B-final
/// wide-window 档: ≥900; superseded the old 1000 threshold).
const double kQCopyShellDesktopBreakpoint = kGlassNarrowBreakpoint;

/// Resolves the shell mode for a window [width] on the given host kind.
QCopyShellMode resolveShellMode(
  double width, {
  required bool isDesktopHost,
}) {
  // FR-3 (2026-12-17): phone hosts ALWAYS get the mobile glass shell (top
  // hub capsule + bottom tab bar) at any width — large phones and foldables
  // included. The legacy `none` full-window layout remains reachable only
  // via direct mode injection (tests).
  if (!isDesktopHost && width < kQCopyShellTabletBreakpoint) {
    return QCopyShellMode.mobile;
  }
  if (width < kQCopyShellNarrowBreakpoint) return QCopyShellMode.none;
  if (width < kQCopyShellTabletBreakpoint) {
    // The 480–640 gap band is the ONLY place the host kind decides: a phone
    // at this width keeps the bare mobile layout, a desktop window gets the
    // collapsed icon dock ("窄于阈值时启用", threshold = 640).
    return isDesktopHost ? QCopyShellMode.iconRail : QCopyShellMode.none;
  }
  if (width < kQCopyShellDesktopBreakpoint) {
    // 640–899: the B-final narrow window 档 on the desktop host (icon dock),
    // the tablet rail on touch hosts.
    return isDesktopHost ? QCopyShellMode.iconRail : QCopyShellMode.tablet;
  }
  return QCopyShellMode.desktop;
}

/// A top-level destination of the shell rail.
///
/// [favorites] joined in 2026-12 (用户指令「将已收藏提到和文件同级别的菜单位置」):
/// it used to be the last sub-item of [files], which the icon rail collapses
/// away — as a tab of its own it is reachable on every band.
/// [queue] joined in 2026-12 (同步大小限制迭代): oversized captures wait for
/// a user decision here, so the queue must be reachable on every band too.
enum ShellTab { chat, files, favorites, queue, settings }

/// Maps the topmost route name onto the rail tab that represents it, or null
/// for surfaces that are not rail destinations (pairing wizard, revoked,
/// history panel, … — the rail then shows no selection).
ShellTab? shellTabForRoute(String? routeName) => switch (routeName) {
      Routes.assistant => ShellTab.chat,
      Routes.files => ShellTab.files,
      Routes.favorites => ShellTab.favorites,
      Routes.transferQueue => ShellTab.queue,
      Routes.settings => ShellTab.settings,
      _ => null,
    };

/// The named route a rail tab opens (flat stack: pop back to the root, then
/// push the destination).
String routeForShellTab(ShellTab tab) => switch (tab) {
      ShellTab.chat => Routes.assistant,
      ShellTab.files => Routes.files,
      ShellTab.favorites => Routes.favorites,
      ShellTab.queue => Routes.transferQueue,
      ShellTab.settings => Routes.settings,
    };
