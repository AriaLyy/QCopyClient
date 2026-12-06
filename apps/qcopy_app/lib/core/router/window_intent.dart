/**
 * WindowIntent bus (T-103): desktop surface entry points (tray menu,
 * global hotkey, KICKED flow) publish route intents; the app shell consumes
 * them against the root navigator. Decouples platform services (no
 * BuildContext) from navigation.
 */
import 'dart:async';

/// Window shapes the shell knows how to present.
enum WindowKind {
  /// History popup — frameless-ish, always-on-top, hides on blur.
  popup,

  /// Normal foreground window surface (settings / pairing guide).
  normal,
}

class WindowIntent {
  /// [automatic] marks an intent the APP raised on its own — a status change
  /// navigating somewhere (KICKED → pairing guide) — rather than a user
  /// gesture (tray click, hotkey, notification tap).
  ///
  /// Same route either way; only the origin differs, and the origin decides
  /// whether a HIDDEN window may be brought forward: on a silent login start
  /// (`platform/desktop/login_launch.dart`) the shell pushes an automatic
  /// route without revealing, so a login launch never puts a window on
  /// screen. Manual launches are unaffected.
  const WindowIntent(
    this.route, {
    this.kind = WindowKind.normal,
    this.automatic = false,
  });

  final String route;
  final WindowKind kind;

  /// Raised by the app itself, not by the user.
  final bool automatic;
}

class WindowIntentBus {
  final _controller = StreamController<WindowIntent>.broadcast();

  Stream<WindowIntent> get stream => _controller.stream;

  void emit(WindowIntent intent) {
    if (!_controller.isClosed) _controller.add(intent);
  }

  Future<void> close() => _controller.close();
}

/// App-wide singleton (services and pages share one bus).
final windowIntentBus = WindowIntentBus();

/// Canonical routes published by desktop surfaces.
class WindowRoutes {
  static const history = '/history';
  static const files = '/files';
  static const assistant = '/assistant';
  static const settings = '/settings';
  static const pairingGuide = '/pairing/guide';
}
