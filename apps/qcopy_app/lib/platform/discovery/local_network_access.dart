/// The local-network entitlement seam.
///
/// Hosts differ here, and the difference is not cosmetic:
/// * **Android** — local network protection: implicit access while the app
///   targets SDK 36 or lower, but a *dangerous runtime permission*
///   (`ACCESS_LOCAL_NETWORK`) from SDK 37. Without it every LAN socket fails
///   with `EPERM`/`SocketException`, which in a discovery log is
///   indistinguishable from "no hub is answering".
/// * **macOS / iOS** — the OS prompts on first local-network use, driven by
///   `NSLocalNetworkUsageDescription` in the bundle, not by app code.
/// * **Windows** — no such concept.
///
/// Status and request are deliberately separate: [status] is cheap and never
/// shows UI, so discovery may consult it on every browse window, while
/// [request] is only ever called from an explicit user action. Collapsing the
/// two would let a background scan raise a permission dialog.
library;

/// Outcome of [LocalNetworkAccess.status] / [LocalNetworkAccess.request].
enum LanAccess {
  /// Local network sockets may be opened.
  granted,

  /// Not granted yet, and the host will show a prompt if asked.
  denied,

  /// Denied, and the host will not prompt again — the system settings screen
  /// is the only way back in.
  permanentlyDenied,
}

extension LanAccessX on LanAccess {
  bool get isGranted => this == LanAccess.granted;
}

/// Host-specific local-network entitlement.
abstract class LocalNetworkAccess {
  /// Name used in logs (`android`, `none`).
  String get id;

  /// Current entitlement. Never prompts, never throws.
  Future<LanAccess> status();

  /// Asks the user for local network access. Only call from a user action.
  Future<LanAccess> request();
}

/// Hosts with no app-visible entitlement (Windows; macOS/iOS are prompted by
/// the OS itself, so app code has nothing to ask for).
class AlwaysGrantedLocalNetwork implements LocalNetworkAccess {
  const AlwaysGrantedLocalNetwork();

  @override
  String get id => 'none';

  @override
  Future<LanAccess> status() async => LanAccess.granted;

  @override
  Future<LanAccess> request() async => LanAccess.granted;
}
