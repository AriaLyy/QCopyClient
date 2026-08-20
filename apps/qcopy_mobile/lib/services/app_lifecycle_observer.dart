/// Foreground instant-read lifecycle trigger — T-30 / M4 (US-T04, M-F02).
///
/// A resident [WidgetsBindingObserver] that starts one
/// [ResumeClipReader.readAndPush] attempt every time the app returns to the
/// foreground (`didChangeAppLifecycleState == resumed`) and nothing on any
/// other state — Android forbids background clipboard access and the PRD
/// forbids background reads outright (BR-T04), so `resumed` is the only
/// trigger there will ever be.
///
/// Rapid `paused → resumed` toggling (notification shade pulls, split
/// screen, fingerprint unlocks) is collapsed by an in-flight guard: while
/// one read is running, further `resumed` events are dropped. Reads are
/// idempotent anyway — the use case dedups by content hash — so no queue of
/// pending reads is kept.
///
/// Results are published, never presented: [reads] exposes every outcome
/// and [newItems] the accepted items (the assistant-list staggered-entrance
/// feed). The observer holds no feedback surface — no SnackBar, no Toast,
/// no notification (A10: the list animation is the whole feedback).
///
/// LoD: the only collaborator is the [ResumeClipReader] abstraction.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:qcopy_mobile/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show RecentItem;

/// Observes app-lifecycle transitions and triggers instant reads.
class AppLifecycleObserver extends WidgetsBindingObserver {
  /// Creates and registers the observer with the [WidgetsBinding].
  ///
  /// Call [dispose] when the observer's owner goes away; the observer is
  /// constructed once per app run and kept resident in production.
  AppLifecycleObserver({required ResumeClipReader reader})
      : _reader = reader {
    WidgetsBinding.instance.addObserver(this);
  }

  final ResumeClipReader _reader;

  late final StreamController<ResumeReadResult> _readsController =
      StreamController<ResumeReadResult>.broadcast();

  /// True while a readAndPush attempt is running; further `resumed` events
  /// are dropped (rapid-toggle jitter guard).
  bool _readInFlight = false;

  bool _disposed = false;

  /// Every completed instant-read attempt (all outcomes), for diagnostics
  /// and integration consumers.
  Stream<ResumeReadResult> get reads => _readsController.stream;

  /// Items inserted by accepted instant reads — the feed the assistant list
  /// animates in with a staggered entrance (A10).
  late final Stream<RecentItem> newItems = _readsController.stream
      .where((r) =>
          r.outcome == ResumeReadOutcome.pushed && r.newItem != null)
      .map((r) => r.newItem!);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // BR-T04: foreground only. paused / hidden / inactive / detached are all
    // background or transition states — never read there.
    if (state != AppLifecycleState.resumed) return;
    _startRead();
  }

  /// Runs one read attempt, collapsing overlapping triggers.
  void _startRead() {
    if (_disposed || _readInFlight) return;
    _readInFlight = true;
    unawaited(
      _reader.readAndPush().then(_publish).catchError((Object _) {
        // The reader contract says readAndPush never throws; this is a
        // defensive containment so a broken implementation cannot take the
        // app down. Failures stay silent — the instant read is best-effort.
      }).whenComplete(() => _readInFlight = false),
    );
  }

  void _publish(ResumeReadResult result) {
    if (!_readsController.isClosed) {
      _readsController.add(result);
    }
  }

  /// Unregisters from the [WidgetsBinding] and closes the streams.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_readsController.close());
  }
}
