/// Route-name constants for the QCopy unified client shell (UI design §2.1).
///
/// Single source of truth for the destinations so navigation call sites never
/// inline string literals (T-25 data model: 路由名常量). Also owns the
/// host-shape predicate: which pairing surface a device enters was decided
/// per call site until now, which is how "re-pair" on desktop landed on the
/// camera scan page.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show NavigatorState;

/// Whether the host runs the desktop window shell (tray + guide wizard).
///
/// [defaultTargetPlatform] already folds in
/// [debugDefaultTargetPlatformOverride], so widget tests on any host can pin
/// the arm — the same rule the DI dispatch in `platform_providers.dart` uses.
bool isDesktopHost() =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// The pairing entry surface for this host: desktop drives the wizard
/// (address + 8-char pairing code + fingerprint), mobile the camera scan page.
String pairingEntryRoute() => isDesktopHost() ? Routes.pairingGuide : Routes.pairing;

/// Name of the topmost route, or null.
///
/// `NavigatorState.popUntil` with an always-false predicate walks the stack
/// top-down without popping — this Flutter version exposes no `currentRoute`
/// getter, and the shell needs the visible route to decide whether a session
/// event should navigate.
String? topRouteName(NavigatorState navigator) {
  String? name;
  navigator.popUntil((route) {
    name = route.settings.name;
    return false;
  });
  return name;
}

/// Named routes of the mobile app.
abstract final class Routes {
  /// Startup gate (MaterialApp `home`) — re-resolves pairing + bootstrap.
  static const String boot = '/';

  /// File assistant (home page).
  static const String assistant = '/assistant';

  /// Settings (entered from the assistant AppBar gear icon).
  static const String settings = '/settings';

  /// Pairing guide (full screen, scan-first path).
  static const String pairing = '/pairing';

  /// Manual host:port pairing fallback.
  static const String pairingManual = '/pairing/manual';

  /// Revoked-device / broken-key explanation page.
  static const String revoked = '/revoked';

  // --- desktop-only surfaces (T-103) ---

  /// History popup (tray / hotkey summon).
  static const String history = '/history';

  /// Desktop five-step pairing guide.
  static const String pairingGuide = '/pairing/guide';

  /// Desktop file list with lazy download.
  static const String files = '/files';
}
