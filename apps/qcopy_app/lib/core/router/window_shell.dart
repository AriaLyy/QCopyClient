/**
 * Desktop window-intent consumer (T-103).
 *
 * Subscribes to [windowIntentBus] on the desktop host and translates
 * intents into root-navigator navigation against the unified route table:
 * - popup kind: shows the frameless-always-on-top history popup semantics
 *   (setAlwaysOnTop + show; hides on blur / pop).
 * - normal kind: pushes the route as a regular foreground surface.
 *
 * The app is resident (main.dart hides the window on close), so every intent
 * also brings the window forward: a tray menu item or global hotkey that
 * pushed a route into a hidden window would be invisible.
 *
 * Registered only on desktop hosts (main.dart); no-op elsewhere.
 */
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

class WindowIntentShell extends StatefulWidget {
  const WindowIntentShell({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<WindowIntentShell> createState() => _WindowIntentShellState();
}

class _WindowIntentShellState extends State<WindowIntentShell> {
  StreamSubscription<WindowIntent>? _sub;

  /// The surface currently open through an intent, or null when none is.
  ///
  /// Tracked here rather than read off the navigator: the shell sits above the
  /// Navigator, so `ModalRoute.of(context)` from this widget is always null and
  /// a repeated ⌘K / tray click would otherwise stack a fresh route each time.
  String? _activeRoute;
  bool _popupActive = false;

  /// Window size saved when a popup intent staged the window at the summary
  /// panel size (scheme E); restored when the panel route closes.
  Size? _savedWindowSize;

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
    if (navigator == null) return;
    if (!_surfaces.contains(intent.route)) return;

    // The app is resident: a close hides the window, so an intent must also
    // bring it forward or the pushed surface stays invisible.
    await _revealWindow();

    // Scheme E: the summary panel is a screen-level surface — stage the
    // window at the panel size for its lifetime and restore on close.
    final isPopup = intent.kind == WindowKind.popup;
    if (isPopup) await _stagePanelWindow();

    if (_activeRoute == intent.route) return;

    final wasPopup = _popupActive;
    _activeRoute = intent.route;
    _popupActive = intent.kind == WindowKind.popup;
    if (_popupActive != wasPopup) await _setAlwaysOnTop(_popupActive);

    try {
      await navigator.pushNamed(intent.route);
    } finally {
      // pushNamed completes when the route is popped (or removed).
      _activeRoute = null;
      if (_popupActive) {
        _popupActive = false;
        await _setAlwaysOnTop(false);
      }
      if (isPopup) await _restorePanelWindow();
    }
  }

  /// Saves the current window geometry and stages the window at the summary
  /// panel's size (1080×760, centered). A failure degrades to "no staging" —
  /// the panel still shows at whatever size the window has.
  Future<void> _stagePanelWindow() async {
    try {
      _savedWindowSize ??= await windowManager.getSize();
      await windowManager.setSize(QCopyShellDimens.panelStageSize);
      await windowManager.center();
    } catch (_) {
      // Headless / unsupported environment — the surface shows anyway.
    }
  }

  /// Restores the pre-staging window geometry (panel closed).
  Future<void> _restorePanelWindow() async {
    final size = _savedWindowSize;
    _savedWindowSize = null;
    if (size == null) return;
    try {
      await windowManager.setSize(size);
    } catch (_) {
      // Headless / unsupported — nothing to restore into.
    }
  }

  /// Shows and focuses the resident window.
  Future<void> _revealWindow() async {
    try {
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
