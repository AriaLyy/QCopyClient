// Platform-agnostic system-notification contract (T-18 / US-T06).
//
// qcopy_sync depends on this abstract interface (DIP); each app injects a
// concrete platform implementation:
//   - macOS: UNUserNotificationCenter — see MacosNotification.
//   - Windows: Toast (future).
//   - Mobile: notification channels (future).
//
// The contract models the single notification surface the sync core needs:
// a file-type clip notification with an optional content-addressed
// storage_key that the platform layer can turn into a deep-link / lazy-download
// action when the user taps it.
//
// This file is pure Dart (zero host-framework dependency) so it can be shared
// across every platform and unit-tested without Flutter.
library;

/// Contract for platform-injected system notifications (DIP boundary).
///
/// Method-level responsibility split (ISP): showing a single file notification
/// and cancelling all pending notifications are independent operations so
/// callers depend only on what they use.
///
/// Declared as a plain `abstract class` (not `abstract interface class`) so
/// that concrete platform implementations in the app package can `implement`
/// it across library boundaries.
abstract class NotificationInterface {
  /// Shows a file-clip notification to the user.
  ///
  /// [title] is the short visible heading. [body] is the longer description.
  /// [storageKey] is the optional content-addressed key of the file; the
  /// platform implementation may use it to build a deep-link / lazy-download
  /// action (US-T07) when the user taps the notification (BR-T03).
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  });

  /// Cancels all previously shown notifications.
  ///
  /// Called on app shutdown or when the user clears the notification surface.
  Future<void> cancelAll();
}
