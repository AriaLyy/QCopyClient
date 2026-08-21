/// Cold-start share feedback — system-notification presentation (T-29, PM
/// decision ①).
///
/// Implements the [ShareProgressFeedback] contract for shares that launched
/// the app (no UI is on screen yet), delegating to the T-27 progress surface
/// ([AndroidNotifications.showProgress] / [completeProgress] /
/// [failProgress]) on the `share_progress` channel. The failure notification's
/// retry action button carries [fail]'s [onRetry] — the OS invokes it when the
/// user taps retry (AC-T29-4).
///
/// SRP: this adapter owns id allocation and delegation only; orchestration
/// lives in ShareEntryService; the notification rendering lives in T-27.
library;

import 'package:qcopy_mobile/data/platform/android_notifications.dart';
import 'package:qcopy_mobile/domain/seams/share_progress_feedback.dart';

/// [ShareProgressFeedback] rendering into progress notifications.
class NotificationShareFeedback implements ShareProgressFeedback {
  /// Creates the cold-start feedback over [notifications].
  NotificationShareFeedback({required AndroidNotifications notifications})
      : _notifications = notifications;

  /// First id used for share-progress notifications.
  ///
  /// File receipts count up from 1 inside [AndroidNotifications] on the same
  /// plugin; starting far above that range keeps ids visually distinct when
  /// debugging notification payloads.
  static const int _firstId = 9000;

  final AndroidNotifications _notifications;

  /// Ids of shares started but not yet settled (FIFO: sends settle in order).
  final List<int> _activeIds = [];
  int _nextId = _firstId;

  @override
  void showProgress(String title, double? fraction) {
    final id = _nextId++;
    _activeIds.add(id);
    _notifications.showProgress(id, title, fraction);
  }

  @override
  void complete(String summary) {
    final id = _takeActiveId();
    _notifications.completeProgress(id, summary);
  }

  @override
  void fail(String reason, {required void Function() onRetry}) {
    final id = _takeActiveId();
    _notifications.failProgress(id, reason, retryAction: onRetry);
  }

  /// Pops the oldest unsettled share id (or mints one defensively when a
  /// terminal call arrives without a preceding [showProgress]).
  int _takeActiveId() {
    if (_activeIds.isNotEmpty) return _activeIds.removeAt(0);
    return _nextId++;
  }
}
