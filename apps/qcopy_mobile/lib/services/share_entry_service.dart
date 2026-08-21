// T-29 / M4 (US-T03): share-entry orchestration (PM decision ①).
//
// Wires the three T-29 seams together:
//   ShareReceiver → ClipSendService → ShareProgressFeedback
//
// * Foreground shares (the receiver's live stream) drive the FOREGROUND
//   feedback surface (SnackBar in production).
// * A share that cold-started the app (consumeColdStart) drives the COLD-START
//   surface (system notification in production).
// * Sends are immediate with no preview step (UI A2, PM decision ①); failures
//   keep a retry action that re-runs the send (AC-T29-4), debounced against
//   double taps while a retry is in flight.
// * Feedback is best-effort: a broken SnackBar/notification surface never
//   aborts the send itself (interruption isolation).
//
// SRP: this class owns entry routing only — hashing, dedup, routing and push
// live in ClipSendService; presentation lives in the feedback implementations.
library;

import 'dart:async';

import 'package:qcopy_mobile/domain/seams/file_picker.dart';
import 'package:qcopy_mobile/domain/seams/share_progress_feedback.dart';
import 'package:qcopy_mobile/domain/seams/share_receiver.dart';
import 'package:qcopy_mobile/domain/usecases/send_clip.dart';

/// Coordinates the share entry points with the send pipeline and feedback.
class ShareEntryService {
  /// Creates the orchestrator.
  ///
  /// [foregroundFeedback] handles live shares, [coldStartFeedback] handles
  /// shares that launched the app. Both are required so tests (and the DI
  /// graph) make the presentation split explicit.
  ShareEntryService({
    required ShareReceiver receiver,
    required ClipSendService sender,
    required ShareFeedbackLabels labels,
    required ShareProgressFeedback foregroundFeedback,
    required ShareProgressFeedback coldStartFeedback,
  })  : _receiver = receiver,
        _sender = sender,
        _labels = labels,
        _foregroundFeedback = foregroundFeedback,
        _coldStartFeedback = coldStartFeedback;

  final ShareReceiver _receiver;
  final ClipSendService _sender;
  final ShareFeedbackLabels _labels;
  final ShareProgressFeedback _foregroundFeedback;
  final ShareProgressFeedback _coldStartFeedback;

  StreamSubscription<SharedContent>? _subscription;

  /// In-flight send counter backing [idle].
  int _inFlight = 0;
  Completer<void>? _drain;

  /// True while a user-triggered retry is executing (debounce guard).
  bool _retryInFlight = false;

  /// Subscribes to foreground shares (idempotent).
  void start() {
    _subscription ??= _receiver.shared.listen(
      (content) => _run(() => handleSharedContent(content, coldStart: false)),
    );
  }

  /// Cancels the foreground subscription. Cold-start handling stays callable.
  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  /// Resolves once every triggered send has settled (test/app sync point).
  Future<void> get idle {
    final drain = _drain;
    if (_inFlight > 0 && drain != null) return drain.future;
    return Future<void>.value();
  }

  /// Drains the cold-start share payload exactly once and sends each item
  /// through the cold-start feedback surface.
  Future<void> handleColdStart() {
    return _run(() async {
      final items = await _receiver.consumeColdStart();
      for (final item in items) {
        await handleSharedContent(item, coldStart: true);
      }
    });
  }

  /// Sends one shared content immediately (no preview, UI A2).
  ///
  /// Blank text shares are dropped silently (empty share intents must not
  /// produce feedback noise). Multi-file batches send sequentially under one
  /// progress surface and complete with a count summary; a failed item fails
  /// the batch with a retry that re-sends the batch — already-delivered items
  /// are no-ops thanks to the pipeline's dedup guard.
  Future<void> handleSharedContent(
    SharedContent content, {
    bool coldStart = false,
  }) {
    return _run(() async {
      final feedback = coldStart ? _coldStartFeedback : _foregroundFeedback;
      switch (content) {
        case SharedText(:final text):
          if (text.trim().isEmpty) return;
          await _sendSingle(feedback, () => _sender.sendText(text));
        case SharedImage(:final uri, :final bytes):
          await _sendSingle(
            feedback,
            () => _sender.sendImageBytes(bytes, filename: _basename(uri)),
          );
        case SharedFiles(:final files):
          if (files.isEmpty) return;
          await _sendBatch(feedback, files);
      }
    });
  }

  // -- Internals -------------------------------------------------------------

