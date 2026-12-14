/// Shell-mode resolution for the QCopy two-pane frame (scheme E, 2026-10;
/// liquid-glass two-tier desktop bands, 2026-12 T-4).
///
/// The shell is a persistent component wrapped around the Navigator (not a
/// routing system). Which chrome it renders is resolved from the WINDOW width
/// plus one host fact (pointer-driven desktop vs touch-driven phone):
///
/// Width bands (logical pixels, liquid-glass 2026-12):
///   * phone host, ANY width → [QCopyShellMode.none] (mobile tab shell band —
///     tablets inherit the phone layout per the PRD)
///   * desktop host `< 900`  → [QCopyShellMode.narrowDock] (64px icon dock)
///   * desktop host `>= 900` → [QCopyShellMode.desktop] (236px text rail in
///     the glass panel)
///
/// The legacy 480/640/1000 bands and the [QCopyShellMode.iconRail] /
/// [QCopyShellMode.tablet] values remain for consumers that style by mode
/// (style profile, settings tiles) but [resolveShellMode] no longer emits
/// them.
library;

import 'package:qcopy_app/core/router/routes.dart';

/// Which chrome the persistent shell renders for the current window.
enum QCopyShellMode {
  /// No shell chrome — the Navigator renders full-window inside the mobile
  /// tab shell (phones and tablets, per the PRD).
  none,

  /// Desktop narrow window: the rail collapses to a 72px icon strip.
  /// (Legacy band value; the glass shell emits [narrowDock] instead.)
  iconRail,

  /// Tablet band of the 2026-10 scheme. (Legacy; no longer resolved.)
  tablet,

  /// Full desktop window: the full rail at its 236px width, inside the glass
  /// panel.
  desktop,

  /// Liquid-glass narrow window band (<900px): the panel carries a 64px icon
  /// dock (UA-2).
  narrowDock,
}

/// Window width below which no shell chrome used to be mounted (2026-10
/// mobile breakpoint; kept for consumers of the legacy bands).
const double kQCopyShellNarrowBreakpoint = 480;

/// Window width where the glass desktop panel collapses to the narrow icon
/// dock (UA-4 threshold, AS-4 confirmed at 900).
const double kQCopyShellNarrowDockBreakpoint = 900;

/// Resolves the shell mode for a window [width] on the given host kind.
QCopyShellMode resolveShellMode(
  double width, {
  required bool isDesktopHost,
}) {
  // Tablets run the phone (tab-shell) band at every width (PRD §7).
  if (!isDesktopHost) return QCopyShellMode.none;
  if (width < kQCopyShellNarrowDockBreakpoint) {
    return QCopyShellMode.narrowDock;
  }
  return QCopyShellMode.desktop;
}

/// Whether the files preview pane shows for the shell band (UA-3): wide
/// desktop only — the narrow dock and the mobile band hide it.
bool filePreviewVisibleFor(QCopyShellMode mode) => mode == QCopyShellMode.desktop;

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
