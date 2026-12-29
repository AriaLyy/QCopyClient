// T-17 RED: tests for PollingClipboard — the NSPasteboard changeCount adapter.
//
// Seam under test: PollingClipboard, the platform [ClipboardInterface] impl.
// The real NSPasteboard is unavailable in `flutter test`, so we inject a
// [FakePasteboardBackend] double that exposes a controllable changeCount and
// snapshot data. This verifies the polling + stream + read/write LOGIC — the
// MethodChannel bridge to native macOS code is infrastructure verified by
// compilation.
//
// Covers AC-T17-1 from the platform perspective.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/clipboard_poller.dart';
import 'package:qcopy_app/platform/desktop/pasteboard_backend.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('PollingClipboard', () {
    late FakePasteboardBackend backend;

    setUp(() {
      backend = FakePasteboardBackend();
    });

    test('implements ClipboardInterface (AC-T16-1 DI contract)', () {
      final clipboard = PollingClipboard(backend: backend);
      expect(clipboard, isA<ClipboardInterface>());
    });

    // ------------------------------------------------------------------
    // AC-T17-1: changeCount polling emits on pasteboard change
    // ------------------------------------------------------------------

    test(
        'AC-T17-1: changeCount stream emits the new count when the pasteboard '
        'changes between polls',
        () {
      fakeAsync((async) {
        backend.changeCount = 0;
        final clipboard = PollingClipboard(
          backend: backend,
          pollInterval: const Duration(milliseconds: 500),
        );

        final emitted = <int>[];
        clipboard.changeCount.listen(emitted.add);
        clipboard.start();

        // First poll: no change yet (initial count is 0, baseline is 0).
        async.elapse(const Duration(milliseconds: 500));
        expect(emitted, isEmpty);

        // Simulate the user copying something — changeCount bumps to 1.
        backend.changeCount = 1;
        async.elapse(const Duration(milliseconds: 500));
        expect(emitted, [1]);

        // Another copy.
        backend.changeCount = 2;
        async.elapse(const Duration(milliseconds: 500));
        expect(emitted, [1, 2]);

        clipboard.stop();
      });
    });

    test('listening to changeCount alone arms polling (D-F01 regression)', () {
      fakeAsync((async) {
        backend.changeCount = 0;
        final clipboard = PollingClipboard(
          backend: backend,
          pollInterval: const Duration(milliseconds: 500),
        );

        final emitted = <int>[];
        clipboard.changeCount.listen(emitted.add);
        // NOTE: no clipboard.start() — subscribing must arm the timer. The
        // production watcher only ever calls .listen(), so a copy must be
        // detected without anyone calling start().
        async.elapse(const Duration(milliseconds: 500));
        expect(emitted, isEmpty, reason: 'baseline captured at listen');

        backend.changeCount = 5;
        async.elapse(const Duration(milliseconds: 500));
        expect(emitted, [5], reason: 'plain .listen() must detect copies');
        clipboard.stop();
      });
    });

    test('changeCount stream does NOT emit when the count is unchanged', () {
      fakeAsync((async) {
        backend.changeCount = 5;
        final clipboard = PollingClipboard(
          backend: backend,
          pollInterval: const Duration(milliseconds: 200),
        );

        final emitted = <int>[];
        clipboard.changeCount.listen(emitted.add);
        clipboard.start();

        // Baseline established as 5 on start; several polls with no change.
        async.elapse(const Duration(milliseconds: 1000));
        expect(emitted, isEmpty);

        clipboard.stop();
      });
    });

    test('start establishes the initial baseline without emitting it', () {
      fakeAsync((async) {
        backend.changeCount = 42;
        final clipboard = PollingClipboard(
          backend: backend,
          pollInterval: const Duration(milliseconds: 100),
        );

        final emitted = <int>[];
        clipboard.changeCount.listen(emitted.add);
        clipboard.start();

        async.elapse(const Duration(milliseconds: 500));
        // Baseline 42 is captured on start; no change means no emission.
        expect(emitted, isEmpty);

        clipboard.stop();
      });
    });

    // ------------------------------------------------------------------
    // read()
    // ------------------------------------------------------------------

    test('read() returns a text snapshot when the pasteboard holds a string',
        () {
      backend.text = 'clipboard text';
      final clipboard = PollingClipboard(backend: backend);

      final snapshot = clipboard.read();
      expect(snapshot.isText, isTrue);
      expect(snapshot.text, 'clipboard text');
    });

    test('read() returns an image snapshot when the pasteboard holds image '
        'data', () {
      backend.imageBytes = [1, 2, 3, 4];
      final clipboard = PollingClipboard(backend: backend);

      final snapshot = clipboard.read();
      expect(snapshot.isImage, isTrue);
      expect(snapshot.imageBytes, [1, 2, 3, 4]);
    });

    test('read() returns a file snapshot when the pasteboard holds a file URL',
        () {
      backend.filePath = '/Users/test/screenshot.png';
      final clipboard = PollingClipboard(backend: backend);

      final snapshot = clipboard.read();
      expect(snapshot.isFile, isTrue);
      expect(snapshot.filePath, '/Users/test/screenshot.png');
    });

    test('read() prefers text, then image, then file (priority order)', () {
      backend
        ..text = 'hello'
        ..imageBytes = [9, 9]
        ..filePath = '/tmp/x';
      final clipboard = PollingClipboard(backend: backend);

      expect(clipboard.read().isText, isTrue);
    });

    test('read() returns empty snapshot when pasteboard has nothing', () {
      final clipboard = PollingClipboard(backend: backend);
      expect(clipboard.read().isEmpty, isTrue);
    });

    // ------------------------------------------------------------------
    // writeText()
    // ------------------------------------------------------------------

    test('writeText delegates to the backend', () {
      final clipboard = PollingClipboard(backend: backend);
      clipboard.writeText('overwrite me');
      expect(backend.writtenText, 'overwrite me');
    });

    // ------------------------------------------------------------------
    // lifecycle
    // ------------------------------------------------------------------

    test('stop() cancels polling (no further emissions)', () {
      fakeAsync((async) {
        backend.changeCount = 0;
        final clipboard = PollingClipboard(
          backend: backend,
          pollInterval: const Duration(milliseconds: 100),
        );

        final emitted = <int>[];
        clipboard.changeCount.listen(emitted.add);
        clipboard.start();

        backend.changeCount = 1;
        async.elapse(const Duration(milliseconds: 100));
        expect(emitted, [1]);

        clipboard.stop();

        backend.changeCount = 99;
        async.elapse(const Duration(seconds: 5));
        expect(emitted, [1]); // unchanged after stop
      });
    });

    test('isRunning reflects start/stop state', () {
      final clipboard = PollingClipboard(backend: backend);
      expect(clipboard.isRunning, isFalse);

      clipboard.start();
      expect(clipboard.isRunning, isTrue);

      clipboard.stop();
      expect(clipboard.isRunning, isFalse);
    });

    test('start() is idempotent (double-start does not create two timers)', () {
      fakeAsync((async) {
        backend.changeCount = 0;
        final clipboard = PollingClipboard(
          backend: backend,
          pollInterval: const Duration(milliseconds: 100),
        );

        final emitted = <int>[];
        clipboard.changeCount.listen(emitted.add);
        clipboard.start();
        clipboard.start(); // idempotent

        backend.changeCount = 1;
        async.elapse(const Duration(milliseconds: 100));
        expect(emitted, [1]); // only one emission, not two

        clipboard.stop();
      });
    });
  });
}

/// In-memory [PasteboardBackend] double for testing.
///
/// Exposes settable fields that mimic the NSPasteboard state without any
/// platform-channel calls, so PollingClipboard's polling/stream logic is fully
/// testable under FakeAsync.
class FakePasteboardBackend implements PasteboardBackend {
  @override
  int changeCount = 0;

  @override
  String? text;

  @override
  List<int>? imageBytes;

  @override
  String? filePath;

  String? writtenText;

  @override
  void writeText(String value) {
    writtenText = value;
  }

  List<int>? writtenImage;

  @override
  bool writeImage(List<int> png) {
    writtenImage = png;
    return true;
  }
}