  /// Wraps [action] with the in-flight counter so [idle] tracks it.
  Future<void> _run(Future<void> Function() action) {
    _enter();
    return action().whenComplete(_exit);
  }

  void _enter() {
    _drain ??= Completer<void>();
    _inFlight++;
  }

  void _exit() {
    _inFlight--;
    if (_inFlight <= 0) {
      _inFlight = 0;
      final drain = _drain;
      _drain = null;
      if (drain != null && !drain.isCompleted) drain.complete();
    }
  }

  /// One progress→terminal cycle around a single-item send closure.
  Future<void> _sendSingle(
    ShareProgressFeedback feedback,
    Future<SendResult> Function() send,
  ) async {
    _safeShowProgress(feedback);
    SendResult result;
    try {
      result = await send();
    } on Object {
      // Infrastructure failure (unreadable file, codec error, …): terminal
      // failure with a retry that re-runs the same closure.
      _safeFail(feedback, _labels.failed, onRetry: () => _retrySingle(feedback, send));
      return;
    }
    switch (result.status) {
      case SendStatus.sent:
        _safeComplete(feedback, _labels.sent);
      case SendStatus.duplicate:
        _safeComplete(feedback, _labels.duplicate);
      case SendStatus.queuedOffline:
        _safeComplete(feedback, _labels.queued);
      case SendStatus.deduped:
        _safeComplete(feedback, _labels.deduped);
      case SendStatus.failed:
        _safeFail(
          feedback,
          _failureReason(result.code),
          onRetry: () => _retrySingle(feedback, send),
        );
    }
  }

  /// Batch wrapper: initial progress, then the batch's own terminal feedback.
  Future<void> _sendBatch(
    ShareProgressFeedback feedback,
    List<SharedFileRef> files,
  ) async {
    _safeShowProgress(feedback);
    try {
      await _sendFilesOnce(feedback, files);
    } on Object {
      _safeFail(
        feedback,
        _labels.failed,
        onRetry: () => _retryBatch(feedback, files),
      );
    }
  }

  /// Sends every file sequentially; completes with the delivered count, or
  /// fails (with retry) at the first failed item.
  Future<void> _sendFilesOnce(
    ShareProgressFeedback feedback,
    List<SharedFileRef> files,
  ) async {
    var delivered = 0;
    for (final ref in files) {
      final result = await _sender.sendFile(
        PickedFile(path: ref.uri, name: ref.name),
      );
      switch (result.status) {
        case SendStatus.sent:
        case SendStatus.duplicate:
        case SendStatus.deduped:
        case SendStatus.queuedOffline:
          delivered++;
        case SendStatus.failed:
          _safeFail(
            feedback,
            _failureReason(result.code),
            onRetry: () => _retryBatch(feedback, files),
          );
          return;
      }
    }
    _safeComplete(feedback, _labels.syncedItems(delivered));
  }

  String _failureReason(String? code) =>
      '${_labels.failed} (${code ?? 'UNKNOWN'})';

  /// Retry hook (AC-T29-4): re-runs a single-item send, debounced.
  void _retrySingle(
    ShareProgressFeedback feedback,
    Future<SendResult> Function() send,
  ) {
    _retry(() => _sendSingle(feedback, send));
  }

  /// Retry hook (AC-T29-4): re-runs a batch, debounced.
  void _retryBatch(ShareProgressFeedback feedback, List<SharedFileRef> files) {
    _retry(() => _sendBatch(feedback, files));
  }

  void _retry(Future<void> Function() action) {
    if (_retryInFlight) return;
    _retryInFlight = true;
    unawaited(
      _run(() async {
        try {
          await action();
        } finally {
          _retryInFlight = false;
        }
      }),
    );
  }

  // -- Feedback wrappers (interruption isolation) ----------------------------

  void _safeShowProgress(ShareProgressFeedback feedback) {
    try {
      feedback.showProgress(_labels.sending, null);
    } on Object {
      // Feedback is best-effort; the send must survive a broken surface.
    }
  }

  void _safeComplete(ShareProgressFeedback feedback, String summary) {
    try {
      feedback.complete(summary);
    } on Object {
      // Best-effort (see _safeShowProgress).
    }
  }

  void _safeFail(
    ShareProgressFeedback feedback,
    String reason, {
    required void Function() onRetry,
  }) {
    try {
      feedback.fail(reason, onRetry: onRetry);
    } on Object {
      // Best-effort (see _safeShowProgress).
    }
  }

  static String _basename(String path) {
    final slash = path.lastIndexOf('/');
    if (slash < 0) return path;
    return path.substring(slash + 1);
  }
}
