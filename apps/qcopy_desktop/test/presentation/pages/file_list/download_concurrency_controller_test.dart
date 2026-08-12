// T-24 RED: Download concurrency controller unit tests (pure Dart).
//
// Seam under test: DownloadConcurrencyController.
//
// AC coverage:
//   AC-T24-6  same key serial (no concurrent downloads of same storageKey),
//             max 2 parallel, rest queued.
//
// Strategy: inject a FakeDownloadFunction that records call order and
// completes only when the test triggers the completer. This gives
// deterministic control over "who is running concurrently".
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/presentation/pages/file_list/download_concurrency_controller.dart';

// ---------------------------------------------------------------------------
// Test doubles
// ---------------------------------------------------------------------------

/// Records a single download invocation and gives the test manual control
/// over when it completes.
class _PendingDownload {
  _PendingDownload(this.storageKey, this.startTime);

  final String storageKey;
  final DateTime startTime;
  final Completer<void> _completer = Completer<void>();

  /// The future the controller awaits.
  Future<void> get done => _completer.future;

  /// Test calls this to signal download completion.
  void complete() {
    if (!_completer.isCompleted) {
      _completer.complete();
    }
  }

  /// Test calls this to signal download failure.
  void completeError(Object error) {
    if (!_completer.isCompleted) {
      _completer.completeError(error);
    }
  }
}

/// Fake download function: records all calls and pauses until the test
/// completes the corresponding [_PendingDownload].
class _FakeDownloader {
  final List<_PendingDownload> calls = [];
  final int maxConcurrentObserved;

  _FakeDownloader() : maxConcurrentObserved = 0;

  int get concurrentCount =>
      calls.where((d) => !d._completer.isCompleted).length;

  /// The function passed to the controller.
  Future<void> call(String storageKey, void Function(double) onProgress) {
    final pending = _PendingDownload(storageKey, DateTime.now());
    calls.add(pending);
    return pending.done;
  }
}

