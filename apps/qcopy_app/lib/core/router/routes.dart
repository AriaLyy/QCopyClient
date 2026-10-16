/// Route-name constants for the QCopy mobile shell (UI design §2.1).
///
/// Single source of truth for the five destinations so navigation call
/// sites never inline string literals (T-25 data model: 路由名常量).
library;

/// Named routes of the mobile app.
abstract final class Routes {
  /// The startup gate (`MaterialApp.home`). Leaving the pairing flow returns
  /// here so the needs-pairing decision is re-evaluated and the bootstrap
  /// applies, rather than each surface guessing its own landing route.
  static const String root = '/';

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
