/// Foreground share feedback — SnackBar presentation (T-29, PM decision ①).
///
/// Implements the [ShareProgressFeedback] contract for shares arriving while
/// the app is foregrounded:
///   * [showProgress] surfaces an indeterminate progress SnackBar that stays
///     open until a terminal state replaces it;
///   * [complete] / [fail] swap that SnackBar for the outcome, the failure one
///     carrying a retry action (AC-T29-4).
///
/// DIP: this is pure presentation — orchestration lives in ShareEntryService;
/// only pre-localized strings arrive here. The [GlobalKey] indirection lets
/// the DI graph build the feedback without a BuildContext (snackbars may fire
/// while no route is being built, e.g. from a share-intent callback).
library;

import 'package:flutter/material.dart';
import 'package:qcopy_mobile/domain/seams/share_progress_feedback.dart';

/// [ShareProgressFeedback] rendering into the nearest ScaffoldMessenger.
class SnackBarShareFeedback implements ShareProgressFeedback {
  /// Creates the foreground feedback bound to [messengerKey].
  ///
  /// [retryLabel] is the visible label of the failure SnackBar's action.
  SnackBarShareFeedback({
    required GlobalKey<ScaffoldMessengerState> messengerKey,
    required String retryLabel,
  })  : _messengerKey = messengerKey,
        _retryLabel = retryLabel;

  /// How long a progress SnackBar lingers when no terminal state follows.
  ///
  /// Long on purpose: the SnackBar must represent the active share until the
  /// outcome replaces it, not expire mid-send.
  static const Duration _progressDuration = Duration(minutes: 4);

  final GlobalKey<ScaffoldMessengerState> _messengerKey;
  final String _retryLabel;

  @override
  void showProgress(String title, double? fraction) {
    final messenger = _messengerKey.currentState;
    if (messenger == null) return;
    // fraction is intentionally unused for now: no send stage reports a
    // determinate value (see ShareEntryService / SendProgress) and a fake
    // determinate bar would mislead. The title carries the state.
    messenger.showSnackBar(
      SnackBar(
        content: Text(title),
        duration: _progressDuration,
      ),
    );
  }

  @override
  void complete(String summary) {
    _showTerminal(SnackBar(content: Text(summary)));
  }

  @override
  void fail(String reason, {required void Function() onRetry}) {
    _showTerminal(
      SnackBar(
        content: Text(reason),
        action: SnackBarAction(
          label: _retryLabel,
          onPressed: onRetry,
        ),
      ),
    );
  }

  /// Replaces the progress SnackBar with a terminal one.
  void _showTerminal(SnackBar bar) {
    final messenger = _messengerKey.currentState;
    if (messenger == null) return;
    // Remove the ongoing progress SnackBar so the outcome is immediate
    // instead of queueing behind it.
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(bar);
  }
}
