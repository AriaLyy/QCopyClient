/// Share progress-feedback seam (tech design §3, PM decision ①).
///
/// One contract, two presentations: while the app is foregrounded the share
/// flow surfaces progress in a SnackBar; a share that cold-started the app
/// surfaces it as a system notification (progress → completed / failed with a
/// retry action). Which presentation applies is an implementation decision —
/// callers just drive the contract, so the entry orchestration stays
/// presentation-free (DIP).
///
/// All user-visible strings arrive pre-localized via [ShareFeedbackLabels]
/// (constructor-injected by the caller, which owns l10n) — this seam is pure
/// Dart with zero Flutter dependency.
library;

/// Localized label set driving every [ShareProgressFeedback] call.
///
/// Kept as an immutable value class (not a BuildContext lookup) so pure-Dart
/// send orchestration can produce localized feedback without a widget tree.
/// The DI layer builds instances from the generated AppLocalizations.
class ShareFeedbackLabels {
  /// Creates the label set.
  const ShareFeedbackLabels({
    required this.sending,
    required this.sent,
    required this.duplicate,
    required this.queued,
    required this.deduped,
    required this.failed,
    required this.syncedItems,
    required this.retryLabel,
  });

  /// Progress title while a share is being hashed / uploaded / pushed.
  final String sending;

  /// Completion summary for an accepted send.
  final String sent;

  /// Completion summary for a benign hub duplicate (DUP_PUSH).
  final String duplicate;

  /// Completion summary for content parked in the offline queue.
  final String queued;

  /// Completion summary for locally deduped (unchanged) content.
  final String deduped;

  /// Failure summary prefix (the raw error code may be appended).
  final String failed;

  /// Completion summary for a multi-item batch ([count] items handled).
  final String Function(int count) syncedItems;

  /// Label of the retry action on the failure surface (SnackBar action /
  /// notification action button).
  final String retryLabel;
}

/// Progress/result surface for the share flow (PM decision ①).
abstract class ShareProgressFeedback {
  /// Shows (or updates) the progress surface for the active share.
  ///
  /// [fraction] is 0.0–1.0 when the stage knows its completion, else null
  /// (indeterminate).
  void showProgress(String title, double? fraction);

  /// Replaces the progress surface with a completion notice.
  void complete(String summary);

  /// Replaces the progress surface with a failure notice.
  ///
  /// [onRetry] re-triggers the failed send; implementations surface it as a
  /// retry action (SnackBar action / notification action button).
  void fail(String reason, {required void Function() onRetry});
}
