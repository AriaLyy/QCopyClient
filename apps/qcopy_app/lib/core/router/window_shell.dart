/**
 * Desktop window-intent consumer (T-103).
 *
 * Subscribes to [windowIntentBus] on the desktop host and translates
 * intents into root-navigator navigation against the unified route table:
 * - popup kind: shows the frameless-always-on-top history popup semantics
 *   (setAlwaysOnTop + show; hides again when the route pops).
 * - normal kind: pushes the route as a regular foreground surface.
 *
 * Registered only on desktop hosts (main.dart); no-op elsewhere.
 */
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'package:qcopy_app/core/router/app.dart' show shellRouteTracker;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/window_intent.dart';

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
  bool _popupActive = false;

  @override
  void initState() {
    super.initState();
    _sub = windowIntentBus.stream.listen(_onIntent);
  }

  Future<void> _onIntent(WindowIntent intent) async {
    final navigator = widget.navigatorKey.currentState;
    if (navigator == null) return;

    // Tray summon: the window may be hidden (closed to tray) or minimised —
    // surface it FIRST, or the navigation below happens into an invisible
    // window and the tray click appears dead. focus() matters too: the
    // history popup hides on blur, and a window shown without focus would be
    // blurred (and re-hidden) the moment it appears.
    try {
      await windowManager.show();
      if (await windowManager.isMinimized()) {
        await windowManager.restore();
      }
      await windowManager.focus();
    } catch (_) {
      // Headless/unsupported — navigation still works.
    }

    if (intent.kind == WindowKind.popup) {
      // Popup semantics: keep the single window but give it the
      // always-on-top tool-window behavior while the popup route shows.
      try {
        await windowManager.setAlwaysOnTop(true);
      } catch (_) {
        // Headless/unsupported — navigation still works.
      }
      _popupActive = true;
    } else if (_popupActive) {
      // Leaving popup semantics on a normal intent.
      _popupActive = false;
      try {
        await windowManager.setAlwaysOnTop(false);
      } catch (_) {}
    }

    final route = intent.route;
    // The builder context sits ABOVE the Navigator, so ModalRoute.of(context)
    // is always null here and every summon pushed a duplicate route (a
    // double-clicked tray stacked a second /assistant on the first). Read the
    // live top route from the shell observer instead.
    if (shellRouteTracker.topRouteName == route) return;

    if (route == Routes.settings ||
        route == Routes.pairingGuide ||
        route == Routes.history ||
        route == Routes.files ||
        route == Routes.assistant) {
      navigator.pushNamed(route);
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