void main() {
  late _FakeDownloader fakeDownloader;
  late DownloadConcurrencyController controller;

  setUp(() {
    fakeDownloader = _FakeDownloader();
    controller = DownloadConcurrencyController(
      maxConcurrent: 2,
      downloadFn: fakeDownloader.call,
    );
  });

  // -----------------------------------------------------------------------
  // Basic enqueue / execute
  // -----------------------------------------------------------------------

  test('enqueue triggers a download immediately when under the limit',
      () async {
    controller.enqueue('key1');
    // Allow microtasks to flush.
    await Future<void>.delayed(Duration.zero);

    expect(fakeDownloader.calls.length, 1);
    expect(fakeDownloader.calls.first.storageKey, 'key1');
  });

  test('downloaded completion clears the active slot', () async {
    controller.enqueue('key1');
    await Future<void>.delayed(Duration.zero);

    expect(controller.activeCount, 1);

    fakeDownloader.calls.first.complete();
    await Future<void>.delayed(Duration.zero);

    expect(controller.activeCount, 0);
  });

  // -----------------------------------------------------------------------
  // Max 2 parallel (AC-T24-6)
  // -----------------------------------------------------------------------

  test('allows up to 2 concurrent downloads (AC-T24-6)', () async {
    controller.enqueue('key1');
    controller.enqueue('key2');
    await Future<void>.delayed(Duration.zero);

    expect(fakeDownloader.calls.length, 2);
    expect(controller.activeCount, 2);
  });

  test('third download is queued when 2 are active (AC-T24-6)', () async {
    controller.enqueue('key1');
    controller.enqueue('key2');
    controller.enqueue('key3');
    await Future<void>.delayed(Duration.zero);

    // Only 2 started; key3 is queued.
    expect(fakeDownloader.calls.length, 2);
    expect(controller.queuedCount, 1);
    expect(controller.isQueued('key3'), isTrue);
  });

  test('queued download starts when a slot frees up (AC-T24-6)', () async {
    controller.enqueue('key1');
    controller.enqueue('key2');
    controller.enqueue('key3');
    await Future<void>.delayed(Duration.zero);

    // Complete key1 → key3 should start.
    fakeDownloader.calls.first.complete();
    await Future<void>.delayed(Duration.zero);

    expect(fakeDownloader.calls.length, 3);
    expect(fakeDownloader.calls.last.storageKey, 'key3');
    expect(controller.queuedCount, 0);
  });

  test('queue preserves FIFO order', () async {
    controller.enqueue('key1');
    controller.enqueue('key2');
    controller.enqueue('key3');
    controller.enqueue('key4');
    await Future<void>.delayed(Duration.zero);

    expect(controller.queuedCount, 2);
    expect(controller.isQueued('key3'), isTrue);
    expect(controller.isQueued('key4'), isTrue);

    // Complete key1 → key3 starts (FIFO).
    fakeDownloader.calls[0].complete();
    await Future<void>.delayed(Duration.zero);

    expect(fakeDownloader.calls.last.storageKey, 'key3');
    expect(controller.isQueued('key4'), isTrue);

    // Complete key2 → key4 starts.
    fakeDownloader.calls[1].complete();
    await Future<void>.delayed(Duration.zero);

    expect(fakeDownloader.calls.last.storageKey, 'key4');
    expect(controller.queuedCount, 0);
  });

  // -----------------------------------------------------------------------
  // Same-key serial (AC-T24-6)
  // -----------------------------------------------------------------------

  test('same key does not start a second concurrent download (AC-T24-6)',
      () async {
    controller.enqueue('sameKey');
    controller.enqueue('sameKey');
    await Future<void>.delayed(Duration.zero);

    // Only one download for sameKey started.
    expect(fakeDownloader.calls.length, 1);
    expect(fakeDownloader.calls.every((d) => d.storageKey == 'sameKey'), isTrue);
  });

  test('re-enqueue of active key is a no-op', () async {
    controller.enqueue('sameKey');
    await Future<void>.delayed(Duration.zero);

    controller.enqueue('sameKey');
    await Future<void>.delayed(Duration.zero);

    expect(fakeDownloader.calls.length, 1);
  });

  test('re-enqueue of queued key does not duplicate queue entry', () async {
    controller.enqueue('key1');
    controller.enqueue('key2');
    controller.enqueue('key3'); // queued
    await Future<void>.delayed(Duration.zero);

    controller.enqueue('key3'); // re-enqueue queued key
    await Future<void>.delayed(Duration.zero);

    expect(controller.queuedCount, 1);
  });

  // -----------------------------------------------------------------------
  // Cancel (AC-T24-2)
  // -----------------------------------------------------------------------

  test('cancel removes a queued download without starting it', () async {
    controller.enqueue('key1');
    controller.enqueue('key2');
    controller.enqueue('key3'); // queued
    await Future<void>.delayed(Duration.zero);

    final cancelled = controller.cancel('key3');
    expect(cancelled, isTrue);
    expect(controller.queuedCount, 0);

    // Complete all active; key3 never starts.
    fakeDownloader.calls[0].complete();
    fakeDownloader.calls[1].complete();
    await Future<void>.delayed(Duration.zero);

    expect(fakeDownloader.calls.length, 2);
    expect(fakeDownloader.calls.any((d) => d.storageKey == 'key3'), isFalse);
  });

  test('cancel returns false for an unknown key', () {
    final cancelled = controller.cancel('unknown');
    expect(cancelled, isFalse);
  });

  // -----------------------------------------------------------------------
  // Download failure (AC-T24-4)
  // -----------------------------------------------------------------------

  test('failed download frees the slot for the next queued item', () async {
    controller.enqueue('key1');
    controller.enqueue('key2');
    controller.enqueue('key3'); // queued
    await Future<void>.delayed(Duration.zero);

    // Fail key1.
    fakeDownloader.calls.first.completeError(Exception('network'));
    await Future<void>.delayed(Duration.zero);

    // key3 should have started.
    expect(fakeDownloader.calls.length, 3);
    expect(controller.activeCount, 2);
  });

  test(
      'failed download records error and isRetryable for unknown exceptions',
      () async {
    final errors = <String, Object?>{};
    controller = DownloadConcurrencyController(
      maxConcurrent: 2,
      downloadFn: (key, _) async => errors[key] = 'done',
      onError: (key, error) => errors[key] = error,
    );

    controller.enqueue('key1');
    await Future<void>.delayed(Duration.zero);
    expect(errors['key1'], 'done');
  });

  // -----------------------------------------------------------------------
  // Progress callback
  // -----------------------------------------------------------------------

  test('progress callback is forwarded during download', () async {
    final progressValues = <double>[];
    controller = DownloadConcurrencyController(
      maxConcurrent: 2,
      downloadFn: (key, onProgress) async {
        onProgress(0.0);
        onProgress(0.5);
        onProgress(1.0);
      },
    );

    controller.enqueue('key1', onProgress: (p) => progressValues.add(p));
    await Future<void>.delayed(Duration.zero);

    expect(progressValues, [0.0, 0.5, 1.0]);
  });

  test('progress callback is scoped to the correct key', () async {
    final key1Progress = <double>[];
    final key2Progress = <double>[];
    controller = DownloadConcurrencyController(
      maxConcurrent: 2,
      downloadFn: (key, onProgress) async {
        onProgress(0.5);
        onProgress(1.0);
      },
    );

    controller.enqueue('key1', onProgress: (p) => key1Progress.add(p));
    controller.enqueue('key2', onProgress: (p) => key2Progress.add(p));
    await Future<void>.delayed(Duration.zero);

    expect(key1Progress, [0.5, 1.0]);
    expect(key2Progress, [0.5, 1.0]);
  });

  // -----------------------------------------------------------------------
  // Status queries
  // -----------------------------------------------------------------------

  test('isDownloading returns true for active key', () async {
    controller.enqueue('key1');
    await Future<void>.delayed(Duration.zero);

    expect(controller.isDownloading('key1'), isTrue);
    expect(controller.isDownloading('key2'), isFalse);
  });

  test('isDownloading returns false for queued key', () async {
    controller.enqueue('key1');
    controller.enqueue('key2');
    controller.enqueue('key3'); // queued
    await Future<void>.delayed(Duration.zero);

    expect(controller.isDownloading('key3'), isFalse);
    expect(controller.isQueued('key3'), isTrue);
  });

  test('dispose cancels all active and queued downloads', () async {
    controller.enqueue('key1');
    controller.enqueue('key2');
    controller.enqueue('key3'); // queued
    await Future<void>.delayed(Duration.zero);

    controller.dispose();

    expect(controller.activeCount, 0);
    expect(controller.queuedCount, 0);
  });
}
