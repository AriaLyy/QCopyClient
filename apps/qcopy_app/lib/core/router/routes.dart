/// Route-name constants for the QCopy unified client shell (UI design §2.1).
///
/// Single source of truth for the destinations so navigation call sites never
/// inline string literals (T-25 data model: 路由名常量). One route set serves
/// every host: the PAIR_BY_CODE guide replaced the scan-first page, so there
/// is no per-platform pairing entry to resolve.
library;

import 'package:flutter/widgets.dart' show NavigatorState;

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

/// Named routes of the unified shell.
abstract final class Routes {
  /// Startup gate (MaterialApp `home`) — re-resolves pairing + bootstrap.
  static const String boot = '/';

  /// File assistant (home page).
  static const String assistant = '/assistant';

  /// Settings (entered from the assistant AppBar gear icon).
  static const String settings = '/settings';

  /// The dedicated mobile search page (2026-12-22 用户决定): the phone shell's
  /// search circle pushes it above the shell; kit `S.pg === 'search'`.
  static const String assistantSearch = '/assistant/search';

  /// Revoked-device / broken-key explanation page.
  static const String revoked = '/revoked';

  /// PAIR_BY_CODE pairing wizard, on every host.
  static const String pairingGuide = '/pairing/guide';

  /// First-launch animated onboarding (方案A「三幕滑动」). The startup gate
  /// lands here instead of [pairingGuide] when unpaired; both CTAs hand off
  /// to the guide, so nothing else navigates to this route.
  static const String onboarding = '/onboarding';

  // --- desktop-only surfaces (T-103) ---

  /// History popup (tray / hotkey summon).
  static const String history = '/history';

  /// Desktop file list with lazy download.
  static const String files = '/files';

  /// 收藏 (2026-12): the file list page with its slice fixed to 已收藏.
  /// A rail tab of its own — a peer of [files], no longer one of its
  /// sub-items — so it stays reachable on the collapsed icon rail too.
  static const String favorites = '/favorites';

  /// 传输队列 (2026-12 同步大小限制): oversized captures waiting for a user
  /// decision. A rail tab of its own (between favorites and settings, arch
  /// §3.5) so the pending decisions stay reachable on every band.
  static const String transferQueue = '/transfer-queue';
}
