// T-34 / M5: MobileBroadcastService receive-pipeline tests.
//
// Seams under test (public interface only, tech spec §7 T-34):
//   * MobileBroadcastService.start/stop/outcomes
//
// Every AC gets one group (AC-T34-1..5) plus a lifecycle group. All platform
// collaborators are fakes driven on the host VM (LSP: same contracts as the
// Android adapters); the wire is a broadcast StreamController standing in
// for MobileSyncSession.incoming. Timing collaborators (merge window, dedup
// clock) are injected with tiny windows so no real sleeps are needed beyond
// short settle pumps.
//
// Expected notification copy comes from independently written test labels
// (never from the production formatter — no tautology).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_app/services/mobile_broadcast_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class _FakeClipboard implements ClipboardInterface {
  final List<String> writes = [];
  Object? throwOnWrite;

  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();

  @override
  void writeText(String text) {
    final error = throwOnWrite;
    if (error != null) throw error;
    writes.add(text);
  }

  @override
  Stream<int> get changeCount => const Stream.empty();
}

class _FakeNotification implements NotificationInterface {
  final List<Map<String, Object?>> calls = [];
  Object? throwOnNotify;

  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    final error = throwOnNotify;
    if (error != null) throw error;
    calls.add({'title': title, 'body': body, 'storageKey': storageKey});
  }

  @override
  Future<void> cancelAll() async {}
}

/// Deterministic label set (independent from the production formatter).
BroadcastNotificationLabels _testLabels() => BroadcastNotificationLabels(
      fileTitle: 'QCopy got a file',
      fileBody: (name, size, device) => '$name | $size | $device',
      summaryTitle: (count) => 'got $count files',
      summaryBody: (names) => names.join('+'),
    );

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

/// One record of a notifyFile call, for readable assertions.
({String title, String body, String? storageKey}) _callAt(
        _FakeNotification n, int i) =>
    (
      title: n.calls[i]['title']! as String,
      body: n.calls[i]['body']! as String,
      storageKey: n.calls[i]['storageKey'] as String?,
    );

class _Harness {
  _Harness({
    this.mergeWindow = const Duration(milliseconds: 10),
    this.summaryThreshold = 2,
    this.dedupWindow = const Duration(seconds: 10),
    ClipLedger? ledger,
    Future<void> Function(RecentItem item)? autoFetchImage,
  }) : guard = DedupGuard(
          window: dedupWindow,
          now: () => _clock,
        ) {
    service = MobileBroadcastService(
      incoming: controller.stream,
      clipboard: clipboard,
      notification: notification,
      dedupGuard: guard,
      hasher: const Sha256Hasher(),
      isForeground: () => foreground,
      notificationsEnabled: () async {
        if (permissionCheckerThrows) throw StateError('channel gone');
        return permissionGranted;
      },
      onFileDegraded: degraded.add,
      labels: _testLabels,
      fileMergeWindow: mergeWindow,
      summaryThreshold: summaryThreshold,
      ledger: ledger,
      autoFetchImage: autoFetchImage,
    );
    service.outcomes.listen(outcomes.add);
    service.start();
  }

  final StreamController<MessageEnvelope> controller =
      StreamController<MessageEnvelope>.broadcast();
  final _FakeClipboard clipboard = _FakeClipboard();
  final _FakeNotification notification = _FakeNotification();
  final List<BroadcastFileReceipt> degraded = [];
  final List<BroadcastOutcome> outcomes = [];

  final Duration mergeWindow;
  final int summaryThreshold;
  final Duration dedupWindow;
  final DedupGuard guard;

  late final MobileBroadcastService service;

  bool foreground = true;
  bool permissionGranted = true;
  bool permissionCheckerThrows = false;

  static DateTime _clock = DateTime(2026, 1, 1, 12);

  /// Advances the dedup clock (the guard reads it via `now`).
  void advanceClock(Duration d) => _clock = _clock.add(d);

  Future<void> emit(MessageEnvelope env) async {
    controller.add(env);
    await _settle();
  }

  /// Lets the merge window elapse and the flush settle.
  Future<void> flushWindow() async {
    await Future<void>.delayed(mergeWindow * 3);
    await _settle();
  }

