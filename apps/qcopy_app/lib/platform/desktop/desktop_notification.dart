/// Desktop system-notification adapter (T-18 / US-T06).
///
/// Implements [NotificationInterface] by wrapping the host notification center
/// through a [NotificationBackend] (DIP): [LocalNotifierBackend] in production
/// (local_notifier drives macOS NSUserNotificationCenter and the Windows
/// Toast API, so neither host needs runner-side native code), an in-memory
/// double in tests. This keeps the authorization + posting + tap-routing LOGIC
/// fully unit-testable without touching a notification center.
///
/// File-type clip notifications (BR-T03) carry an optional [storageKey] so
/// the platform layer can register a lazy-download action (US-T07). When the
/// user taps a notification, [onFileNotificationTap] fires with the
/// storage_key, enabling the UI to deep-link to the file list view and
/// trigger the download (AC-T18-2).
library;

import 'dart:async';

import 'package:qcopy_sync/qcopy_sync.dart';

/// Abstract notification backend for a desktop notification center.
///
/// Decouples [DesktopNotification] from the concrete platform mechanism so the
/// notification LOGIC is unit-testable with an in-memory double (no real
/// notification center required in `flutter test`). The production
/// implementation is [LocalNotifierBackend].
abstract class NotificationBackend {
  /// Requests notification authorization from the OS.
  ///
  /// Returns `true` if the user granted (or previously granted) permission.
  Future<bool> requestAuthorization();

  /// Posts a notification with [title], [body], and optional [storageKey].
  ///
  /// Returns the platform-assigned notification identifier, which can be used
  /// later for tap dispatch via [activations].
  Future<int> showNotification({
    required String title,
    required String body,
    String? storageKey,
  });

  /// Cancels all previously delivered notifications.
  Future<void> cancelAllNotifications();

  /// Emits the notification identifier each time the user taps a notification.
  ///
  /// [DesktopNotification] subscribes to this stream and looks up the
  /// [storageKey] associated with the tapped notification to fire
  /// [DesktopNotification.onFileNotificationTap].
  Stream<int> get activations;
}

/// Desktop [NotificationInterface] implementation (US-T06).
///
/// Authorization is requested lazily before the first notification (only
/// once per instance). Each posted notification's [storageKey] is stored so
/// tap events can be routed back to [onFileNotificationTap] for lazy-download
/// deep-linking (AC-T18-2 / BR-T03).
class DesktopNotification implements NotificationInterface {
  /// Creates the desktop notification adapter.
  ///
  /// [backend] is the host's notification mechanism; the composition root
  /// selects it ([LocalNotifierBackend] on both desktop hosts), tests inject an
  /// in-memory double.
  DesktopNotification({required NotificationBackend backend})
      : _backend = backend {
    _subscription = _backend.activations.listen(_handleActivation);
  }

  final NotificationBackend _backend;
  StreamSubscription<int>? _subscription;

  /// Maps notification id → storageKey for tap dispatch.
  final Map<int, String?> _storageKeyById = {};

  bool _authorized = false;

  /// Callback fired when the user taps a file notification that carries a
  /// non-null storageKey. Set by the DI layer to navigate to the file list
  /// view and trigger lazy download (AC-T18-2).
  void Function(String storageKey)? onFileNotificationTap;

  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    await _ensureAuthorized();

    final id = await _backend.showNotification(
      title: title,
      body: body,
      storageKey: storageKey,
    );
    _storageKeyById[id] = storageKey;
  }

  @override
  Future<void> cancelAll() async {
    await _backend.cancelAllNotifications();
    _storageKeyById.clear();
  }

  /// Requests OS authorization exactly once per instance.
  Future<void> _ensureAuthorized() async {
    if (_authorized) return;
    _authorized = await _backend.requestAuthorization();
  }

  /// Handles a tap activation: looks up the storageKey by notification id and
  /// fires [onFileNotificationTap] if the notification carried one.
  void _handleActivation(int notificationId) {
    final storageKey = _storageKeyById[notificationId];
    if (storageKey != null && storageKey.isNotEmpty) {
      onFileNotificationTap?.call(storageKey);
    }
  }

  /// Releases the activation subscription.
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
