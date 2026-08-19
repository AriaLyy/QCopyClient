// T-27 contract tests — AndroidNotifications over flutter_local_notifications.
//
// Seams under test (pre-agreed in the task definition):
//   1. Kernel [NotificationInterface]: notifyFile / cancelAll (AC-T27-1).
//   2. Mobile extension surface: taps stream, permissionStatus,
//      requestPermission, showProgress / completeProgress / failProgress
//      (AC-T27-2 / AC-T27-3 / AC-T27-4).
//
// The real plugin's Android implementation talks over a single MethodChannel
// ('dexterous.com/flutter/local_notifications'). These tests mock that channel
// via TestDefaultBinaryMessengerBinding (no device required) and drive
// platform→Dart notification responses through handlePlatformMessage, so the
// contract covers exactly what the native side will see on a real device
// (T-37 carries the on-device verification items).
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/android_notifications.dart';

const MethodChannel _pluginChannel =
    MethodChannel('dexterous.com/flutter/local_notifications');

typedef _RecordedCall = (String, Object?);

/// In-memory double of the native side of flutter_local_notifications.
///
/// Records every Dart→platform method call and answers the small subset the
/// adapter uses; `deliverNotificationResponse` replays a platform→Dart
/// notification tap exactly the way the native plugin does.
class _FakeNotificationPlatform {
  final List<_RecordedCall> calls = [];

  /// Response for 'areNotificationsEnabled' (null = platform unknown).
  bool? areNotificationsEnabledResponse;

  /// Response for 'requestNotificationsPermission' (null = platform unknown).
  bool? requestPermissionResponse;

  /// Response for 'getNotificationAppLaunchDetails'.
  Map<Object?, Object?>? launchDetails;

