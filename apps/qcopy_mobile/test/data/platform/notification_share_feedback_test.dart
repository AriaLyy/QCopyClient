// T-29 (AC-T29-3 cold-start feedback): system-notification presentation tests.
//
// Seam under test: NotificationShareFeedback — the COLD-START half of PM
// decision ①. It drives the T-27 progress-notification surface
// (AndroidNotifications.showProgress / completeProgress / failProgress) which
// carries the share_progress channel and the retry action button. The adapter
// is faked by subclassing (construction is pure — no platform channels run).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/android_notifications.dart';
import 'package:qcopy_mobile/data/platform/notification_share_feedback.dart';

/// Recording double for the T-27 progress surface.
class _RecordingNotifications extends AndroidNotifications {
  final List<(int, String, double?)> progressCalls = [];
  final List<(int, String)> completions = [];
  final List<(int, String, VoidCallback)> failures = [];

  @override
  Future<void> showProgress(int id, String title, double? fraction) async {
    progressCalls.add((id, title, fraction));
  }

  @override
  Future<void> completeProgress(int id, String summary, {String? title}) async {
    completions.add((id, summary));
  }

  @override
  Future<void> failProgress(
    int id,
    String reason, {
    required VoidCallback retryAction,
    String? title,
  }) async {
    failures.add((id, reason, retryAction));
  }
}

void main() {
  group('AC-T29-3 NotificationShareFeedback (cold start)', () {
    test('progress then completion reuse one notification id', () {
      final notifications = _RecordingNotifications();
      final feedback = NotificationShareFeedback(notifications: notifications);

      feedback.showProgress('SENDING', null);
      feedback.complete('SENT');

      expect(notifications.progressCalls, hasLength(1));
      expect(notifications.progressCalls.single.$2, 'SENDING');
      expect(notifications.completions, hasLength(1));
      expect(
        notifications.completions.single.$1,
        notifications.progressCalls.single.$1,
        reason: 'the completion must update the progress notification',
      );
      expect(notifications.completions.single.$2, 'SENT');
    });

    test('failure registers a retry action that re-triggers the send', () {
      final notifications = _RecordingNotifications();
      final feedback = NotificationShareFeedback(notifications: notifications);
      var retries = 0;

      feedback.showProgress('SENDING', null);
      feedback.fail('FAILED (OFFLINE)', onRetry: () => retries++);

      final (id, reason, retry) = notifications.failures.single;
      expect(id, notifications.progressCalls.single.$1);
      expect(reason, 'FAILED (OFFLINE)');

      retry();
      expect(retries, 1);
    });

    test('the fraction passes through (determinate and indeterminate)', () {
      final notifications = _RecordingNotifications();
      final feedback = NotificationShareFeedback(notifications: notifications);

      feedback.showProgress('SENDING', 0.5);
      feedback.showProgress('SENDING', null);

      expect(notifications.progressCalls.first.$3, 0.5);
      expect(notifications.progressCalls.last.$3, isNull);
    });

    test('overlapping shares get distinct ids and settle FIFO', () {
      final notifications = _RecordingNotifications();
      final feedback = NotificationShareFeedback(notifications: notifications);

      feedback.showProgress('SENDING a', null);
      feedback.showProgress('SENDING b', null);
      feedback.complete('SENT a');
      feedback.complete('SENT b');

      final firstId = notifications.progressCalls.first.$1;
      final secondId = notifications.progressCalls.last.$1;
      expect(firstId, isNot(secondId), reason: 'concurrent shares must not collide');
      expect(notifications.completions.first.$1, firstId);
      expect(notifications.completions.last.$1, secondId);
    });
  });
}
