/// local_notifier-backed notification backend (T-45 / US-T06 Windows arm).
///
/// Implements [NotificationBackend] over the `local_notifier` plugin
/// (Windows Toast). No MethodChannel and no native code: the plugin posts
/// unpackaged-app toasts and reports clicks through Dart callbacks, which
/// are bridged to the integer-id [activations] stream that
/// [DesktopNotification] expects.
///
/// Windows has no per-app authorization prompt API accessible from Flutter,
/// so [requestAuthorization] resolves to true (the OS may show its own
/// one-time "allow notifications" banner; denial surfaces as no-op toasts,
/// not errors).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:local_notifier/local_notifier.dart';

import 'desktop_notification.dart' show NotificationBackend;

/// Signature for the notification factory seam (test injection).
typedef LocalNotificationFactory = LocalNotification Function(
  String identifier,
  String title,
  String body,
);

/// Production Windows notification backend backed by local_notifier.
class LocalNotifierBackend implements NotificationBackend {
  /// Creates the backend. `localNotifier.setup(appName:)` must have been
  /// called once at startup (see main.dart). [factory] overrides Toast
  /// creation in tests ([visibleForTesting] seam).
  LocalNotifierBackend({
    @visibleForTesting LocalNotificationFactory? factory,
  }) : _factory = factory ?? _defaultFactory;

  static LocalNotification _defaultFactory(
    String identifier,
    String title,
    String body,
  ) {
    return LocalNotification(
      identifier: identifier,
      title: title,
      body: body,
    );
  }

  final LocalNotificationFactory _factory;

  final StreamController<int> _activations =
      StreamController<int>.broadcast();

  final List<LocalNotification> _active = [];
  int _nextId = 0;

  @override
  Stream<int> get activations => _activations.stream;

  @override
  Future<bool> requestAuthorization() async => true;

  @override
  Future<int> showNotification({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    final id = _nextId++;
    final notification = _factory('qcopy-$id', title, body);
    // Bridge the plugin's VoidCallback click into the int-id activations
    // contract; DesktopNotification maps id → storageKey for deep-linking.
    notification.onClick = () => _activations.add(id);
    await notification.show();
    _active.add(notification);
    return id;
  }

  @override
  Future<void> cancelAllNotifications() async {
    for (final notification in List<LocalNotification>.of(_active)) {
      try {
        await notification.close();
      } on Object {
        // Already dismissed by the user / system — keep cancelling the rest.
      }
    }
    _active.clear();
  }
}