  /// When set, the recorded method throws a PlatformException (failure path).
  String? failOnMethod;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pluginChannel, _handleCall);
  }

  Future<Object?> _handleCall(MethodCall call) async {
    calls.add((call.method, call.arguments));
    if (call.method == failOnMethod) {
      throw PlatformException(code: 'plugin_error', message: 'channel failure');
    }
    switch (call.method) {
      case 'initialize':
        return true;
      case 'areNotificationsEnabled':
        return areNotificationsEnabledResponse;
      case 'requestNotificationsPermission':
        return requestPermissionResponse;
      case 'getNotificationAppLaunchDetails':
        return launchDetails;
      default:
        return null;
    }
  }

  /// Delivers a 'didReceiveNotificationResponse' message to the Dart plugin,
  /// mimicking the native side reporting a user tap (body or action button).
  Future<void> deliverNotificationResponse({
    int? id,
    String? actionId,
    String? payload,
    int responseType = 0, // 0 = selectedNotification, 1 = action
  }) async {
    final call = MethodCall('didReceiveNotificationResponse', <String, Object?>{
      'notificationId': id,
      'actionId': actionId,
      'input': null,
      'payload': payload,
      'notificationResponseType': responseType,
    });
    final data = const StandardMethodCodec().encodeMethodCall(call);
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      _pluginChannel.name,
      data,
      (ByteData? _) {},
    );
  }

  List<Map<String, Object?>> get showCalls => calls
      .where((c) => c.$1 == 'show')
      .map((c) => Map<String, Object?>.from(c.$2! as Map))
      .toList();

  Map<String, Object?> get lastShowCall => showCalls.last;

  static Map<String, Object?> platformSpecifics(Map<String, Object?> showArgs) =>
      Map<String, Object?>.from(showArgs['platformSpecifics'] as Map? ?? {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeNotificationPlatform fake;
  late AndroidNotifications notifications;

  setUp(() {
    fake = _FakeNotificationPlatform();
    fake.install();
    notifications = AndroidNotifications();
  });

  tearDown(() {
    notifications.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pluginChannel, null);
  });

  group('AC-T27-1: notifyFile / cancelAll contract', () {
    test('notifyFile posts on the file_receipt channel with title/body and '
        'storageKey payload', () async {
      await notifications.notifyFile(
        title: 'QCopy 收到文件',
        body: 'report.pdf · 2.1MB · 来自 Mac-MBP',
        storageKey: 'sha256:abc123',
      );

      expect(fake.showCalls, hasLength(1));
      final args = fake.lastShowCall;
      expect(args['title'], 'QCopy 收到文件');
      expect(args['body'], 'report.pdf · 2.1MB · 来自 Mac-MBP');
      expect(args['id'], isA<int>());
      final payload = jsonDecode(args['payload'] as String) as Map<String, dynamic>;
      expect(payload['kind'], 'file');
      expect(payload['storageKey'], 'sha256:abc123');
      expect(_FakeNotificationPlatform.platformSpecifics(args)['channelId'],
          'file_receipt');
    });

    test('first use initializes the plugin and registers both channels once',
        () async {
      await notifications.notifyFile(title: 'a', body: 'b');
      await notifications.notifyFile(title: 'c', body: 'd');

      expect(fake.calls.where((c) => c.$1 == 'initialize'), hasLength(1));
      final channelIds = fake.calls
          .where((c) => c.$1 == 'createNotificationChannel')
          .map((c) => (c.$2! as Map)['id'])
          .toList();
      expect(channelIds, containsAll(<String>['file_receipt', 'share_progress']));
    });

    test('cancelAll clears every shown notification', () async {
      await notifications.notifyFile(title: 'a', body: 'b');
      await notifications.cancelAll();

      expect(fake.calls.map((c) => c.$1), contains('cancelAll'));
    });

    test('notifyFile rejects an empty title (input validation)', () async {
      expect(
        () => notifications.notifyFile(title: '  ', body: 'b'),
        throwsArgumentError,
      );
      // Nothing reached the platform side.
      expect(fake.showCalls, isEmpty);
    });

    test('notifyFile without storageKey posts a metadata-less payload '
        '(text/image receipt boundary)', () async {
      await notifications.notifyFile(title: 't', body: 'b');

      final payload =
          jsonDecode(fake.lastShowCall['payload'] as String) as Map<String, dynamic>;
      expect(payload.containsKey('storageKey'), isFalse);
    });

    test('platform channel failures propagate to the caller (no silent drop)',
        () async {
      fake.failOnMethod = 'show';

      await expectLater(
        notifications.notifyFile(title: 't', body: 'b'),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('AC-T27-2: notification taps carry dedupHash/storageKey', () {
    test('foreground tap emits a NotificationTap with parsed payload',
        () async {
      final taps = <NotificationTap>[];
      final sub = notifications.taps.listen(taps.add);

      await notifications.notifyFile(
        title: 't',
        body: 'b',
        storageKey: 'sha256:k1',
        dedupHash: 'h1',
      );
      await fake.deliverNotificationResponse(
        id: 1,
        payload: '{"kind":"file","storageKey":"sha256:k1","dedupHash":"h1"}',
      );
      await pumpEventQueue();

      expect(taps, hasLength(1));
      expect(taps.single.storageKey, 'sha256:k1');
      expect(taps.single.dedupHash, 'h1');
      expect(taps.single.isRetryAction, isFalse);
      await sub.cancel();
    });

    test('cold-start launch notification reaches a subscriber that attached '
        'before initialization', () async {
      fake.launchDetails = <Object?, Object?>{
        'notificationLaunchedApp': true,
        'notificationResponse': <Object?, Object?>{
          'notificationId': 5,
          'actionId': null,
          'input': null,
          'notificationResponseType': 0,
          'payload': '{"kind":"file","storageKey":"sha256:cold","dedupHash":"hc"}',
        },
      };

      final taps = <NotificationTap>[];
      final sub = notifications.taps.listen(taps.add);

      // Any adapter call drives lazy initialization.
      await notifications.permissionStatus();
      await pumpEventQueue();

      expect(taps, hasLength(1));
      expect(taps.single.storageKey, 'sha256:cold');
      expect(taps.single.dedupHash, 'hc');
      await sub.cancel();
    });

    test('cold-start launch notification replays to a late subscriber',
        () async {
      fake.launchDetails = <Object?, Object?>{
        'notificationLaunchedApp': true,
        'notificationResponse': <Object?, Object?>{
          'notificationId': 5,
          'actionId': null,
          'input': null,
          'notificationResponseType': 0,
          'payload': '{"kind":"file","storageKey":"sha256:cold"}',
        },
      };

      await notifications.permissionStatus(); // initialize first

      final taps = <NotificationTap>[];
      final sub = notifications.taps.listen(taps.add);
      await pumpEventQueue();

      expect(taps, hasLength(1));
      expect(taps.single.storageKey, 'sha256:cold');
      await sub.cancel();
    });

    test('launch without a notification produces no tap (boundary)', () async {
      fake.launchDetails = <Object?, Object?>{
        'notificationLaunchedApp': false,
      };

      final taps = <NotificationTap>[];
      final sub = notifications.taps.listen(taps.add);
      await notifications.permissionStatus();
      await pumpEventQueue();

      expect(taps, isEmpty);
      await sub.cancel();
    });

    test('malformed payload yields a tap with null fields instead of throwing',
        () async {
      final taps = <NotificationTap>[];
      final sub = notifications.taps.listen(taps.add);

      await notifications.notifyFile(title: 't', body: 'b');
      await fake.deliverNotificationResponse(id: 2, payload: 'not-json');
      await pumpEventQueue();

      expect(taps, hasLength(1));
      expect(taps.single.storageKey, isNull);
      expect(taps.single.dedupHash, isNull);
      expect(taps.single.rawPayload, 'not-json');
      await sub.cancel();
    });
  });

  group('AC-T27-3: POST_NOTIFICATIONS three-state permission', () {
    test('permissionStatus is granted when notifications are enabled '
        '(also the API<33 default-granted shape, A-ARCH-7)', () async {
      fake.areNotificationsEnabledResponse = true;

      expect(await notifications.permissionStatus(),
          NotificationPermissionStatus.granted);
      expect(fake.calls.map((c) => c.$1), contains('areNotificationsEnabled'));
    });

    test('permissionStatus is denied when the OS reports disabled',
        () async {
      fake.areNotificationsEnabledResponse = false;

      expect(await notifications.permissionStatus(),
          NotificationPermissionStatus.denied);
    });

    test('permissionStatus is notDetermined when the platform answers unknown',
        () async {
      fake.areNotificationsEnabledResponse = null;

      expect(await notifications.permissionStatus(),
          NotificationPermissionStatus.notDetermined);
    });

    test('requestPermission is granted when the user accepts the prompt',
        () async {
      fake.requestPermissionResponse = true;

      expect(await notifications.requestPermission(),
          NotificationPermissionStatus.granted);
      expect(fake.calls.map((c) => c.$1),
          contains('requestNotificationsPermission'));
    });

    test('requestPermission is denied when the user rejects the prompt '
        '(PM decision 3)', () async {
      fake.requestPermissionResponse = false;

      expect(await notifications.requestPermission(),
          NotificationPermissionStatus.denied);
    });
  });

  group('AC-T27-4: cold-start share progress sequence', () {
    test('showProgress renders a determinate progress bar on share_progress',
        () async {
      await notifications.showProgress(7, '正在发送 设计稿.zip', 0.47);

      final args = fake.lastShowCall;
      expect(args['id'], 7);
      expect(args['title'], '正在发送 设计稿.zip');
      final ps = _FakeNotificationPlatform.platformSpecifics(args);
      expect(ps['channelId'], 'share_progress');
      expect(ps['showProgress'], isTrue);
      expect(ps['maxProgress'], 100);
      expect(ps['progress'], 47);
      expect(ps['indeterminate'], isFalse);
      expect(ps['onlyAlertOnce'], isTrue);
    });

    test('showProgress with null fraction renders indeterminate progress',
        () async {
      await notifications.showProgress(8, '正在发送', null);

      final ps = _FakeNotificationPlatform.platformSpecifics(fake.lastShowCall);
      expect(ps['indeterminate'], isTrue);
      expect(ps['progress'], 0);
    });

    test('progress update → completion keeps the same notification id',
        () async {
      await notifications.showProgress(9, '正在发送 设计稿.zip', 0.9);
      await notifications.completeProgress(
        9,
        '设计稿.zip · 18MB · 已推送到 2 台设备',
        title: '已同步',
      );

      final shows = fake.showCalls;
      expect(shows, hasLength(2));
      expect(shows.first['id'], 9);
      expect(shows.last['id'], 9);
      expect(shows.last['title'], '已同步');
      expect(shows.last['body'], '设计稿.zip · 18MB · 已推送到 2 台设备');
      final ps = _FakeNotificationPlatform.platformSpecifics(shows.last);
      expect(ps['showProgress'], isFalse);
    });

    test('completeProgress without a prior show falls back to the summary as '
        'title (boundary)', () async {
      await notifications.completeProgress(3, '已同步');

      final args = fake.lastShowCall;
      expect(args['title'], '已同步');
      expect(args['body'], '已同步');
    });

    test('failProgress shows the failure with a retry action button',
        () async {
      await notifications.showProgress(11, '正在发送 设计稿.zip', 0.3);
      await notifications.failProgress(
        11,
        '网络中断',
        retryAction: () {},
        title: '发送失败',
      );

      final args = fake.lastShowCall;
      expect(args['id'], 11);
      expect(args['title'], '发送失败');
      expect(args['body'], '网络中断');
      final ps = _FakeNotificationPlatform.platformSpecifics(args);
      final actions = (ps['actions'] as List).cast<Map>();
      expect(actions, hasLength(1));
      expect(actions.single['id'], 'qcopy_retry');
    });

    test('retry action tap invokes the registered callback and flags the tap',
        () async {
      var retried = false;
      final taps = <NotificationTap>[];
      final sub = notifications.taps.listen(taps.add);

      await notifications.failProgress(
        21,
        '网络中断',
        retryAction: () => retried = true,
      );
      await fake.deliverNotificationResponse(
        id: 21,
        actionId: 'qcopy_retry',
        payload: '{"kind":"progress"}',
        responseType: 1,
      );
      await pumpEventQueue();

      expect(retried, isTrue);
      expect(taps, hasLength(1));
      expect(taps.single.isRetryAction, isTrue);
      await sub.cancel();
    });

    test('cancelAll drops registered retry actions (boundary)', () async {
      var retried = false;
      final taps = <NotificationTap>[];
      final sub = notifications.taps.listen(taps.add);

      await notifications.failProgress(
        31,
        '网络中断',
        retryAction: () => retried = true,
      );
      await notifications.cancelAll();
      await fake.deliverNotificationResponse(
        id: 31,
        actionId: 'qcopy_retry',
        responseType: 1,
      );
      await pumpEventQueue();

      expect(retried, isFalse);
      await sub.cancel();
    });
  });
}
