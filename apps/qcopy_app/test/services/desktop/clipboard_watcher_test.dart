// T-17 RED: tests for ClipboardWatcher — the D-F01 / US-T01 orchestration.
//
// Seam under test: ClipboardWatcher. It subscribes to
// [ClipboardInterface.changeCount], reads the snapshot, computes a sha256
// dedup hash, routes content through [FileRouter], pushes via the injected
// [PushFn], and enqueues failures in [OfflineQueue]. Content above the 50 MB
// cap is rejected with an [onOversized] callback.
//
// All collaborators are real (Sha256Hasher, DedupGuard, FileRouter with a
// fake uploader) or simple fakes (FakeClipboard, RecordingPushFn) so the
// tests exercise the watcher's *logic*, not the platform layer.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/clipboard_watcher.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('ClipboardWatcher', () {
    late FakeClipboard clipboard;
    late Sha256Hasher hasher;
    late DedupGuard dedupGuard;
    late FakeFileUploader uploader;
    late FileRouter fileRouter;
    late RecordingPushFn pushFn;
    late OfflineQueue offlineQueue;

    setUp(() {
      clipboard = FakeClipboard();
      hasher = const Sha256Hasher();
      dedupGuard = DedupGuard();
      uploader = FakeFileUploader();
      fileRouter = FileRouter(uploader: uploader);
      pushFn = RecordingPushFn();
      offlineQueue = OfflineQueue();
    });

    /// Builds a watcher wired with the standard test dependencies.
    ClipboardWatcher buildWatcher({
      int maxBytes = 50 * 1024 * 1024,
      String sourceDevice = 'test-device',
      FileSizeProvider? fileSizeOf,
      FileHasher? hashFile,
      FileBytesReader? readFileBytes,
      void Function(ClipboardSnapshot snapshot, int sizeBytes)? onOversized,
      int Function()? softLimitBytesOf,
      void Function(QueuedTransfer transfer)? onNeedsConfirmation,
      ClipLedger? ledger,
    }) {
      return ClipboardWatcher(
        clipboard: clipboard,
        hasher: hasher,
        dedupGuard: dedupGuard,
        fileRouter: fileRouter,
        push: pushFn.call,
        offlineQueue: offlineQueue,
        sourceDevice: sourceDevice,
        maxBytes: maxBytes,
        fileSizeOf: fileSizeOf ?? ((_) async => 0),
        hashFile: hashFile ?? ((_) async => 'fake-file-hash'),
        readFileBytes: readFileBytes ?? ((_) async => []),
        onOversized: onOversized,
        softLimitBytesOf: softLimitBytesOf,
        onNeedsConfirmation: onNeedsConfirmation,
        ledger: ledger,
      );
    }

    // ------------------------------------------------------------------
    // AC-T17-1: changeCount monitoring triggers read + push
    // ------------------------------------------------------------------

    test(
        'AC-T17-1: a changeCount event reads the clipboard and pushes the '
        'content',
        () async {
      final watcher = buildWatcher();
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'hello world'));

      await watcherIdle();

      expect(pushFn.calls, hasLength(1));
      final payload = pushFn.calls.single;
      expect(payload.type, ClipType.text);
      expect(payload.body.text, 'hello world');
      expect(payload.sourceDevice, 'test-device');
      expect(payload.dedupHash, isNotNull);

      watcher.stop();
    });

    test('AC-T17-1: no changeCount event means no push', () async {
      final watcher = buildWatcher();
      watcher.start();
      await watcherIdle();
      expect(pushFn.calls, isEmpty);
      watcher.stop();
    });

    // ------------------------------------------------------------------
    // AC-T17-2: sha256 dedup
    // ------------------------------------------------------------------

    test(
        'AC-T17-2: identical content within the dedup window is not pushed '
        'twice',
        () async {
      final watcher = buildWatcher();
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'duplicate me'));
      await watcherIdle();
      expect(pushFn.calls, hasLength(1));

      // Same content again — should be suppressed by DedupGuard.
      clipboard.emitChange(ClipboardSnapshot(text: 'duplicate me'));
      await watcherIdle();
      expect(pushFn.calls, hasLength(1));

      watcher.stop();
    });

    test('AC-T17-2: different content is pushed (dedup is sha256-scoped)',
        () async {
      final watcher = buildWatcher();
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'first'));
      await watcherIdle();

      clipboard.emitChange(ClipboardSnapshot(text: 'second'));
      await watcherIdle();

      expect(pushFn.calls, hasLength(2));
      watcher.stop();
    });

    test(
        'AC-T17-2: the pushed payload carries a sha256 dedup_hash matching '
        'the content',
        () async {
      final watcher = buildWatcher();
      watcher.start();

      const content = 'hash-check';
      clipboard.emitChange(ClipboardSnapshot(text: content));
      await watcherIdle();

      final expectedHash = await hasher.hashBytes(utf8.encode(content));
      expect(pushFn.calls.single.dedupHash, expectedHash);

      watcher.stop();
    });

    // ------------------------------------------------------------------
    // AC-T17-3: <=512KB inline / >512KB upload (contract threshold)
    // ------------------------------------------------------------------

    test(
        'AC-T17-3: text is always pushed as inline text payload (no upload)',
        () async {
      final watcher = buildWatcher();
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'plain text'));
      await watcherIdle();

      expect(pushFn.calls.single.type, ClipType.text);
      expect(uploader.uploadCalls, isEmpty);
      watcher.stop();
    });

    test(
        'AC-T17-3: image <=512KB is inlined as file_small (no upload)',
        () async {
      final watcher = buildWatcher();
      watcher.start();

      final smallImage = Uint8List(512 * 1024); // exactly 512KB
      clipboard.emitChange(ClipboardSnapshot(imageBytes: smallImage));
      await watcherIdle();

      expect(pushFn.calls.single.type, ClipType.fileSmall);
      expect(pushFn.calls.single.body.dataB64, isNotNull);
      expect(uploader.uploadCalls, isEmpty);
      watcher.stop();
    });

    test(
        'AC-T17-3: image >512KB is uploaded as file_large (metadata only)',
        () async {
      final watcher = buildWatcher();
      watcher.start();

      final largeImage = Uint8List(512 * 1024 + 1); // 512KB + 1 byte
      clipboard.emitChange(ClipboardSnapshot(imageBytes: largeImage));
      await watcherIdle();

      expect(pushFn.calls.single.type, ClipType.fileLarge);
      expect(pushFn.calls.single.body.storageKey, isNotNull);
      expect(uploader.uploadCalls, hasLength(1));
      watcher.stop();
    });

    test(
        'AC-T17-3: file <=512KB is inlined as file_small',
        () async {
      final fileBytes = Uint8List(100);
      final watcher = buildWatcher(
        fileSizeOf: (_) async => fileBytes.length,
        readFileBytes: (_) async => fileBytes,
      );
      watcher.start();

      clipboard.emitChange(const ClipboardSnapshot(filePath: '/tmp/small.bin'));
      await watcherIdle();

      expect(pushFn.calls.single.type, ClipType.fileSmall);
      expect(pushFn.calls.single.body.dataB64, isNotNull);
      expect(uploader.uploadCalls, isEmpty);
      watcher.stop();
    });

    test(
        'AC-T17-3: file >512KB is uploaded as file_large',
        () async {
      final fileBytes = Uint8List(512 * 1024 + 1);
      final watcher = buildWatcher(
        fileSizeOf: (_) async => fileBytes.length,
        readFileBytes: (_) async => fileBytes,
      );
      watcher.start();

      clipboard.emitChange(const ClipboardSnapshot(filePath: '/tmp/large.bin'));
      await watcherIdle();

      expect(pushFn.calls.single.type, ClipType.fileLarge);
      expect(uploader.uploadCalls, hasLength(1));
      watcher.stop();
    });

    // ------------------------------------------------------------------
    // AC-T17-4: push failure enqueues to OfflineQueue
    // ------------------------------------------------------------------

    test(
        'AC-T17-4: when push throws the payload is enqueued in OfflineQueue',
        () async {
      pushFn.throwOnNext = PushClipException(code: 'STREAM_CLOSED');
      final watcher = buildWatcher();
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'will fail'));
      await watcherIdle();

      expect(pushFn.calls, hasLength(1));
      expect(offlineQueue.length, 1);
      expect(offlineQueue.pending.first.body.text, 'will fail');
      watcher.stop();
    });

    test(
        'AC-T17-4: successful push does not enqueue anything',
        () async {
      final watcher = buildWatcher();
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'will succeed'));
      await watcherIdle();

      expect(offlineQueue.isEmpty, isTrue);
      watcher.stop();
    });

    test(
        'AC-T17-4: multiple consecutive failures each enqueue separately',
        () async {
      pushFn.alwaysThrow = const PushClipException(code: 'STREAM_CLOSED');
      final watcher = buildWatcher();
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'fail-1'));
      await watcherIdle();
      clipboard.emitChange(ClipboardSnapshot(text: 'fail-2'));
      await watcherIdle();

      expect(offlineQueue.length, 2);
      watcher.stop();
    });

    // ------------------------------------------------------------------
    // Offline mode: a parked copy is ledger-recorded immediately
    // ------------------------------------------------------------------

    test(
        'offline mode: an OFFLINE-parked copy lands in the local ledger '
        'right away (serverTs falls back to clientTs)',
        () async {
      pushFn.alwaysThrow = const PushClipException(code: 'OFFLINE');
      final ledger = ClipLedger();
      final landed = <ClipLanded>[];
      final sub = ledger.stream.listen(landed.add);
      final watcher = buildWatcher(ledger: ledger);
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'offline copy'));
      await watcherIdle();

      // Parked exactly once (enqueue is identity-idempotent) and visible
      // locally the moment the copy happened — hub or no hub.
      expect(offlineQueue.length, 1);
      expect(landed, hasLength(1));
      final item = landed.single.item;
      expect(item.dedupHash, pushFn.calls.single.dedupHash);
      expect(item.serverTs, item.clientTs);
      expect(item.payload, contains('offline copy'));
      expect(item.sourceDevice, 'test-device');

      await sub.cancel();
      await ledger.dispose();
      watcher.stop();
    });

    test(
        'offline mode: a STREAM_CLOSED copy (parked by the session) is also '
        'ledger-recorded with the clientTs fallback',
        () async {
      pushFn.alwaysThrow = const PushClipException(code: 'STREAM_CLOSED');
      final ledger = ClipLedger();
      final landed = <ClipLanded>[];
      final sub = ledger.stream.listen(landed.add);
      final watcher = buildWatcher(ledger: ledger);
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'mid-send death'));
      await watcherIdle();

      expect(offlineQueue.length, 1);
      expect(landed, hasLength(1));
      expect(landed.single.item.serverTs, landed.single.item.clientTs);

      await sub.cancel();
      await ledger.dispose();
      watcher.stop();
    });

    test(
        'offline mode: a business rejection (QUOTA_EXCEEDED) is queued but '
        'NOT recorded — the content never landed anywhere',
        () async {
      pushFn.alwaysThrow = const PushClipException(code: 'QUOTA_EXCEEDED');
      final ledger = ClipLedger();
      final landed = <ClipLanded>[];
      final sub = ledger.stream.listen(landed.add);
      final watcher = buildWatcher(ledger: ledger);
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'quota me'));
      await watcherIdle();

      expect(offlineQueue.length, 1);
      expect(landed, isEmpty);

      await sub.cancel();
      await ledger.dispose();
      watcher.stop();
    });

    test(
        'BR-M04: an accepted push records to the ledger with the hub '
        'serverTs (not the clientTs fallback)',
        () async {
      final ledger = ClipLedger();
      final landed = <ClipLanded>[];
      final sub = ledger.stream.listen(landed.add);
      final watcher = buildWatcher(ledger: ledger);
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'online copy'));
      await watcherIdle();

      expect(pushFn.calls, hasLength(1));
      expect(landed, hasLength(1));
      expect(landed.single.item.serverTs, pushFn.results.single.serverTs);
      expect(
          landed.single.item.serverTs, isNot(landed.single.item.clientTs));

      await sub.cancel();
      await ledger.dispose();
      watcher.stop();
    });

    // ------------------------------------------------------------------
    // AC-T17-5: change → PUSH trigger <200ms
    // ------------------------------------------------------------------

    test(
        'AC-T17-5: processing a text change completes within 200ms '
        '(latency budget)',
        () async {
      final watcher = buildWatcher();
      watcher.start();

      final sw = Stopwatch()..start();
      clipboard.emitChange(ClipboardSnapshot(
          text: 'performance test ${List.filled(1000, 'x').join()}'));
      await watcherIdle();
      sw.stop();

      // The watcher pipeline (read → sha256 → dedup → build → push-record)
      // must stay well under the 200ms NFR for typical text content.
      expect(sw.elapsedMilliseconds, lessThan(200));
      expect(pushFn.calls, hasLength(1));
      watcher.stop();
    });

    // ------------------------------------------------------------------
    // AC-T17-6: 50MB cap (oversized content is not pushed)
    // ------------------------------------------------------------------

    test(
        'AC-T17-6: image content above 50MB is not pushed and fires '
        'onOversized',
        () async {
      var oversizedFired = false;
      final watcher = buildWatcher(
        maxBytes: 50 * 1024 * 1024,
        onOversized: (_, __) => oversizedFired = true,
      );
      watcher.start();

      // 50MB + 1 byte — just over the cap.
      final huge =
          Uint8List(50 * 1024 * 1024 + 1);
      clipboard.emitChange(ClipboardSnapshot(imageBytes: huge));
      await watcherIdle();

      expect(pushFn.calls, isEmpty);
      expect(offlineQueue.isEmpty, isTrue);
      expect(oversizedFired, isTrue);
      watcher.stop();
    });

    test(
        'AC-T17-6: image content at exactly 50MB is still pushed (boundary)',
        () async {
      final watcher = buildWatcher(maxBytes: 50 * 1024 * 1024);
      watcher.start();

      final exact = Uint8List(50 * 1024 * 1024);
      clipboard.emitChange(ClipboardSnapshot(imageBytes: exact));
      await watcherIdle();

      expect(pushFn.calls, hasLength(1));
      watcher.stop();
    });

    test(
        'AC-T17-6: file content above 50MB is rejected via fileSizeOf '
        '(no bytes read)',
        () async {
      var oversizedFired = false;
      var bytesWereRead = false;
      final watcher = buildWatcher(
        maxBytes: 50 * 1024 * 1024,
        fileSizeOf: (_) async => 60 * 1024 * 1024,
        readFileBytes: (_) async {
          bytesWereRead = true;
          return Uint8List(0);
        },
        onOversized: (_, __) => oversizedFired = true,
      );
      watcher.start();

      clipboard.emitChange(const ClipboardSnapshot(filePath: '/tmp/huge.bin'));
      await watcherIdle();

      expect(pushFn.calls, isEmpty);
      expect(oversizedFired, isTrue);
      // The size check happens before bytes are read, so the file body is
      // never loaded for oversized files.
      expect(bytesWereRead, isFalse);
      watcher.stop();
    });

    // ------------------------------------------------------------------
    // Edge cases
    // ------------------------------------------------------------------

    test('empty clipboard snapshot does not trigger a push', () async {
      final watcher = buildWatcher();
      watcher.start();

      clipboard.emitChange(const ClipboardSnapshot());
      await watcherIdle();

      expect(pushFn.calls, isEmpty);
      expect(offlineQueue.isEmpty, isTrue);
      watcher.stop();
    });

    test('stop() cancels the changeCount subscription', () async {
      final watcher = buildWatcher();
      watcher.start();
      expect(watcher.isRunning, isTrue);

      watcher.stop();
      expect(watcher.isRunning, isFalse);

      // Changes after stop() are ignored.
      clipboard.emitChange(ClipboardSnapshot(text: 'after stop'));
      await watcherIdle();
      expect(pushFn.calls, isEmpty);
    });

    test('start() is idempotent (calling twice does not double-subscribe)',
        () async {
      final watcher = buildWatcher();
      watcher.start();
      watcher.start();

      clipboard.emitChange(ClipboardSnapshot(text: 'once'));
      await watcherIdle();

      expect(pushFn.calls, hasLength(1));
      watcher.stop();
    });

    // ------------------------------------------------------------------
    // 2026-12 size-limit iteration (AC-1/AC-2/AC-11/AC-20): the file soft
    // limit intercepts OVER-limit (but under-cap) file copies between the
    // size probe and the hash — zero content reads, zero hash, zero push.
    // ------------------------------------------------------------------

    test(
        'AC-T2-1 / AC-2: an 18.4MB file with a 5MB soft limit is queued for '
        'confirmation exactly once — hash and push are never touched',
        () async {
      var hashCalls = 0;
      var bytesWereRead = false;
      final captured = <QueuedTransfer>[];
      final watcher = buildWatcher(
        fileSizeOf: (_) async => 18400 * 1024, // ~18.4MB, under the 50MB cap
        hashFile: (_) async {
          hashCalls++;
          return 'should-not-hash';
        },
        readFileBytes: (_) async {
          bytesWereRead = true;
          return Uint8List(0);
        },
        softLimitBytesOf: () => 5 * 1024 * 1024,
        onNeedsConfirmation: captured.add,
      );
      watcher.start();

      clipboard
          .emitChange(const ClipboardSnapshot(filePath: 'D:/tmp/big.zip'));
      await watcherIdle();

      expect(captured, hasLength(1));
      final transfer = captured.single;
      expect(transfer.path, 'D:/tmp/big.zip');
      expect(transfer.name, 'big.zip');
      expect(transfer.sizeBytes, 18400 * 1024);
      expect(transfer.status, QueuedTransferStatus.pending);
      expect(transfer.capturedAtMs, greaterThan(0));
      // Intercept sits BEFORE the hash: zero content reads, zero hash, zero
      // push, zero offline enqueues.
      expect(hashCalls, 0);
      expect(bytesWereRead, isFalse);
      expect(pushFn.calls, isEmpty);
      expect(offlineQueue.isEmpty, isTrue);
      watcher.stop();
    });

    test(
        'AC-T2-2 / AC-11: a 60MB file stays on the existing hard-cap path — '
        'onOversized fires, the confirmation callback does not',
        () async {
      var oversizedFired = false;
      final captured = <QueuedTransfer>[];
      final watcher = buildWatcher(
        fileSizeOf: (_) async => 60 * 1024 * 1024,
        onOversized: (_, __) => oversizedFired = true,
        softLimitBytesOf: () => 5 * 1024 * 1024,
        onNeedsConfirmation: captured.add,
      );
      watcher.start();

      clipboard.emitChange(const ClipboardSnapshot(filePath: '/tmp/huge.bin'));
      await watcherIdle();

      expect(oversizedFired, isTrue);
      expect(captured, isEmpty);
      expect(pushFn.calls, isEmpty);
      watcher.stop();
    });

    test(
        'AC-T2-3 / AC-20: a file at exactly the soft limit takes the auto '
        'path (boundary is inclusive)',
        () async {
      final captured = <QueuedTransfer>[];
      final watcher = buildWatcher(
        fileSizeOf: (_) async => 5 * 1024 * 1024,
        softLimitBytesOf: () => 5 * 1024 * 1024,
        onNeedsConfirmation: captured.add,
      );
      watcher.start();

      clipboard.emitChange(const ClipboardSnapshot(filePath: '/tmp/exact.bin'));
      await watcherIdle();

      expect(captured, isEmpty);
      expect(pushFn.calls, hasLength(1));
      watcher.stop();
    });

    test(
        'AC-T2-3 / AC-20: a null soft limit leaves behaviour untouched even '
        'when a confirmation sink is wired',
        () async {
      final captured = <QueuedTransfer>[];
      final watcher = buildWatcher(
        fileSizeOf: (_) async => 10 * 1024 * 1024,
        softLimitBytesOf: null,
        onNeedsConfirmation: captured.add,
      );
      watcher.start();

      clipboard.emitChange(const ClipboardSnapshot(filePath: '/tmp/ten.bin'));
      await watcherIdle();

      expect(captured, isEmpty);
      expect(pushFn.calls, hasLength(1));
      watcher.stop();
    });

    test(
        'AC-T2-4 / AC-1: a file under the soft limit auto-syncs with zero '
        'capture callbacks',
        () async {
      final captured = <QueuedTransfer>[];
      final watcher = buildWatcher(
        fileSizeOf: (_) async => 1024 * 1024,
        softLimitBytesOf: () => 5 * 1024 * 1024,
        onNeedsConfirmation: captured.add,
      );
      watcher.start();

      clipboard.emitChange(const ClipboardSnapshot(filePath: '/tmp/small.bin'));
      await watcherIdle();

      expect(captured, isEmpty);
      expect(pushFn.calls, hasLength(1));
      expect(offlineQueue.isEmpty, isTrue);
      watcher.stop();
    });

    test(
        'support: a wired soft limit WITHOUT a confirmation sink stays off — '
        'the file must not be silently dropped',
        () async {
      final watcher = buildWatcher(
        fileSizeOf: (_) async => 10 * 1024 * 1024,
        softLimitBytesOf: () => 5 * 1024 * 1024,
        onNeedsConfirmation: null,
      );
      watcher.start();

      clipboard.emitChange(const ClipboardSnapshot(filePath: '/tmp/ten.bin'));
      await watcherIdle();

      expect(pushFn.calls, hasLength(1));
      watcher.stop();
    });
  });
}

