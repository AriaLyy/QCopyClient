/// InheritedWidget injecting the resolved [QCopyShellMode] into the subtree
/// below the persistent shell (scheme E, 2026-10).
///
/// The shell mounts this around the Navigator (and the rail itself), so every
/// page — through its own [QCopyStyleScope] — can ask whether the shell is
/// present and which width band it is in. Consumers:
///
///   * `QCopyStyleProfile.showsRail` (shellMode != none) — the former dead
///     token now means "the shell has mounted a rail".
///   * pages that need the tablet/desktop distinction (preview pane push vs
///     cover) read the mode instead of re-measuring the window.
///
/// Outside the shell (tests, unscoped widgets) [modeOf] degrades to
/// [QCopyShellMode.none] — exactly the pre-shell behaviour.
library;

import 'package:flutter/widgets.dart';

import 'package:qcopy_app/core/shell/shell_mode.dart';

/// Injects the shell mode below the persistent shell.
class QCopyShellScope extends InheritedWidget {
  /// Constructs the scope.
  const QCopyShellScope({
    required this.mode,
    required super.child,
    super.key,
  });

  /// The shell mode resolved by the shell for the current window.
  final QCopyShellMode mode;

  /// The nearest scope, or null when the shell is not mounted above [context].
  static QCopyShellScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<QCopyShellScope>();

  /// The shell mode in force, degrading to [QCopyShellMode.none] outside the
  /// shell (mobile layouts and tests keep the pre-shell behaviour).
  static QCopyShellMode modeOf(BuildContext context) =>
      maybeOf(context)?.mode ?? QCopyShellMode.none;

  @override
  bool updateShouldNotify(QCopyShellScope oldWidget) =>
      oldWidget.mode != mode;
}
