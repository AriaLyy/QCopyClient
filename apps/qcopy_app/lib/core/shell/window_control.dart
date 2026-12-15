// Window-control abstraction for the glass title bar (T-10): the widget
// talks to this interface, the app binds it to window_manager, tests bind a
// recording fake (DIP — no method channels inside widget tests).
library;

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
final windowControlProvider = Provider<WindowControl>((ref) => WindowManagerControl());

/// Production binding over [windowManager]. Tracks the maximized state via
/// the manager's window listener events.
class WindowManagerControl implements WindowControl {
  /// Creates the binding and starts tracking maximize events.
  WindowManagerControl() {
    windowManager.addListener(_Listener(this));
  }

  final ValueNotifier<bool> _maximized = ValueNotifier<bool>(false);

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