// ----------------------------------------------------------------------
// Test helpers
// ----------------------------------------------------------------------

/// Pumps the event loop enough times for the watcher's async pipeline to
/// settle. The pipeline is: stream event → async read → sha256 (microtask)
/// → route (microtask) → push (microtask). Three pumps cover the chain.
Future<void> watcherIdle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Fake [ClipboardInterface] with a controllable [changeCount] stream and
/// configurable snapshot.
class FakeClipboard implements ClipboardInterface {
  final StreamController<int> _controller = StreamController<int>.broadcast();
  ClipboardSnapshot _snapshot = const ClipboardSnapshot();
  int _count = 0;
  final List<String> writes = [];

  /// Simulates a system clipboard change: updates the snapshot and emits a
  /// new changeCount.
  void emitChange(ClipboardSnapshot snapshot) {
    _snapshot = snapshot;
    _controller.add(++_count);
  }

  @override
  ClipboardSnapshot read() => _snapshot;

  @override
  void writeText(String text) => writes.add(text);

  @override
  Stream<int> get changeCount => _controller.stream;
}

/// Fake [FileUploader] that returns a synthetic storage_key without any HTTP.
class FakeFileUploader implements FileUploader {
  final List<UploadCall> uploadCalls = [];

  @override
  void Function(String message)? get onLog => null;

