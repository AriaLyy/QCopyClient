/// macOS system notification stub (T-16 scaffold).
///
/// Placeholder injected via [notificationProvider]. The real implementation —
/// UNUserNotificationCenter for file-type clip notifications (US-T06) — lands
/// in T-18. All methods throw [UnimplementedError] until then.
library;

/// Parameters for a desktop notification (spec §7 file notifications).
///
/// Kept simple for T-16; T-18 expands as needed.
class DesktopNotification {
  /// Constructs a notification request.
  const DesktopNotification({
    required this.title,
    required this.body,
    this.actionCallback,
  });

  /// Short visible title.
  final String title;

  /// Longer body text.
  final String body;

  /// Optional deep-link / action identifier (e.g. open file list).
  final String? actionCallback;
}

/// Stub macOS notification adapter.
///
/// TODO(T-18): implement NotificationInterface (qcopy_sync platform interface)
/// and wrap UNUserNotificationCenter.
class MacosNotification {
  /// Constructs the stub.
  const MacosNotification();

  /// Requests notification authorization from the OS.
  ///
  /// TODO(T-18): wrap UNUserNotificationCenter requestAuthorization.
  Future<bool> requestAuthorization() {
    throw UnimplementedError(
      'MacosNotification.requestAuthorization — implement in T-18',
    );
  }

  /// Shows [notification] to the user.
  ///
  /// TODO(T-18): wrap UNUserNotificationCenter add.
  Future<void> show(DesktopNotification notification) {
    throw UnimplementedError(
      'MacosNotification.show — implement in T-18',
    );
  }
}
