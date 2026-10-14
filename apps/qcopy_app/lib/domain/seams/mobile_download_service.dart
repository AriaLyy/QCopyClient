/// Mobile download seam — T-31 task contract (US-T05 AC2 / M-F07).
///
/// The assistant page renders download badges and routes download/cancel/
/// retry taps through this abstract service only. T-31 ships the
/// [FakeMobileDownloadService] stand-in; T-35 replaces it with the real
/// kernel-backed implementation (FileDownloader over WS + REST Range) with
/// ZERO page changes — the seam below is the whole contract (DIP/OCP).
///
/// Identity: states are keyed by the [RecentItem.dedupHash] (`key`), the
/// same id the list rows render, so badge state and row state can never
/// disagree.
///
/// This file is pure Dart (zero Flutter dependency).
library;

import 'dart:async';

import 'package:qcopy_sync/qcopy_sync.dart';

/// Lifecycle of one lazy file download (UI design §2.3.2).
enum DownloadStatus {
  /// No download activity — the trailing action shows [download].
  idle,

  /// Accepted, waiting for a transfer slot.
  queued,

  /// Transferring; [DownloadState.fraction] carries progress when known.
  running,

  /// Completed and cached; the badge shows the done variant.
  done,

  /// Terminal failure; the trailing action shows retry.
  failed,
}

/// One download-state snapshot for a single item.
class DownloadState {
  /// Creates a snapshot.
  const DownloadState({
    required this.key,
    required this.status,
    this.fraction,
    this.errorCode,
  });

  /// The item's dedup hash (list-row identity).
  final String key;

  /// Current lifecycle stage.
  final DownloadStatus status;

  /// 0.0–1.0 completion while [DownloadStatus.running], else null
  /// (indeterminate).
  final double? fraction;

  /// Machine-readable failure code while [DownloadStatus.failed]
  /// (T-35 failure 分流, AC-T35-4): `NOT_FOUND`, `QUOTA_EXCEEDED`,
  /// `INTEGRITY_FAIL` or `NETWORK_ERROR`. Null for non-failed states.
  final String? errorCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadState &&
          key == other.key &&
          status == other.status &&
          fraction == other.fraction &&
          errorCode == other.errorCode;

  @override
  int get hashCode => Object.hash(key, status, fraction, errorCode);

  @override
  String toString() => 'DownloadState(key: $key, status: $status, '
      'fraction: $fraction, errorCode: $errorCode)';
}

/// Abstract lazy-download service (task interface, T-31 fake / T-35 real).
abstract class MobileDownloadService {
  /// Starts (or restarts) the lazy download of [item].
  Future<void> download(RecentItem item);

  /// Cancels the in-flight download of [item].
  Future<void> cancel(RecentItem item);

  /// Re-runs a failed download of [item] (task interface, T-35).
  ///
  /// Concrete default: retry IS a restart, so it delegates to [download];
  /// the real implementation inherits the same guard semantics (a cache hit
  /// short-circuits, a non-retryable terminal failure is refused —
  /// AC-T35-4). Kept as a concrete member so existing implementations
  /// (the T-31 fake) stay source-compatible.
  Future<void> retry(RecentItem item) => download(item);

  /// The local cache path of a COMPLETED download, or null when the content
  /// is not on this device yet. The chat's "open with the system" flow needs
  /// it to hand a real file to the OS viewer.
  Future<String?> localPath(RecentItem item);

  /// State snapshots for every touched item, keyed by dedup hash.
  Stream<DownloadState> get states;
}

/// T-31 stand-in implementation (task contract: "本任务 fake 先行").
///
/// Emits a `queued` then an indeterminate `running` tick per [download] so
/// the badge lifecycle renders; tests drive finer progress and the terminal
/// states through the `emit*` helpers. T-35 swaps this for the real
/// implementation without touching the page.
class FakeMobileDownloadService extends MobileDownloadService {
  final StreamController<DownloadState> _states =
      StreamController<DownloadState>.broadcast();

  /// Every hash passed to [download], in call order.
  final List<String> downloadedHashes = [];

  /// Every hash passed to [cancel], in call order.
  final List<String> cancelledHashes = [];

  /// Canned local paths (the fake performs no file IO).
  final Map<String, String> localPaths = {};

  @override
  Future<String?> localPath(RecentItem item) async =>
      localPaths[item.dedupHash];

  @override
  Future<void> download(RecentItem item) async {
    downloadedHashes.add(item.dedupHash);
    _add(DownloadState(key: item.dedupHash, status: DownloadStatus.queued));
    _add(DownloadState(
        key: item.dedupHash, status: DownloadStatus.running));
  }

  @override
  Future<void> cancel(RecentItem item) async {
    cancelledHashes.add(item.dedupHash);
    _add(DownloadState(key: item.dedupHash, status: DownloadStatus.idle));
  }

  @override
  Stream<DownloadState> get states => _states.stream;

  /// Emits a running tick with an explicit completion [fraction].
  void emitProgress(String key, double fraction) {
    _add(DownloadState(
        key: key, status: DownloadStatus.running, fraction: fraction));
  }

  /// Emits the terminal success state for [key].
  void emitDone(String key) {
    _add(DownloadState(key: key, status: DownloadStatus.done));
  }

  /// Emits the terminal failure state for [key].
  void emitFailed(String key) {
    _add(DownloadState(key: key, status: DownloadStatus.failed));
  }

  /// Releases the states stream.
  void dispose() {
    unawaited(_states.close());
  }

  void _add(DownloadState state) {
    if (!_states.isClosed) _states.add(state);
  }
}
