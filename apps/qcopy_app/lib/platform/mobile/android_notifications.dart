/// Android system notification adapter — flutter_local_notifications (T-27).
///
/// Implements the kernel [NotificationInterface] (file receipts + cancelAll,
/// BR-T03 / US-T06) and adds the mobile-only notification surface the UI
/// designs require (UI §2.4): POST_NOTIFICATIONS permission states, a merged
/// notification-tap event stream, and cold-start share progress notifications
/// with a retry action (PM decision 1/3).
///
/// ISP: the progress/tap/permission surface lives here as an extension of the
/// concrete adapter — the kernel contract stays untouched; mobile consumers
/// reach the extension through [mobileNotificationsProvider] (di wiring).
///
/// Testability: the adapter wraps an [AndroidFlutterLocalNotificationsPlugin]
/// whose every operation crosses one MethodChannel
/// ('dexterous.com/flutter/local_notifications'). Contract tests mock that
/// channel (see test/data/platform/android_notifications_test.dart); on-device
/// behavior is carried by the T-37 checklist.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Notification channel ids registered at initialization.
///
/// Channels are runtime entities on Android 8+ (created via
/// [AndroidFlutterLocalNotificationsPlugin.createNotificationChannel]); the
/// Manifest counterpart is the POST_NOTIFICATIONS permission declaration.
/// The human-visible channel names below surface in the system notification
/// settings only — localization of channel names is deferred (channels cannot
/// be renamed after creation without deleting them; see T-27 遗留问题).
abstract final class QCopyNotificationChannels {
  /// File receipts: incoming file_small / file_large clips (US-T06).
  static const String fileReceipt = 'file_receipt';

  /// Cold-start share progress: uploading → completed / failed + retry.
  static const String shareProgress = 'share_progress';

  /// Display name for [fileReceipt] (system settings only).
  static const String fileReceiptName = '文件接收';

  /// Display name for [shareProgress] (system settings only).
  static const String shareProgressName = '分享进度';
}

/// Three-state POST_NOTIFICATIONS status (PM decision 3 / UI §2.4).
///
/// * [granted] — notifications enabled (on API < 33 this is the install-time
///   default, A-ARCH-7).
/// * [denied] — the OS reports notifications disabled / the user rejected the
///   prompt; consumers show the degraded in-app banner + settings hint.
/// * [notDetermined] — the platform answered "unknown" (no decision recorded).
enum NotificationPermissionStatus { granted, denied, notDetermined }

/// A user interaction with a QCopy notification.
///
/// Carries the payload fields the assistant page needs to locate the item
/// (US-T06 AC2 / UI §2.4): [storageKey] deep-links lazy downloads,
/// [dedupHash] locates the history entry.
class NotificationTap {
  /// Creates a tap event.
  const NotificationTap({
    this.id,
    this.storageKey,
    this.dedupHash,
    this.isRetryAction = false,
    this.rawPayload,
  });

  /// The notification id, when the platform reports it.
  final int? id;

  /// Content-addressed key carried by the tapped notification, if any.
  final String? storageKey;

  /// Dedup hash carried by the tapped notification, if any.
  final String? dedupHash;

  /// Whether the tap hit the failure notification's retry action button.
  final bool isRetryAction;

  /// The raw payload string as delivered by the platform (pre-parse).
  final String? rawPayload;

  @override
  String toString() =>
      'NotificationTap(id: $id, storageKey: $storageKey, dedupHash: $dedupHash,'
      ' isRetryAction: $isRetryAction, rawPayload: $rawPayload)';
}

/// Android [NotificationInterface] implementation plus the mobile extension
/// surface (progress notifications, taps, permission).
///
/// Construction is pure — no platform channels are touched until the first
/// public call, which lazily initializes the plugin (registers the response
/// callback, creates both channels, reads cold-start launch details). This
/// lets the DI graph resolve the adapter in tests without channel mocks.
class AndroidNotifications implements NotificationInterface {
  /// Creates the adapter.
  ///
  /// [plugin] is injectable for tests; production uses the shared method
  /// channel through a default [AndroidFlutterLocalNotificationsPlugin].
  /// [retryActionLabel] is the visible title of the retry action button —
  /// callers owning localization (T-29/T-31) should pass a localized label.
  AndroidNotifications({
    AndroidFlutterLocalNotificationsPlugin? plugin,
    String retryActionLabel = '重试',
  })  : _plugin = plugin ?? AndroidFlutterLocalNotificationsPlugin(),
        _retryActionLabel = retryActionLabel;

  /// Action id used for the failure notification's retry button.
  static const String _retryActionId = 'qcopy_retry';

  final AndroidFlutterLocalNotificationsPlugin _plugin;
  final String _retryActionLabel;

