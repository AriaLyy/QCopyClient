/// macOS system notification adapter — UNUserNotificationCenter (T-18 / US-T06).
///
/// Implements [NotificationInterface] for macOS by wrapping
/// UNUserNotificationCenter via a [NotificationBackend] (DIP):
/// [MethodChannelNotificationBackend] in production, an in-memory double in
/// tests. This keeps the authorization + posting + tap-routing LOGIC fully
/// unit-testable without any platform channels.
///
/// File-type clip notifications (BR-T03) carry an optional [storageKey] so
/// the platform layer can register a lazy-download action (US-T07). When the
/// user taps a notification, [onFileNotificationTap] fires with the
/// storage_key, enabling the UI to deep-link to the file list view and
/// trigger the download (AC-T18-2).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Abstract notification backend for macOS UNUserNotificationCenter.
///
/// Decouples [DesktopNotification] from the concrete platform mechanism so the
/// notification LOGIC is unit-testable with an in-memory double (no real
/// notification center required in `flutter test`). The production
/// implementation ([MethodChannelNotificationBackend]) wraps a MethodChannel
/// to the native UNUserNotificationCenter.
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

/// Production [NotificationBackend] backed by a MethodChannel to the native
/// macOS UNUserNotificationCenter.
///
/// The native side (Swift/ObjC) registers a UNUserNotificationCenterDelegate,
/// requests authorization, posts UNNotificationRequests, and forwards
/// `didReceive` activation events back through the channel.
class MethodChannelNotificationBackend implements NotificationBackend {
  MethodChannelNotificationBackend()
      : _channel = const MethodChannel('com.qcopy.desktop/notifications');

  @visibleForTesting
  MethodChannelNotificationBackend.withChannel(this._channel);

  final MethodChannel _channel;

  final StreamController<int> _activationController =
      StreamController<int>.broadcast();

  @override
  Stream<int> get activations => _activationController.stream;

  @override
  Future<bool> requestAuthorization() async {
    final result = await _channel.invokeMethod<bool>('requestAuthorization');
    return result ?? false;
  }

  @override
  Future<int> showNotification({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    final id = await _channel.invokeMethod<int>('showNotification', {
      'title': title,
      'body': body,
      'storageKey': storageKey,
    });
    return id ?? 0;
  }

  @override
  Future<void> cancelAllNotifications() async {
    await _channel.invokeMethod<void>('cancelAllNotifications');
  }

  /// Called by the native side to report a notification tap.
  /// Wired via the MethodChannel handler set in [DesktopNotification].
  void handleActivation(int notificationId) {
    _activationController.add(notificationId);
  }
}

/// macOS [NotificationInterface] implementation backed by
/// UNUserNotificationCenter.
///
/// Authorization is requested lazily before the first notification (only
/// once per instance). Each posted notification's [storageKey] is stored so
/// tap events can be routed back to [onFileNotificationTap] for lazy-download
/// deep-linking (AC-T18-2 / BR-T03).
class DesktopNotification implements NotificationInterface {
  /// Creates the macOS notification adapter.
  ///
  /// [backend] provides the raw UNUserNotificationCenter access. In production
  /// this is a [MethodChannelNotificationBackend]; in tests an in-memory
  /// double is injected.
  DesktopNotification({NotificationBackend? backend})
      : _backend = backend ?? MethodChannelNotificationBackend() {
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