  Future<void> _settle() async {
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Waits (bounded, real-time) until [condition] turns true.
  ///
  /// The landing pipeline crosses into REAL file IO (the preview store's
  /// image write, ledger rows), whose completion latency moves with machine
  /// load — a fixed microtask pump count flaked the pull-group tests
  /// (2026-12-10: store read before the write landed). Wait on the positive
  /// signal, then assert.
  Future<void> settleUntil(Future<bool> Function() condition) async {
    for (var i = 0; i < 750; i++) {
      if (await condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }
}

// ---------------------------------------------------------------------------
// Envelope builders
// ---------------------------------------------------------------------------

MessageEnvelope _env(MessageType type, MessagePayload payload, int seq) {
  return MessageEnvelope(
    proto: 'v1',
    type: type,
    msgId: 'msg-$seq',
    ts: 1700000000000 + seq,
    payload: payload,
  );
}

BroadcastClipPayload _textPayload(String text, {String? dedupHash}) {
  return BroadcastClipPayload(
    type: ClipType.text,
    body: ClipBody(text: text),
    sourceDevice: 'desktop-1',
    sourceApp: 'qcopy-desktop',
    clientTs: 1700000000000,
    serverTs: 1700000000001,
    recordId: 'rec-text',
    dedupHash: dedupHash,
  );
}

BroadcastClipPayload _imagePayload({String? dedupHash}) {
  return BroadcastClipPayload(
    type: ClipType.image,
    body: ClipBody(
      thumbnailB64: base64Encode(utf8.encode('thumb')),
      fullStorageKey: 'imgkey-1',
      width: 64,
      height: 64,
    ),
    sourceDevice: 'desktop-1',
    sourceApp: 'qcopy-desktop',
    clientTs: 1700000000000,
    serverTs: 1700000000001,
    recordId: 'rec-image',
    dedupHash: dedupHash,
  );
}

BroadcastClipPayload _filePayload(
  ClipType type, {
  String? filename,
  int? size,
  String? storageKey,
  String? dataB64,
  String? thumbnailB64,
  String mime = 'application/zip',
  String? dedupHash,
}) {
  return BroadcastClipPayload(
    type: type,
    body: ClipBody(
      filename: filename,
      size: size,
      mime: mime,
      storageKey: storageKey,
      dataB64: dataB64,
      thumbnailB64: thumbnailB64,
    ),
    sourceDevice: 'desktop-1',
    sourceApp: 'qcopy-desktop',
    clientTs: 1700000000000,
    serverTs: 1700000000001,
    recordId: 'rec-file',
    dedupHash: dedupHash,
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('AC-T34-1 text/image BROADCAST silently writes the clipboard', () {
    test('text broadcast writes the clipboard and reports a foreground toast',
        () async {
      final h = _Harness();

      await h.emit(_env(MessageType.broadcastClip,
          _textPayload('hello', dedupHash: 'hash-1'), 1));

      expect(h.clipboard.writes, ['hello']);
      expect(h.notification.calls, isEmpty,
          reason: 'text receipts never fire notifications');
      final outcome = h.outcomes.whereType<BroadcastTextWritten>().single;
      expect(outcome.foreground, isTrue,
          reason: 'app foreground → light toast flag');
      expect(outcome.preview, 'hello');
      expect(outcome.hash, 'hash-1');
    });

    test('background text write is silent (no toast flag)', () async {
      final h = _Harness()..foreground = false;

      await h.emit(_env(MessageType.broadcastClip,
          _textPayload('hello', dedupHash: 'hash-1'), 1));

      expect(h.clipboard.writes, ['hello'],
          reason: 'the clipboard write itself is background-safe');
      expect(h.outcomes.whereType<BroadcastTextWritten>().single.foreground,
          isFalse);
    });

    test('image broadcast does not write the binary clipboard (A-ARCH-4)',
        () async {
      final h = _Harness();

      await h.emit(_env(
          MessageType.broadcastClip, _imagePayload(dedupHash: 'img-h'), 1));

      expect(h.clipboard.writes, isEmpty,
          reason: 'ClipboardInterface is text-only in v1.1');
      final outcome = h.outcomes.whereType<BroadcastImageReceived>().single;
      expect(outcome.foreground, isTrue);
      expect(outcome.hash, 'img-h');
    });

    test('empty text broadcast is ignored', () async {
      final h = _Harness();

      await h.emit(
          _env(MessageType.broadcastClip, _textPayload('', dedupHash: 'e'), 1));

      expect(h.clipboard.writes, isEmpty);
      expect(h.outcomes.whereType<BroadcastIgnored>(), isNotEmpty);
      expect(h.outcomes.whereType<BroadcastTextWritten>(), isEmpty);
    });

    test('clipboard write failure is reported and the service survives',
        () async {
      final h = _Harness();
      h.clipboard.throwOnWrite = StateError('clipboard dead');

      await h.emit(_env(
          MessageType.broadcastClip, _textPayload('first', dedupHash: 'a'), 1));
      expect(h.outcomes.whereType<BroadcastFailed>(), isNotEmpty,
          reason: 'write failure must surface as a failure outcome');
      expect(h.clipboard.writes, isEmpty);

      h.clipboard.throwOnWrite = null;
      await h.emit(_env(
          MessageType.broadcastClip, _textPayload('second', dedupHash: 'b'), 2));
      expect(h.clipboard.writes, ['second'],
          reason: 'one failed write must not kill the pipeline');
    });

    test('long text preview is truncated for feedback surfaces', () async {
      final h = _Harness();
      final longText = 'x' * 5000;

      await h.emit(_env(
          MessageType.broadcastClip, _textPayload(longText, dedupHash: 'l'), 1));

      final outcome = h.outcomes.whereType<BroadcastTextWritten>().single;
      expect(outcome.preview.length, lessThan(100),
          reason: 'a 5k-char preview would blow up toasts/logs');
      expect(outcome.preview.startsWith('x'), isTrue);
    });

    test(
        'markSeen by the push path suppresses the echoed broadcast (BR-T02)',
        () async {
      final h = _Harness();
      // Simulates this device having just PUSHed 'hello' — PushClipUseCase
      // marks the content hash seen on the shared guard.
      h.guard.markSeen('hash-pushed');

      await h.emit(_env(MessageType.broadcastClip,
          _textPayload('hello', dedupHash: 'hash-pushed'), 1));

      expect(h.clipboard.writes, isEmpty,
          reason: 'the echo of our own push must not write the clipboard');
      expect(h.outcomes.whereType<BroadcastSkipped>().single.hash,
          'hash-pushed');
    });
  });

  group('AC-T34-2 file broadcasts trigger metadata notifications', () {
    test('file_small notification carries filename, size and source device',
        () async {
      final h = _Harness();

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: '设计稿.zip',
              size: 2048,
              dataB64: base64Encode(utf8.encode('zip-bytes')),
              dedupHash: 'fs-1'),
          1));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(1));
      final call = _callAt(h.notification, 0);
      expect(call.title, 'QCopy got a file');
      expect(call.body, '设计稿.zip | 2 KB | desktop-1');
      expect(call.storageKey, isNotNull,
          reason: 'the tap payload needs a locator (content sha256)');
    });

    test('file_large notifies metadata + storage_key and never downloads',
        () async {
      final h = _Harness();

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileLarge,
              filename: 'big.iso',
              size: 18 * 1024 * 1024,
              storageKey: 'sha256-large-key',
              dedupHash: 'fl-1'),
          1));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(1));
      final call = _callAt(h.notification, 0);
      expect(call.storageKey, 'sha256-large-key',
          reason: 'file_large metadata carries the lazy-download key');
      expect(call.body, contains('big.iso'));
      expect(call.body, contains('desktop-1'));
      // No-download guarantee: no clipboard write, no failure, metadata only.
      expect(h.clipboard.writes, isEmpty,
          reason: 'file content is never touched for file_large');
      expect(h.outcomes.whereType<BroadcastFailed>(), isEmpty);
      final receipt =
          h.outcomes.whereType<BroadcastNotified>().single.receipt;
      expect(receipt.isLarge, isTrue);
      expect(receipt.storageKey, 'sha256-large-key');
    });

    test('file without a filename falls back to a generic name', () async {
      final h = _Harness();

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              size: 10, dataB64: 'QQ==', dedupHash: 'noname'),
          1));
      await h.flushWindow();

      expect(_callAt(h.notification, 0).body, contains('file'));
    });

    test('notification failure surfaces as an outcome without killing the '
        'pipeline', () async {
      final h = _Harness();
      h.notification.throwOnNotify = StateError('channel closed');

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'a.zip', size: 5, dataB64: 'QQ==', dedupHash: 'n1'),
          1));
      await h.flushWindow();

      expect(h.outcomes.whereType<BroadcastFailed>(), isNotEmpty);

      h.notification.throwOnNotify = null;
      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'b.zip', size: 5, dataB64: 'Qg==', dedupHash: 'n2'),
          2));
      await h.flushWindow();
      expect(h.notification.calls, hasLength(1));
    });
  });

  group('AC-T34-3 dedup window (same sha256 stays fully silent)', () {
    test('second identical text broadcast within the window is skipped',
        () async {
      final h = _Harness();
      final env = _env(
          MessageType.broadcastClip, _textPayload('dup', dedupHash: 'dup-h'), 1);

      await h.emit(env);
      await h.emit(_env(
          MessageType.broadcastClip, _textPayload('dup', dedupHash: 'dup-h'), 2));

      expect(h.clipboard.writes, ['dup'], reason: 'written exactly once');
      expect(h.outcomes.whereType<BroadcastSkipped>(), hasLength(1));
      expect(h.outcomes.whereType<BroadcastTextWritten>(), hasLength(1));
    });

    test('skipped broadcasts are completely silent (no toast, no notify)',
        () async {
      final h = _Harness();
      await h.emit(_env(MessageType.broadcastClip,
          _textPayload('dup', dedupHash: 'd'), 1));
      await h.emit(_env(
          MessageType.broadcastClip, _textPayload('dup', dedupHash: 'd'), 2));

      final skipped = h.outcomes.whereType<BroadcastSkipped>().single;
      expect(skipped.hash, 'd');
      // "Completely silent": only one observable side effect in total.
      expect(h.clipboard.writes, hasLength(1));
      expect(h.notification.calls, isEmpty);
    });

    test('the dedup window expiry lets identical content through again',
        () async {
      final h = _Harness();

      await h.emit(
          _env(MessageType.broadcastClip, _textPayload('again', dedupHash: 'w'),
              1));
      h.advanceClock(h.dedupWindow + const Duration(seconds: 1));
      await h.emit(
          _env(MessageType.broadcastClip, _textPayload('again', dedupHash: 'w'),
              2));

      expect(h.clipboard.writes, ['again', 'again']);
      expect(h.outcomes.whereType<BroadcastSkipped>(), isEmpty);
    });

    test('second identical file broadcast skips the notification', () async {
      final h = _Harness();
      final file = _filePayload(ClipType.fileLarge,
          filename: 'f.zip',
          size: 1,
          storageKey: 'key-f',
          dedupHash: 'file-dup');

      await h.emit(_env(MessageType.broadcastClip, file, 1));
      await h.flushWindow();
      await h.emit(_env(MessageType.broadcastClip, file, 2));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(1));
      expect(h.outcomes.whereType<BroadcastSkipped>(), hasLength(1));
    });
  });

  group('AC-T34-4 merge window and SYNC_BATCH summary', () {
    test('a single file is notified individually after the window', () async {
      final h = _Harness();

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'one.txt', size: 3, dataB64: 'QQ==', dedupHash: 's1'),
          1));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(1));
      expect(_callAt(h.notification, 0).title, 'QCopy got a file');
      expect(h.outcomes.whereType<BroadcastNotified>(), hasLength(1));
    });

    test('multiple files in one window merge into a single summary',
        () async {
      final h = _Harness();

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'a.txt', size: 1, dataB64: 'QQ==', dedupHash: 'm1'),
          1));
      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'b.txt', size: 1, dataB64: 'Qg==', dedupHash: 'm2'),
          2));
      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileLarge,
              filename: 'c.iso',
              size: 999999,
              storageKey: 'k-c',
              dedupHash: 'm3'),
          3));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(1),
          reason: 'one merged summary, not three notifications');
      final call = _callAt(h.notification, 0);
      expect(call.title, 'got 3 files');
      expect(call.body, contains('a.txt'));
      final merged = h.outcomes.whereType<BroadcastMergedIntoSummary>();
      expect(merged, hasLength(3));
      expect(merged.every((o) => o.summaryCount == 3), isTrue);
    });

    test('files in separate windows notify individually', () async {
      final h = _Harness(
          mergeWindow: const Duration(milliseconds: 30));

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'first.txt',
              size: 1,
              dataB64: 'QQ==',
              dedupHash: 'w1'),
          1));
      await h.flushWindow();
      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'last.txt',
              size: 1,
              dataB64: 'Qg==',
              dedupHash: 'w2'),
          2));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(2));
      expect(_callAt(h.notification, 0).body, contains('first.txt'));
      expect(_callAt(h.notification, 1).body, contains('last.txt'));
    });

    test('the summary threshold is configurable (A11 可调)', () async {
      final h = _Harness(summaryThreshold: 3);

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'a.txt', size: 1, dataB64: 'QQ==', dedupHash: 'th1'),
          1));
      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'b.txt', size: 1, dataB64: 'Qg==', dedupHash: 'th2'),
          2));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(2),
          reason: 'below the configured threshold: individual receipts');
      expect(h.outcomes.whereType<BroadcastMergedIntoSummary>(), isEmpty);
    });

    test('SYNC_BATCH replay of several files yields one summary immediately',
        () async {
      final h = _Harness();
      final records = <Map<String, dynamic>>[
        for (var i = 0; i < 3; i++)
          _filePayload(ClipType.fileSmall,
                  filename: 'r$i.txt',
                  size: 1,
                  dataB64: 'QQ==',
                  dedupHash: 'batch-$i')
              .toJson(),
      ];

      await h.emit(_env(
          MessageType.syncBatch, SyncBatchPayload(records: records, hasMore: false, nextCursor: 42), 1));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(1));
      expect(_callAt(h.notification, 0).title, 'got 3 files');
      expect(h.outcomes.whereType<BroadcastMergedIntoSummary>(), hasLength(3));
    });

    test('SYNC_BATCH replay with a single file notifies it individually',
        () async {
      final h = _Harness();
      final records = [
        _filePayload(ClipType.fileSmall,
                filename: 'solo.txt',
                size: 1,
                dataB64: 'QQ==',
                dedupHash: 'solo')
            .toJson(),
      ];

      await h.emit(_env(
          MessageType.syncBatch, SyncBatchPayload(records: records, hasMore: false, nextCursor: 7), 1));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(1));
      expect(_callAt(h.notification, 0).title, 'QCopy got a file');
    });

    test('an empty SYNC_BATCH triggers no notification', () async {
      final h = _Harness();

      await h.emit(_env(MessageType.syncBatch,
          const SyncBatchPayload(records: [], hasMore: false, nextCursor: 1), 1));
      await h.flushWindow();

      expect(h.notification.calls, isEmpty);
      expect(h.outcomes, isEmpty);
    });

    test('a malformed SYNC_BATCH record is ignored without breaking the rest',
        () async {
      final h = _Harness();
      final records = <Map<String, dynamic>>[
        {'garbage': true}, // not a clip record
        _filePayload(ClipType.fileSmall,
                filename: 'ok.txt',
                size: 1,
                dataB64: 'QQ==',
                dedupHash: 'ok')
            .toJson(),
      ];

      await h.emit(_env(
          MessageType.syncBatch, SyncBatchPayload(records: records, hasMore: false, nextCursor: 2), 1));
      await h.flushWindow();

      expect(h.outcomes.whereType<BroadcastIgnored>(), hasLength(1));
      expect(h.notification.calls, hasLength(1));
      expect(_callAt(h.notification, 0).body, contains('ok.txt'));
    });
  });

  group('AC-T34-5 notification-permission degradation (A12)', () {
    test('denied permission degrades file receipts to the in-app banner',
        () async {
      final h = _Harness()..permissionGranted = false;

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'missed.txt',
              size: 12,
              dataB64: 'QQ==',
              dedupHash: 'deg-1'),
          1));
      await h.flushWindow();

      expect(h.notification.calls, isEmpty,
          reason: 'no notification surface available');
      expect(h.degraded, hasLength(1));
      expect(h.degraded.single.filename, 'missed.txt');
      expect(h.outcomes.whereType<BroadcastBannerDegraded>(), hasLength(1));
    });

    test('a crashing permission checker degrades to the banner (resilient '
        'default)', () async {
      final h = _Harness()..permissionCheckerThrows = true;

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileLarge,
              filename: 'x.iso',
              size: 9,
              storageKey: 'k-x',
              dedupHash: 'deg-2'),
          1));
      await h.flushWindow();

      expect(h.notification.calls, isEmpty);
      expect(h.degraded, hasLength(1));
    });

    test('denied permission does not affect text clipboard writes',
        () async {
      final h = _Harness()..permissionGranted = false;

      await h.emit(_env(MessageType.broadcastClip,
          _textPayload('still works', dedupHash: 't'), 1));

      expect(h.clipboard.writes, ['still works'],
          reason: 'the banner degradation is file-only (A12)');
      expect(h.degraded, isEmpty);
    });

    test('granted permission notifies normally', () async {
      final h = _Harness()..permissionGranted = true;

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'fine.txt',
              size: 1,
              dataB64: 'QQ==',
              dedupHash: 'ok-1'),
          1));
      await h.flushWindow();

      expect(h.notification.calls, hasLength(1));
      expect(h.degraded, isEmpty);
      expect(h.outcomes.whereType<BroadcastBannerDegraded>(), isEmpty);
    });
  });

  group('service lifecycle', () {
    test('stop cancels the subscription and drops pending notifications',
        () async {
      final h = _Harness();

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'pending.txt',
              size: 1,
              dataB64: 'QQ==',
              dedupHash: 'p1'),
          1));
      await h.service.stop();
      await h.flushWindow();

      expect(h.notification.calls, isEmpty,
          reason: 'stop() must not fire notifications during teardown');
    });

    test('start is idempotent (no double subscription)', () async {
      final h = _Harness();
      await h.service.start();
      await h.service.start();

      await h.emit(_env(
          MessageType.broadcastClip, _textPayload('once', dedupHash: 'o'), 1));

      expect(h.clipboard.writes, ['once']);
      expect(h.outcomes.whereType<BroadcastTextWritten>(), hasLength(1));
    });

    test('non-clip envelopes are ignored', () async {
      final h = _Harness();

      await h.emit(_env(
          MessageType.ack, const AckPayload(serverTs: 1, accepted: true), 1));

      expect(h.outcomes, isEmpty);
      expect(h.clipboard.writes, isEmpty);
      expect(h.notification.calls, isEmpty);
    });
  });

  group('MissedFilesBannerState', () {
    test('appends entries immutably and exposes the count', () {
      final state = MissedFilesBannerState.empty
          .append(const MissedFileEntry(
              filename: 'a.txt', size: 1, storageKey: 'k'))
          .append(const MissedFileEntry(filename: 'b.txt', size: 2));

      expect(state.count, 2);
      expect(state.entries.last.filename, 'b.txt');
      expect(MissedFilesBannerState.empty.count, 0);
    });
  });

  group('humanizeByteCount', () {
    test('formats byte tiers', () {
      expect(humanizeByteCount(0), '0 B');
      expect(humanizeByteCount(2048), '2 KB');
      expect(humanizeByteCount(18 * 1024 * 1024), '18 MB');
    });
  });

  // 2026-10: a received picture has to BE a picture. The hub keeps file
  // content in a blob and the broadcast carries only its storage key, so the
  // pipeline pulls image content itself instead of leaving a download row.
  group('landed images are pulled, not parked', () {
    late Directory dir;
    late ClipLedger ledger;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('qcopy_pull');
      ledger = ClipLedger(
        previews: ImagePreviewStore(resolveBaseDir: () async => dir),
      );
    });

    tearDown(() async {
      await ledger.dispose();
      if (dir.existsSync()) await dir.delete(recursive: true);
    });

    test('an image file clip with nothing renderable goes to the download',
        () async {
      final pulled = <RecentItem>[];
      final h = _Harness(
        ledger: ledger,
        autoFetchImage: (item) async => pulled.add(item),
      );

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileLarge,
              filename: 'shot.png',
              mime: 'image/png',
              size: 4 << 20,
              storageKey: 'blob-1',
              dedupHash: 'img-1'),
          1));
      await h.settleUntil(() async => pulled.isNotEmpty);

      expect(pulled, hasLength(1));
      expect(pulled.single.dedupHash, 'img-1');
      expect(pulled.single.type, ClipItemType.fileLarge);
    });

    test('a non-image file is never pulled', () async {
      var pulls = 0;
      final h = _Harness(
        ledger: ledger,
        autoFetchImage: (item) async => pulls++,
      );

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileLarge,
              filename: 'report.zip', size: 99, storageKey: 'blob-2'),
          1));

      expect(pulls, 0);
    });

    test('bytes that arrived inline are already renderable — no pull',
        () async {
      var pulls = 0;
      final h = _Harness(
        ledger: ledger,
        autoFetchImage: (item) async => pulls++,
      );

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'shot.png',
              mime: 'image/png',
              thumbnailB64: base64Encode(utf8.encode('pixels')),
              storageKey: 'blob-3',
              dedupHash: 'img-3'),
          1));
      final previews = ImagePreviewStore(resolveBaseDir: () async => dir);
      // Wait for the inline preview to reach the store (real file IO), then
      // the not-pulled assertion is sound.
      await h.settleUntil(() async => (await previews.read('img-3')) != null);

      expect(pulls, 0);
      expect(
          await ImagePreviewStore(resolveBaseDir: () async => dir)
              .read('img-3'),
          utf8.encode('pixels'));
    });

    test('a refused pull leaves the clip landed (the file card is the fallback)',
        () async {
      final h = _Harness(
        ledger: ledger,
        autoFetchImage: (item) async => throw StateError('OFFLINE'),
      );

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileSmall,
              filename: 'shot.png',
              mime: 'image/png',
              storageKey: 'blob-4',
              dedupHash: 'img-4'),
          1));
      await h.flushWindow();

      expect(h.outcomes.any((o) => o is BroadcastFailed), isFalse,
          reason: 'the failure is logged, not surfaced as a failed clip');
    });
  });

  // §2.6 掉线补推: the hub replays offline-period records as plain
  // BROADCAST_CLIP frames (at-least-once). Records this device already
  // landed must not re-materialize (no clipboard write, toast or fetch).
  group('§2.6 catch-up replay dedup', () {
    test('a replayed record already in the store is fully silent', () async {
      final store = _SeedableStore()..landed.add('replay-1');
      final h = _Harness(ledger: ClipLedger(store: store));

      await h.emit(_env(MessageType.broadcastClip,
          _textPayload('stale', dedupHash: 'replay-1'), 1));
      await h.settleUntil(() async => h.outcomes.isNotEmpty);

      expect(h.clipboard.writes, isEmpty);
      expect(h.outcomes.single, isA<BroadcastSkipped>());
    });

    test('a genuinely new record in the same replay still lands', () async {
      final store = _SeedableStore()..landed.add('other-old');
      final h = _Harness(ledger: ClipLedger(store: store));

      await h.emit(_env(MessageType.broadcastClip,
          _textPayload('fresh', dedupHash: 'replay-new'), 1));
      await h.settleUntil(() async => h.outcomes.isNotEmpty);

      expect(h.clipboard.writes, ['fresh']);
      expect(h.outcomes.whereType<BroadcastTextWritten>(), hasLength(1));
    });

    test('a replayed image never reaches the auto-fetch', () async {
      final store = _SeedableStore()..landed.add('img-old');
      var pulls = 0;
      final h = _Harness(
        ledger: ClipLedger(store: store),
        autoFetchImage: (item) async => pulls++,
      );

      await h.emit(_env(
          MessageType.broadcastClip,
          _filePayload(ClipType.fileLarge,
              filename: 'shot.png',
              mime: 'image/png',
              size: 4 << 20,
              storageKey: 'blob-old',
              dedupHash: 'img-old'),
          1));
      // Wait for the replay to be adjudicated (real IO inside the ledger),
      // then the never-fetched assertion is sound.
      await h.settleUntil(() async => h.outcomes.isNotEmpty);

      expect(pulls, 0);
      expect(h.outcomes.single, isA<BroadcastSkipped>());
    });
  });
}

/// In-memory [LocalStore] with a pre-seedable landed set (RecentLookupStore).
class _SeedableStore implements LocalStore, RecentLookupStore {
  final landed = <String>{};

  @override
  Future<int?> getCursor() async => null;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async => const [];

  @override
  Future<void> upsert(RecentItem record) async => landed.add(record.dedupHash);

  @override
  Future<void> delete(String dedupHash) async => landed.remove(dedupHash);

  @override
  Future<void> close() async {}

  @override
  Future<bool> hasRecent(String dedupHash) async => landed.contains(dedupHash);

  @override
  Future<int?> recentClientTs(String dedupHash) async => null;
}