  late final StreamController<NotificationTap> _tapsController =
      StreamController<NotificationTap>.broadcast(
    onListen: _flushColdStartTap,
  );

  /// Retry callbacks registered by notification id (failProgress).
  final Map<int, VoidCallback> _retryActions = {};

  /// Last progress title per notification id (completion/failure fallback).
  final Map<int, String> _lastProgressTitles = {};

  NotificationTap? _pendingColdStartTap;
  bool _coldStartFlushed = false;
  int _nextFileNotificationId = 1;
  Future<void>? _initialization;

  // -------------------------------------------------------------------------
  // Kernel interface (NotificationInterface)
  // -------------------------------------------------------------------------

  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
    String? dedupHash,
  }) async {
    if (title.trim().isEmpty) {
      throw ArgumentError.value(title, 'title', 'must not be empty');
    }
    await _ensureInitialized();
    final id = _nextFileNotificationId++;
    await _plugin.show(
      id,
      title,
      body,
      notificationDetails: _fileReceiptDetails(),
      payload: _encodePayload(
        kind: 'file',
        storageKey: storageKey,
        dedupHash: dedupHash,
      ),
    );
  }

  @override
  Future<void> cancelAll() async {
    await _ensureInitialized();
    await _plugin.cancelAll();
    _retryActions.clear();
    _lastProgressTitles.clear();
  }

  // -------------------------------------------------------------------------
  // Mobile extension surface (ISP: independent of the kernel interface)
  // -------------------------------------------------------------------------

  /// Current POST_NOTIFICATIONS status (query, no prompt).
  Future<NotificationPermissionStatus> permissionStatus() async {
    await _ensureInitialized();
    return _mapPermission(await _plugin.areNotificationsEnabled());
  }

  /// Prompts for POST_NOTIFICATIONS (no-op below API 33, where the install
  /// default is granted) and returns the resulting status.
  Future<NotificationPermissionStatus> requestPermission() async {
    await _ensureInitialized();
    return _mapPermission(await _plugin.requestNotificationsPermission());
  }

  /// Notification tap events, cold-start launch tap and foreground taps
  /// merged into one stream.
  ///
  /// The cold-start tap (app launched from a notification) is captured during
  /// lazy initialization and replayed to the first subscriber; subscribers
  /// that attach before initialization completes receive it live.
  Stream<NotificationTap> get taps => _tapsController.stream;

  /// Updates (or creates) the progress notification for [id].
  ///
  /// [fraction] is 0.0–1.0; `null` renders an indeterminate bar.
  Future<void> showProgress(int id, String title, double? fraction) async {
    await _ensureInitialized();
    _lastProgressTitles[id] = title;
    final clamped = fraction?.clamp(0.0, 1.0);
    await _plugin.show(
      id,
      title,
      null,
      notificationDetails: AndroidNotificationDetails(
        QCopyNotificationChannels.shareProgress,
        QCopyNotificationChannels.shareProgressName,
        channelDescription: '冷启动分享的上传进度与结果',
        importance: Importance.low,
        priority: Priority.low,
        onlyAlertOnce: true,
        ongoing: true,
        showProgress: true,
        maxProgress: 100,
        progress: clamped == null ? 0 : (clamped * 100).round(),
        indeterminate: clamped == null,
      ),
      payload: _encodePayload(kind: 'progress'),
    );
  }

  /// Replaces the progress notification for [id] with a completion notice.
  ///
  /// [title] defaults to the last [showProgress] title for [id] (fallback:
  /// [summary]) so callers that own localization can pass their own.
  Future<void> completeProgress(int id, String summary, {String? title}) async {
    await _ensureInitialized();
    final resolvedTitle = title ?? _lastProgressTitles[id] ?? summary;
    await _plugin.show(
      id,
      resolvedTitle,
      summary,
      notificationDetails: AndroidNotificationDetails(
        QCopyNotificationChannels.shareProgress,
        QCopyNotificationChannels.shareProgressName,
        channelDescription: '冷启动分享的上传进度与结果',
        importance: Importance.low,
        priority: Priority.low,
        autoCancel: true,
        showProgress: false,
      ),
      payload: _encodePayload(kind: 'progress'),
    );
    _retryActions.remove(id);
    _lastProgressTitles.remove(id);
  }

  /// Replaces the progress notification for [id] with a failure notice
  /// carrying a retry action button.
  ///
  /// Tapping retry (or the notification body) routes through [taps]; the
  /// action tap additionally invokes [retryAction].
  Future<void> failProgress(
    int id,
    String reason, {
    required VoidCallback retryAction,
    String? title,
  }) async {
    await _ensureInitialized();
    _retryActions[id] = retryAction;
    final resolvedTitle = title ?? _lastProgressTitles[id] ?? reason;
    await _plugin.show(
      id,
      resolvedTitle,
      reason,
      notificationDetails: AndroidNotificationDetails(
        QCopyNotificationChannels.shareProgress,
        QCopyNotificationChannels.shareProgressName,
        channelDescription: '冷启动分享的上传进度与结果',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        autoCancel: true,
        showProgress: false,
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction(
            _retryActionId,
            _retryActionLabel,
            showsUserInterface: true,
          ),
        ],
      ),
      payload: _encodePayload(kind: 'progress'),
    );
  }

  /// Releases the tap stream. The adapter must not be used afterwards.
  void dispose() {
    _retryActions.clear();
    _lastProgressTitles.clear();
    _tapsController.close();
  }

  // -------------------------------------------------------------------------
  // Internals
  // -------------------------------------------------------------------------

  /// Lazy, idempotent initialization; reset on failure so a transient channel
  /// error does not permanently break the notification surface.
  Future<void> _ensureInitialized() async {
    final pending = _initialization;
    if (pending != null) {
      await pending;
      return;
    }
    final init = _initialize();
    _initialization = init;
    try {
      await init;
    } on Object {
      _initialization = null;
      rethrow;
    }
  }

  Future<void> _initialize() async {
    await _plugin.initialize(
      const AndroidInitializationSettings('@mipmap/ic_launcher'),
      onDidReceiveNotificationResponse: _onNotificationResponse,
    );
    await _plugin.createNotificationChannel(
      const AndroidNotificationChannel(
        QCopyNotificationChannels.fileReceipt,
        QCopyNotificationChannels.fileReceiptName,
        description: '收到的剪贴板文件通知',
        importance: Importance.defaultImportance,
      ),
    );
    await _plugin.createNotificationChannel(
      const AndroidNotificationChannel(
        QCopyNotificationChannels.shareProgress,
        QCopyNotificationChannels.shareProgressName,
        description: '冷启动分享的上传进度与结果',
        importance: Importance.low,
      ),
    );

    // Cold-start: the OS may have launched the app from a notification tap.
    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    final response = launchDetails?.notificationResponse;
    if (launchDetails?.didNotificationLaunchApp == true &&
        response != null) {
      _holdOrEmitColdStartTap(_tapFromResponse(response));
    }
  }

  AndroidNotificationDetails _fileReceiptDetails() =>
      const AndroidNotificationDetails(
        QCopyNotificationChannels.fileReceipt,
        QCopyNotificationChannels.fileReceiptName,
        channelDescription: '收到的剪贴板文件通知',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        category: AndroidNotificationCategory.message,
      );

  void _onNotificationResponse(NotificationResponse response) {
    _tapsController.add(_tapFromResponse(response));
    if (response.actionId == _retryActionId) {
      _retryActions[response.id]?.call();
    }
  }

  NotificationTap _tapFromResponse(NotificationResponse response) {
    String? storageKey;
    String? dedupHash;
    final raw = response.payload;
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          storageKey = decoded['storageKey'] as String?;
          dedupHash = decoded['dedupHash'] as String?;
        }
      } on FormatException {
        // Tolerate non-JSON payloads (e.g. posted by an older build); the
        // tap still flows with null locator fields.
      }
    }
    return NotificationTap(
      id: response.id,
      storageKey: storageKey,
      dedupHash: dedupHash,
      isRetryAction: response.actionId == _retryActionId,
      rawPayload: raw,
    );
  }

  /// Holds the cold-start tap until the first subscriber attaches; emits
  /// immediately if a subscriber is already listening.
  void _holdOrEmitColdStartTap(NotificationTap tap) {
    if (_coldStartFlushed) {
      _tapsController.add(tap);
    } else {
      _pendingColdStartTap = tap;
    }
  }

  void _flushColdStartTap() {
    if (_coldStartFlushed) return;
    _coldStartFlushed = true;
    final tap = _pendingColdStartTap;
    _pendingColdStartTap = null;
    if (tap != null) {
      _tapsController.add(tap);
    }
  }

  NotificationPermissionStatus _mapPermission(bool? granted) {
    if (granted == null) return NotificationPermissionStatus.notDetermined;
    return granted
        ? NotificationPermissionStatus.granted
        : NotificationPermissionStatus.denied;
  }

  String _encodePayload({
    required String kind,
    String? storageKey,
    String? dedupHash,
  }) =>
      jsonEncode(<String, Object?>{
        'kind': kind,
        if (storageKey != null) 'storageKey': storageKey,
        if (dedupHash != null) 'dedupHash': dedupHash,
      });
}
