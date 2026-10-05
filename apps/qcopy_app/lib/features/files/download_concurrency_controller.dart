// T-24 (AC-T24-6 / UI §7.6.5): Download concurrency controller.
//
// Enforces two invariants for the file list download lifecycle:
//   1. Same storage_key never downloads concurrently (serial per key).
//   2. At most [maxConcurrent] downloads run in parallel; the rest are queued
//      and dispatched FIFO when a slot frees.
//
// This class is pure Dart (zero Flutter dependency) and injectable with a
// [DownloadFn] for deterministic testing.
library;

import 'dart:async';

/// Function signature for a single-file download.
///
/// The implementation calls [onProgress] with values in 0.0–1.0 as chunks
/// arrive. Throwing signals failure; returning normally signals success.
typedef DownloadFn = Future<void> Function(
  String storageKey,
  void Function(double progress) onProgress,
);

/// Callback for download failure notification.
typedef DownloadErrorCallback = void Function(
  String storageKey,
  Object error,
);

/// Internal tracker for a single download request.
class _DownloadTask {
  _DownloadTask({
    required this.storageKey,
    required this.onProgress,
  });

  final String storageKey;
  final void Function(double) onProgress;
  bool cancelled = false;
}

/// Controls download parallelism for the file list (AC-T24-6).
///
/// Enforces max-N concurrency and same-key serial dispatch. The controller
/// is NOT a Riverpod notifier — it is a plain class consumed by the notifier,
/// keeping the concurrency logic independently testable.
class DownloadConcurrencyController {
  /// Creates a controller with [maxConcurrent] parallel slots.
  DownloadConcurrencyController({
    required int maxConcurrent,
    required DownloadFn downloadFn,
    DownloadErrorCallback? onError,
  })  : _maxConcurrent = maxConcurrent,
        _downloadFn = downloadFn,
        _onError = onError;

  final int _maxConcurrent;
  final DownloadFn _downloadFn;
  final DownloadErrorCallback? _onError;

  /// Keys currently being downloaded.
  final Set<String> _active = {};

  /// FIFO queue of pending tasks.
  final List<_DownloadTask> _queue = [];

  /// All known keys (active + queued) to enforce same-key serial.
  final Set<String> _known = {};

  bool _disposed = false;

  /// Number of downloads currently in progress.
  int get activeCount => _active.length;

  /// Number of downloads waiting in the queue.
  int get queuedCount => _queue.length;

  /// Whether [storageKey] is actively downloading.
  bool isDownloading(String storageKey) => _active.contains(storageKey);

  /// Whether [storageKey] is waiting in the queue.
  bool isQueued(String storageKey) =>
      _queue.any((t) => t.storageKey == storageKey);

  /// Enqueues a download for [storageKey].
  ///
  /// If the key is already active or queued, this is a no-op (same-key serial,
  /// AC-T24-6). Otherwise the download starts immediately if a slot is free,
  /// or is appended to the queue.
  void enqueue(
    String storageKey, {
    void Function(double progress)? onProgress,
  }) {
    if (_disposed) return;
    if (_known.contains(storageKey)) return;

    final task = _DownloadTask(
      storageKey: storageKey,
      onProgress: onProgress ?? (_) {},
    );
    _known.add(storageKey);
    _queue.add(task);
    _pump();
  }

  /// Cancels a queued download, or returns false if the key is unknown or
  /// already active (active downloads cannot be cancelled via this method —
  /// see the FileDownloader transport-level cancel).
  bool cancel(String storageKey) {
    final task = _queue.firstWhere(
      (t) => t.storageKey == storageKey,
      orElse: () => _sentinel,
    );
    if (task == _sentinel) return false;
    task.cancelled = true;
    _queue.remove(task);
    _known.remove(storageKey);
    return true;
  }

  /// Releases all resources and cancels pending tasks.
  void dispose() {
    _disposed = true;
    for (final task in _queue) {
      task.cancelled = true;
    }
    _queue.clear();
    _active.clear();
    _known.clear();
  }

  // -- Internal dispatch ---------------------------------------------------

  void _pump() {
    while (_active.length < _maxConcurrent && _queue.isNotEmpty) {
      final task = _queue.removeAt(0);
      if (task.cancelled) {
        _known.remove(task.storageKey);
        continue;
      }
      _start(task);
    }
  }

  Future<void> _start(_DownloadTask task) async {
    _active.add(task.storageKey);
    try {
      await _downloadFn(task.storageKey, task.onProgress);
    } catch (e) {
      _onError?.call(task.storageKey, e);
    } finally {
      _active.remove(task.storageKey);
      _known.remove(task.storageKey);
      if (!_disposed) {
        _pump();
      }
    }
  }

  // Sentinel for queue lookup (avoids null checks with firstWhere orElse).
  static final _sentinel = _DownloadTask(
    storageKey: '',
    onProgress: (_) {},
  );
}