  @override
  Future<String> upload({
    required List<int> bytes,
    String? mime,
    void Function(int sent, int total)? onProgress,
    String? bodySha256Hex,
  }) async {
    final key = 'fake-key-${uploadCalls.length}';
    uploadCalls.add(UploadCall(bytes.length, mime));
    return key;
  }
}

/// Record of a single [FileUploader.upload] invocation.
class UploadCall {
  const UploadCall(this.byteLength, this.mime);
  final int byteLength;
  final String? mime;
}

/// Recording [PushFn] double that stores every invocation and optionally
/// throws to simulate failure.
class RecordingPushFn {
  final List<PushClipPayload> calls = [];
  final List<PushClipResult> results = [];
  PushClipException? throwOnNext;
  PushClipException? alwaysThrow;

  Future<PushClipResult> call(PushClipPayload payload) async {
    calls.add(payload);
    if (alwaysThrow != null) {
      throw alwaysThrow!;
    }
    if (throwOnNext != null) {
      final e = throwOnNext!;
      throwOnNext = null;
      throw e;
    }
    final result = PushClipResult(
      accepted: true,
      duplicate: false,
      // Deterministic sentinel — real serverTs comes from the hub clock and
      // must differ from the locally-minted clientTs (both are "now"
      // otherwise, and the distinction under test would flake per-millisecond).
      serverTs: 1700000000123,
    );
    results.add(result);
    return result;
  }
}
