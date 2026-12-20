// Window-control abstraction for the glass title bar (T-10): the widget
// talks to this interface, the app binds it to window_manager, tests bind a
// recording fake (DIP — no method channels inside widget tests).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

/// The window controls the unified title bar drives.
abstract interface class WindowControl {
  /// Minimizes the window.
  Future<void> minimize();

  /// Maximizes, or restores when already maximized.
  Future<void> toggleMaximize();

  /// Closes the window (honours preventClose → tray residency).
  Future<void> close();

  /// Whether the window is currently maximized.
  ValueListenable<bool> get maximized;
}

/// The title bar's window-control binding (overridable in tests).
final windowControlProvider = Provider<WindowControl>((ref) {
  final control = WindowManagerControl();
  ref.onDispose(control.dispose);
  return control;
});

/// Production binding over [windowManager]. Tracks the maximized state via
/// the manager's window listener events plus a one-shot sync at
/// construction.
class WindowManagerControl implements WindowControl {
  /// Creates the binding, attaches the window listener, and syncs the real
  /// maximized state once.
  WindowManagerControl() {
    windowManager.addListener(_listener);
    // The window can boot maximized (restored bounds); the events only fire
    // on state CHANGE, so query the real state once — the title bar's
    // affordance matches from first paint. onError keeps the false default
    // where no window binding exists (tests pumping the shell without
    // overriding this provider / headless hosts).
    unawaited(windowManager.isMaximized().then(
      (maximized) => _maximized.value = maximized,
      onError: (_) {},
    ));
  }

  final ValueNotifier<bool> _maximized = ValueNotifier<bool>(false);

  // `late final` so the initializer can capture `this`.
  late final _Listener _listener = _Listener(this);

  /// Detaches the window listener (provider disposal / test teardown).
  ///
  /// The [maximized] notifier is intentionally left alive: the title bar may
  /// still hold a listener until its own dispose runs, and this provider is
  /// app-lifetime in production.
  void dispose() {
    windowManager.removeListener(_listener);
  }

  void _onMaximizeEvent(bool maximized) {
    _maximized.value = maximized;
  }

  @override
  Future<void> minimize() => windowManager.minimize();

  @override
  Future<void> toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  @override
  Future<void> close() => windowManager.close();

  @override
  ValueListenable<bool> get maximized => _maximized;
}

class _Listener extends WindowListener {
  _Listener(this._owner);

  final WindowManagerControl _owner;

  @override
  void onWindowMaximize() => _owner._onMaximizeEvent(true);

  @override
  void onWindowUnmaximize() => _owner._onMaximizeEvent(false);
}
