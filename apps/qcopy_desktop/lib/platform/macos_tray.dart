/// macOS system tray (NSStatusItem) stub (T-16 scaffold).
///
/// Placeholder injected via [trayProvider]. The real implementation — tray
/// icon with connection-status dot (green/yellow/red), tooltip, context menu,
/// reconnect pulse — lands in T-19 (D-F04 / US-T11).
library;

/// Semantic tray status aligned with connection state machine (spec §7.7).
enum TrayStatus {
  /// Online — green solid dot.
  online,

  /// Reconnecting — yellow pulsing dot.
  reconnecting,

  /// Offline — red solid dot.
  offline,

  /// Pairing — brand indigo dot.
  pairing,

  /// Sync paused — hollow dot with slash overlay.
  paused,
}

/// Stub macOS tray adapter.
///
/// TODO(T-19): implement tray_manager or native NSStatusItem integration,
/// driven by connectionProvider state changes.
class MacosTray {
  /// Constructs the stub.
  const MacosTray();

  /// Initializes the NSStatusItem with a default icon.
  ///
  /// TODO(T-19): create the status item and set the template image.
  Future<void> init() {
    throw UnimplementedError('MacosTray.init — implement in T-19');
  }

  /// Updates the tray icon status dot + tooltip to reflect [status].
  ///
  /// TODO(T-19): map status to icon/dot/tooltip (spec §7.7).
  Future<void> setStatus(TrayStatus status) {
    throw UnimplementedError('MacosTray.setStatus — implement in T-19');
  }
}
