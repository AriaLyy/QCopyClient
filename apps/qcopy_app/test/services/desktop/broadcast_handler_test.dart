// T-18 RED: tests for BroadcastHandler — the US-T06 receive-routing service.
//
// Seam under test: BroadcastHandler. It subscribes to the incoming WS message
// stream, filters for BROADCAST_CLIP, and routes by clip type:
//   text    → silent clipboard write (AC-T18-1)
//   image   → dedup guard mark-seen (interface-limited; see open issue)
//   file_*  → system notification with lazy-download storage_key (AC-T18-2)
//
// Before any write/notify it consults DedupGuard.shouldSkip (10s window) to
// suppress the broadcast loop (AC-T18-3 / BR-T02 / BR-M04). Multiple file
// broadcasts arriving in a burst are merged into a single summary notification
// (AC-T18-5 / offline recovery).
//
// All collaborators are real (Sha256Hasher, DedupGuard) or simple fakes
// (FakeClipboard, FakeNotification, StreamController) so the tests exercise the
// handler's *routing logic*, not the platform layer.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/broadcast_handler.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('BroadcastHandler', () {
    late StreamController<MessageEnvelope> incoming;
    late FakeClipboard clipboard;
    late FakeNotification notification;
    late DedupGuard dedupGuard;
    late Sha256Hasher hasher;

    setUp(() {
      incoming = StreamController<MessageEnvelope>.broadcast();
      clipboard = FakeClipboard();
      notification = FakeNotification();
      dedupGuard = DedupGuard();
      hasher = const Sha256Hasher();
    });

    tearDown(() {
      incoming.close();
    });

    /// Builds a handler wired with the standard test dependencies.
    BroadcastHandler buildHandler({
      Duration fileMergeWindow = const Duration(milliseconds: 300),
      void Function(String message)? onToast,
      ClipLedger? ledger,
    }) {
      return BroadcastHandler(
        incoming: incoming.stream,
        clipboard: clipboard,
        notification: notification,
        dedupGuard: dedupGuard,
        hasher: hasher,
        fileMergeWindow: fileMergeWindow,
        onToast: onToast,
        ledger: ledger,
      );
    }

    /// Builds a BROADCAST_CLIP envelope wrapping [payload].
    MessageEnvelope broadcastEnvelope(BroadcastClipPayload payload) {
      return MessageEnvelope(
        proto: 'v1',
        type: MessageType.broadcastClip,
        msgId: 'msg-${DateTime.now().microsecondsSinceEpoch}',
        ts: DateTime.now().millisecondsSinceEpoch,
        payload: payload,
      );
    }

    /// Builds a text broadcast payload.
    BroadcastClipPayload textPayload(String text,
        {String? dedupHash, int? clientTs}) {
      return BroadcastClipPayload(
        type: ClipType.text,
        body: ClipBody(text: text),
        sourceDevice: 'other-device',
        sourceApp: 'test',
        clientTs:
            clientTs ?? DateTime.now().millisecondsSinceEpoch,
        serverTs: DateTime.now().millisecondsSinceEpoch,
        recordId: 'rec-1',
        dedupHash: dedupHash,
      );
    }

    /// Builds a file_small broadcast payload (inline data_b64).
    BroadcastClipPayload fileSmallPayload(String filename,
        {String? dedupHash}) {
      return BroadcastClipPayload(
        type: ClipType.fileSmall,
        body: ClipBody(
          filename: filename,
          mime: 'application/pdf',
          size: 1024,
          dataB64: base64Encode(utf8.encode('file-content')),
        ),
        sourceDevice: 'other-device',
        sourceApp: 'test',
        clientTs: DateTime.now().millisecondsSinceEpoch,
        serverTs: DateTime.now().millisecondsSinceEpoch,
        recordId: 'rec-2',
        dedupHash: dedupHash,
      );
    }

    /// Builds a file_large broadcast payload (storage_key only, no inline data).
    BroadcastClipPayload fileLargePayload(
      String filename, {
      String storageKey = 'sha256-abc123',
      String? dedupHash,
    }) {
      return BroadcastClipPayload(
        type: ClipType.fileLarge,
        body: ClipBody(
          filename: filename,
          mime: 'application/zip',
          size: 1024 * 1024,
          storageKey: storageKey,
        ),
        sourceDevice: 'other-device',
        sourceApp: 'test',
        clientTs: DateTime.now().millisecondsSinceEpoch,
        serverTs: DateTime.now().millisecondsSinceEpoch,
        recordId: 'rec-3',
        dedupHash: dedupHash,
      );
    }

    // ------------------------------------------------------------------
    // AC-T18-1: text silently writes to clipboard
    // ------------------------------------------------------------------

    test(
        'AC-T18-1: a text broadcast writes the text to the clipboard '
        'silently', () async {
      final handler = buildHandler();
      handler.start();

      incoming.add(broadcastEnvelope(textPayload('hello from other device')));
      await handlerIdle();

      expect(clipboard.writes, hasLength(1));
      expect(clipboard.writes.single, 'hello from other device');
      // No notification fired for text (BR-T03: text is silent).
      expect(notification.fileCalls, isEmpty);

      handler.stop();
    });

    test(
        'AC-T18-1: text broadcast does not fire a system notification '
        '(silent write)', () async {
      final handler = buildHandler();
      handler.start();

      incoming.add(broadcastEnvelope(textPayload('quiet text')));
      await handlerIdle();

      expect(notification.fileCalls, isEmpty);
      handler.stop();
    });

    test('AC-T18-1: image broadcast is processed without crash', () async {
      final handler = buildHandler();
      handler.start();

      final payload = BroadcastClipPayload(
        type: ClipType.image,
        body: ClipBody(
          thumbnailB64: base64Encode([1, 2, 3]),
          fullStorageKey: 'sha256-imgkey',
          width: 100,
          height: 100,
        ),
        sourceDevice: 'other-device',
        sourceApp: 'test',
        clientTs: DateTime.now().millisecondsSinceEpoch,
        serverTs: DateTime.now().millisecondsSinceEpoch,
        recordId: 'rec-img',
      );

      incoming.add(broadcastEnvelope(payload));
      await handlerIdle();

      // Image mark-seen prevents clipboard-watcher re-push loop.
      // Note: binary clipboard write is interface-limited (open issue).
      // The handler should not crash and should mark the hash seen.
      expect(handler.lastResult, isNot(BroadcastResult.error));
      handler.stop();
    });

    // ------------------------------------------------------------------
    // AC-T18-2: file triggers notification, click → file list / lazy download
    // ------------------------------------------------------------------

    test(
        'AC-T18-2: a file_small broadcast triggers a system notification',
        () async {
      final handler = buildHandler();
      handler.start();

      incoming.add(broadcastEnvelope(fileSmallPayload('report.pdf')));
      await handlerIdle();
      await handler.flushMergedFileNotifications();

      expect(notification.fileCalls, hasLength(1));
      expect(notification.fileCalls.single.title, contains('report.pdf'));
      // Clipboard is NOT written for file types (BR-T03).
      expect(clipboard.writes, isEmpty);
      handler.stop();
    });

    test(
        'AC-T18-2: a file_large broadcast triggers a notification with '
        'storageKey for lazy download', () async {
      final handler = buildHandler();
      handler.start();

      incoming.add(broadcastEnvelope(
          fileLargePayload('archive.zip', storageKey: 'sha256-largekey')));
      await handlerIdle();
      await handler.flushMergedFileNotifications();

      expect(notification.fileCalls, hasLength(1));
      // storageKey is passed through so the platform layer can build a
      // lazy-download action on tap (BR-T03 / US-T07).
      expect(notification.fileCalls.single.storageKey, 'sha256-largekey');
      handler.stop();
    });

    test(
        'AC-T18-2: file_large notification body indicates the file name '
        'for the user', () async {
      final handler = buildHandler();
      handler.start();

      incoming.add(broadcastEnvelope(fileLargePayload('big.iso')));
      await handlerIdle();
      await handler.flushMergedFileNotifications();

      expect(notification.fileCalls, hasLength(1));
      expect(notification.fileCalls.single.body, contains('big.iso'));
      handler.stop();
    });

    // ------------------------------------------------------------------
    // AC-T18-3: 10s same sha256 not repeated (anti-loop)
    // ------------------------------------------------------------------

    test(
        'AC-T18-3: a broadcast whose dedupHash was recently markSeen is '
        'skipped (anti-loop)', () async {
      final handler = buildHandler();
      handler.start();

      // Simulate the push path marking this hash seen (the clipboard watcher
      // or push use-case marks the hash right before sending PUSH_CLIP).
      const hash = 'abc123hash';
      dedupGuard.markSeen(hash);

      // The BROADCAST comes back with the same dedupHash.
      incoming.add(broadcastEnvelope(textPayload('loop text', dedupHash: hash)));
      await handlerIdle();

      // Skipped — no clipboard write, no notification.
      expect(clipboard.writes, isEmpty);
      expect(handler.lastResult, BroadcastResult.skipped);
      handler.stop();
    });

    test(
        'AC-T18-3: two identical text broadcasts with the same dedupHash — '
        'second is skipped', () async {
      final handler = buildHandler();
      handler.start();

      const hash = 'samehash';
      incoming.add(broadcastEnvelope(textPayload('once', dedupHash: hash)));
      await handlerIdle();

      // First broadcast is written.
      expect(clipboard.writes, hasLength(1));

      // Second identical broadcast within the window is skipped.
      incoming.add(broadcastEnvelope(textPayload('once', dedupHash: hash)));
      await handlerIdle();

      expect(clipboard.writes, hasLength(1));
      handler.stop();
    });

    test(
        'AC-T18-3: different content (different hash) is not skipped',
        () async {
      final handler = buildHandler();
      handler.start();

      incoming.add(broadcastEnvelope(textPayload('first', dedupHash: 'h1')));
      await handlerIdle();
      incoming.add(broadcastEnvelope(textPayload('second', dedupHash: 'h2')));
      await handlerIdle();

      expect(clipboard.writes, hasLength(2));
      handler.stop();
    });

    test(
        'AC-T18-3: file broadcast with a seen dedupHash is skipped '
        '(no notification)', () async {
      final handler = buildHandler();
      handler.start();

      const hash = 'filehash';
      dedupGuard.markSeen(hash);

      incoming.add(
          broadcastEnvelope(fileSmallPayload('dup.pdf', dedupHash: hash)));
      await handlerIdle();
      await handler.flushMergedFileNotifications();

      expect(notification.fileCalls, isEmpty);
      handler.stop();
    });

    // ------------------------------------------------------------------
    // AC-T18-4: receive BROADCAST → write clipboard <500ms
    // ------------------------------------------------------------------

    test(
        'AC-T18-4: processing a text broadcast completes within 500ms '
        '(latency budget)', () async {
      final handler = buildHandler();
      handler.start();

      final sw = Stopwatch()..start();
      incoming.add(broadcastEnvelope(
          textPayload('perf test ${List.filled(1000, 'x').join()}')));
      await handlerIdle();
      sw.stop();

      expect(sw.elapsedMilliseconds, lessThan(500));
      expect(clipboard.writes, hasLength(1));
      handler.stop();
    });

    // ------------------------------------------------------------------
    // AC-T18-5: offline recovery merge notification
    // ------------------------------------------------------------------

    test(
        'AC-T18-5: multiple file broadcasts in a batch produce a single '
        'merged summary notification', () async {
      final handler = buildHandler();
      handler.start();

      await handler.handleSyncBatchRecords([
        fileLargePayload('file1.zip', storageKey: 'k1', dedupHash: 'h1'),
        fileLargePayload('file2.zip', storageKey: 'k2', dedupHash: 'h2'),
        fileLargePayload('file3.zip', storageKey: 'k3', dedupHash: 'h3'),
      ]);

      // One merged notification, not three.
      expect(notification.fileCalls, hasLength(1));
      expect(notification.fileCalls.single.title, contains('3'));
      handler.stop();
    });

    test(
        'AC-T18-5: a single file in batch replay produces a single '
        '(non-merged) notification', () async {
      final handler = buildHandler();
      handler.start();

      await handler.handleSyncBatchRecords([
        fileLargePayload('only.pdf', storageKey: 'key1', dedupHash: 'h1'),
      ]);

      expect(notification.fileCalls, hasLength(1));
      expect(notification.fileCalls.single.title, contains('only.pdf'));
      handler.stop();
    });

    test(
        'AC-T18-5: real-time burst of file broadcasts merges within the '
        'window', () async {
      final handler = buildHandler(
        fileMergeWindow: const Duration(milliseconds: 100),
      );
      handler.start();

      // Send three file broadcasts in quick succession (real-time burst).
      incoming.add(
          broadcastEnvelope(fileSmallPayload('a.txt', dedupHash: 'a')));
      incoming.add(
          broadcastEnvelope(fileSmallPayload('b.txt', dedupHash: 'b')));
      incoming.add(
          broadcastEnvelope(fileSmallPayload('c.txt', dedupHash: 'c')));
      await handlerIdle();

      // Wait for the merge window to expire + flush.
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(notification.fileCalls, hasLength(1));
      expect(notification.fileCalls.single.title, contains('3'));
      handler.stop();
    });

    // ------------------------------------------------------------------
    // §2.6 掉线补推: replayed records already landed must stay silent
    // ------------------------------------------------------------------

    test(
        '§2.6: a catch-up replay of an already-landed record writes nothing '
        'and fires no toast', () async {
      final toasts = <String>[];
      final store = _SeedableStore()..landed.add('replayed-hash');
      final handler = buildHandler(
        ledger: ClipLedger(store: store),
        onToast: toasts.add,
      );
      handler.start();

      incoming.add(broadcastEnvelope(
          textPayload('stale text', dedupHash: 'replayed-hash')));
      await handlerIdle();

      expect(clipboard.writes, isEmpty);
      expect(toasts, isEmpty);
      expect(notification.fileCalls, isEmpty);
      expect(handler.lastResult, BroadcastResult.skipped);
      handler.stop();
    });

    test('§2.6: a genuinely new record in the same replay still lands',
        () async {
      final store = _SeedableStore()..landed.add('other-old');
      final handler = buildHandler(ledger: ClipLedger(store: store));
      handler.start();

      incoming.add(broadcastEnvelope(
          textPayload('fresh text', dedupHash: 'replay-new')));
      await handlerIdle();

      expect(clipboard.writes, ['fresh text']);
      expect(handler.lastResult, BroadcastResult.writtenToClipboard);
      handler.stop();
    });

    test(
        '§2.6: a replay carrying the wire hint matches a receipt stored '
        'under the content-hash fallback', () async {
      final contentHash = await hasher.hashBytes(utf8.encode('seed text'));
      final store = _SeedableStore()..landed.add(contentHash);
      final handler = buildHandler(ledger: ClipLedger(store: store));
      handler.start();

      // The hub's canonical hash differs from the content sha256, but the
      // text is identical — the content-hash fallback must catch it.
      incoming.add(broadcastEnvelope(
          textPayload('seed text', dedupHash: 'hub-canonical-hash')));
      await handlerIdle();

      expect(clipboard.writes, isEmpty);
      expect(handler.lastResult, BroadcastResult.skipped);
      handler.stop();
    });

    // 2026-12 用户报告「本地存在 001,远端重新发送 001,左侧看不到」: 已落库
    // 内容也可能是对端的实时重发(payload.clientTs 比已落库行新)—— 那是
    // 一条新消息,必须重新落地(写剪贴板 + 抬行喂页面)。掉线补推的原样
    // 重放(clientTs 与行相同)仍保持静默,否则重连回放会刷屏。
    test(
        '2026-12: a LIVE re-send of already-landed content (fresh clientTs) '
        're-lands instead of vanishing', () async {
      final contentHash = await hasher.hashBytes(utf8.encode('001 content'));
      final store = _SeedableStore()
        ..landed.add(contentHash)
        ..clientTsByHash[contentHash] = 1000;
      final ledger = ClipLedger(store: store);
      final landedRows = <ClipLanded>[];
      final sub = ledger.stream.listen(landedRows.add);
      final handler = buildHandler(ledger: ledger);
      handler.start();

      incoming.add(broadcastEnvelope(textPayload('001 content',
          dedupHash: 'hub-canonical-hash', clientTs: 9999)));
      await handlerIdle();

      expect(clipboard.writes, ['001 content'],
          reason: '远端实时重发是新消息 —— 静默就是「左侧看不到」');
      expect(handler.lastResult, BroadcastResult.writtenToClipboard);
      expect(store.clientTsByHash[contentHash], 9999,
          reason: '落地必须抬行(client_ts = 重发时间),聊天才会把它排到最前');
      expect(landedRows, isNotEmpty, reason: '喂活开放面');
      await sub.cancel();
      handler.stop();
    });

    // ------------------------------------------------------------------
    // Edge cases: non-BROADCAST messages, empty, lifecycle
    // ------------------------------------------------------------------

    test('non-BROADCAST_CLIP messages are ignored', () async {
      final handler = buildHandler();
      handler.start();

      // Send a PING — should be ignored entirely.
      incoming.add(MessageEnvelope(
        proto: 'v1',
        type: MessageType.ping,
        msgId: 'ping-1',
        ts: DateTime.now().millisecondsSinceEpoch,
        payload: const PingPongPayload(),
      ));
      await handlerIdle();

      expect(clipboard.writes, isEmpty);
      expect(notification.fileCalls, isEmpty);
      handler.stop();
    });

    test('empty text body is ignored (no clipboard write)', () async {
      final handler = buildHandler();
      handler.start();

      final payload = BroadcastClipPayload(
        type: ClipType.text,
        body: const ClipBody(text: ''),
        sourceDevice: 'other',
        sourceApp: 'test',
        clientTs: DateTime.now().millisecondsSinceEpoch,
        serverTs: DateTime.now().millisecondsSinceEpoch,
        recordId: 'rec-empty',
      );
      incoming.add(broadcastEnvelope(payload));
      await handlerIdle();

      expect(clipboard.writes, isEmpty);
      expect(handler.lastResult, BroadcastResult.ignored);
      handler.stop();
    });

    test('null text body is ignored', () async {
      final handler = buildHandler();
      handler.start();

      final payload = BroadcastClipPayload(
        type: ClipType.text,
        body: const ClipBody(),
        sourceDevice: 'other',
        sourceApp: 'test',
        clientTs: DateTime.now().millisecondsSinceEpoch,
        serverTs: DateTime.now().millisecondsSinceEpoch,
        recordId: 'rec-null',
      );
      incoming.add(broadcastEnvelope(payload));
      await handlerIdle();

      expect(clipboard.writes, isEmpty);
      expect(handler.lastResult, BroadcastResult.ignored);
      handler.stop();
    });

    test('start() is idempotent', () async {
      final handler = buildHandler();
      handler.start();
      handler.start();

      incoming.add(broadcastEnvelope(textPayload('idempotent')));
      await handlerIdle();

      expect(clipboard.writes, hasLength(1));
      handler.stop();
    });

    test('stop() cancels the subscription', () async {
      final handler = buildHandler();
      handler.start();
      expect(handler.isRunning, isTrue);

      handler.stop();
      expect(handler.isRunning, isFalse);

      incoming.add(broadcastEnvelope(textPayload('after stop')));
      await handlerIdle();

      expect(clipboard.writes, isEmpty);
    });

    test(
        'handleBroadcast marks seen so the clipboard watcher does not re-push',
        () async {
      final handler = buildHandler();
      handler.start();

      const hash = 'marktest';
      incoming.add(broadcastEnvelope(textPayload('mark me', dedupHash: hash)));
      await handlerIdle();

      // The hash should now be in the dedup guard so the clipboard watcher
      // seeing the same content will skip the push (breaks the loop).
      expect(dedupGuard.shouldSkip(hash), isTrue);
      handler.stop();
    });

    test('dedupHash falls back to computed sha256 when payload omits it',
        () async {
      final handler = buildHandler();
      handler.start();

      // No dedupHash on the payload — handler computes sha256(text).
      incoming.add(broadcastEnvelope(textPayload('compute me')));
      await handlerIdle();

      final expectedHash = await hasher.hashBytes(utf8.encode('compute me'));
      // The computed hash should be marked seen.
      expect(dedupGuard.shouldSkip(expectedHash), isTrue);
      handler.stop();
    });

    test(
        'onToast callback is fired for text broadcasts when provided',
        () async {
      final toasts = <String>[];
      final handler = buildHandler(onToast: toasts.add);
      handler.start();

      incoming.add(broadcastEnvelope(textPayload('toast me')));
      await handlerIdle();

      expect(toasts, isNotEmpty);
      handler.stop();
    });
  });
}

