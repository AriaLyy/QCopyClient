// T-18 RED: tests for DesktopNotification — the macOS UNUserNotificationCenter
// adapter implementing NotificationInterface (AC-T18-2 file notification).
//
// The real UNUserNotificationCenter is not available in `flutter test`, so we
// inject an in-memory NotificationBackend double. This verifies the
// notification LOGIC — authorization, posting, tap-to-storageKey mapping, and
// cancelAll — independently of the OS notification center.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/desktop_notification.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('DesktopNotification', () {
    late RecordingNotificationBackend backend;
    late DesktopNotification notification;

    setUp(() {
      backend = RecordingNotificationBackend();
      notification = DesktopNotification(backend: backend);
    });

    test('implements NotificationInterface', () {
      expect(notification, isA<NotificationInterface>());
    });

    test(
        'AC-T18-2: notifyFile delegates to the backend with title, body, and '
        'storageKey', () async {
      await notification.notifyFile(
        title: 'New file',
        body: 'archive.zip is ready to download',
        storageKey: 'sha256-key1',
      );

      expect(backend.showCalls, hasLength(1));
      expect(backend.showCalls.single.title, 'New file');
      expect(backend.showCalls.single.body, 'archive.zip is ready to download');
      expect(backend.showCalls.single.storageKey, 'sha256-key1');
    });

    test('notifyFile works without a storageKey (no lazy-download action)',
        () async {
      await notification.notifyFile(
        title: 'Info',
        body: 'Something happened',
      );

      expect(backend.showCalls, hasLength(1));
      expect(backend.showCalls.single.storageKey, isNull);
    });

    test(
        'AC-T18-2: tapping a notification fires onFileNotificationTap with '
        'the storageKey', () async {
      var tappedKey = '';
      notification.onFileNotificationTap = (key) => tappedKey = key;

      await notification.notifyFile(
        title: 'File',
        body: 'big.iso',
        storageKey: 'sha256-bigfile',
      );

      // Simulate the OS delivering an activation event for the posted
      // notification. The activation arrives via the backend's stream, so we
      // pump the microtask queue to let the listener fire.
      backend.simulateTap(backend.showCalls.single.id);
      await Future<void>.delayed(Duration.zero);
      expect(tappedKey, 'sha256-bigfile');
    });

    test('cancelAll delegates to the backend', () async {
      await notification.notifyFile(title: 'A', body: 'a');
      await notification.notifyFile(title: 'B', body: 'b');

      await notification.cancelAll();

      expect(backend.cancelAllCalled, isTrue);
    });

    test('authorization is requested before the first notification',
        () async {
      await notification.notifyFile(title: 'T', body: 'b');

      expect(backend.authorizationRequested, isTrue);
      expect(backend.showCalls, hasLength(1));
    });

    test('authorization is requested only once across multiple notifications',
        () async {
      await notification.notifyFile(title: 'A', body: 'a');
      await notification.notifyFile(title: 'B', body: 'b');
      await notification.notifyFile(title: 'C', body: 'c');

      expect(backend.authorizationRequestCount, 1);
    });

    test('tap on a notification without storageKey does not fire callback',
        () async {
      var tapFired = false;
      notification.onFileNotificationTap = (_) => tapFired = true;

      await notification.notifyFile(title: 'No key', body: 'no key');

      backend.simulateTap(backend.showCalls.single.id);
      await Future<void>.delayed(Duration.zero);
      expect(tapFired, isFalse);
    });

    test('each notification gets a unique incrementing id', () async {
      await notification.notifyFile(title: 'A', body: 'a');
      await notification.notifyFile(title: 'B', body: 'b');
      await notification.notifyFile(title: 'C', body: 'c');

      final ids = backend.showCalls.map((c) => c.id).toList();
      expect(ids.toSet().length, 3); // all unique
    });
  });
}

// ----------------------------------------------------------------------
// Test helpers
// ----------------------------------------------------------------------

/// Record of a single showNotification call.
class ShowCall {
  ShowCall({
    required this.id,
    required this.title,
    required this.body,
    this.storageKey,
  });

  final int id;
  final String title;
  final String body;
  final String? storageKey;
}

/// In-memory [NotificationBackend] double for unit tests (no platform channels).
class RecordingNotificationBackend implements NotificationBackend {
  final List<ShowCall> showCalls = [];
  bool authorizationRequested = false;
  int authorizationRequestCount = 0;
  bool cancelAllCalled = false;
  int _nextId = 1;

  final StreamController<int> _activationController =
      StreamController<int>.broadcast();

  @override
  Stream<int> get activations => _activationController.stream;

  @override
  Future<bool> requestAuthorization() async {
    authorizationRequested = true;
    authorizationRequestCount++;
    return true;
  }

  @override
  Future<int> showNotification({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    final id = _nextId++;
    showCalls.add(ShowCall(
      id: id,
      title: title,
      body: body,
      storageKey: storageKey,
    ));
    return id;
  }

  @override
  Future<void> cancelAllNotifications() async {
    cancelAllCalled = true;
  }

  /// Simulates the user tapping the notification with [id], emitting on the
  /// activation stream that DesktopNotification subscribes to.
  void simulateTap(int id) {
    _activationController.add(id);
  }
}
