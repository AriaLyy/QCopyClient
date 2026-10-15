/// Route-name constants for the QCopy unified client shell (UI design §2.1).
///
/// Single source of truth for the destinations so navigation call sites never
/// inline string literals (T-25 data model: 路由名常量).
library;

import 'package:flutter/widgets.dart' show NavigatorState;

/// The pairing entry surface for every host: the PAIR_BY_CODE guide (the
/// scan-first page is gone since the protocol unification).
String pairingEntryRoute() => Routes.pairingGuide;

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

  /// Legacy scan-first pairing page (removed with the PAIR_BY_CODE
  /// unification; no route table entry anymore).
  static const String pairing = '/pairing';

  /// Legacy manual pairing fallback (same removal).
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