// ----------------------------------------------------------------------
// Test helpers
// ----------------------------------------------------------------------

/// Pumps the event loop enough times for the handler's async pipeline to
/// settle.
Future<void> handlerIdle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Fake [ClipboardInterface] that records writeText calls.
class FakeClipboard implements ClipboardInterface {
  final List<String> writes = [];
  final StreamController<int> _controller = StreamController<int>.broadcast();

  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();

  @override
  void writeText(String text) => writes.add(text);

  @override
  Stream<int> get changeCount => _controller.stream;
}

/// In-memory [LocalStore] with a pre-seedable landed set (RecentLookupStore).
class _SeedableStore implements LocalStore, RecentLookupStore, RecentTouchStore {
  final landed = <String>{};

  /// client_ts per landed hash — the live-re-send discriminator reads it.
  final clientTsByHash = <String, int>{};

  @override
  Future<int?> getCursor() async => null;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async => const [];

  @override
  Future<void> upsert(RecentItem record) async {
    landed.add(record.dedupHash);
    clientTsByHash[record.dedupHash] = record.clientTs;
  }

  @override
  Future<void> delete(String dedupHash) async => landed.remove(dedupHash);

  @override
  Future<void> close() async {}

  @override
  Future<bool> hasRecent(String dedupHash) async => landed.contains(dedupHash);

  @override
  Future<RecentItem?> touchRecent(String dedupHash, int clientTs) async {
    clientTsByHash[dedupHash] = clientTs;
    return null;
  }

  @override
  Future<int?> recentClientTs(String dedupHash) async =>
      clientTsByHash[dedupHash];
}

/// A single notification invocation record.
class NotificationCall {
  const NotificationCall({
    required this.title,
    required this.body,
    this.storageKey,
  });

  final String title;
  final String body;
  final String? storageKey;
}

/// Fake [NotificationInterface] that records all notifyFile calls.
class FakeNotification implements NotificationInterface {
  final List<NotificationCall> fileCalls = [];

  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    fileCalls.add(NotificationCall(
      title: title,
      body: body,
      storageKey: storageKey,
    ));
  }

  @override
  Future<void> cancelAll() async {
    // No-op in tests; records remain for assertion.
  }
}
