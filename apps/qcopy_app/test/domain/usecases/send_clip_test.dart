// T-29 send-pipeline tests (AC-T29-2 / AC-T29-4 / AC-T29-5).
//
// Seam under test: the public ClipSendService surface
// (sendText / sendImageBytes / sendFile / progress). The pipeline is exercised
// end-to-end through REAL kernel pieces (Sha256Hasher, DedupGuard, FileRouter,
// FileUploader) — only the outermost collaborators are faked:
//   * push: a fake standing in for MobileSyncSession.push (offline → enqueue
//     + PushClipException('OFFLINE'), mirroring the session contract), and
//   * http: a fake FileHttpTransfer standing in for the REST upload endpoint.
//
// Share-entry orchestration (feedback, retry wiring) lives in
// services/share_entry_service_test.dart; the receiver mapping in
// data/platform/share_receiver_impl_test.dart.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/outbound_content_cache.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Steps the fake wall clock by [ms] between sends (dedup-window tests).
class _FakeClock {
  _FakeClock(this._now);

  DateTime _now;

  void advanceMs(int ms) => _now = _now.add(Duration(milliseconds: ms));

  DateTime now() => _now;
}

/// Fake of MobileSyncSession.push semantics (T-28 contract):
/// * offline → payload parked in [queue] + PushClipException('OFFLINE');
/// * [rejectWith] set → business rejection thrown WITHOUT queueing;
/// * otherwise an accepted ACK.
class _FakeSessionPush {
  final List<PushClipPayload> pushed = <PushClipPayload>[];
  final List<PushClipPayload> queue = <PushClipPayload>[];

  /// Business error code the next push rejects with (null = accept).
  String? rejectWith;

  /// When true every push takes the offline-queue path.
  bool offline = false;

  /// Invoked at the very start of every push (ordering assertions).
  void Function()? onPush;

  int _serverTs = 1000;

  Future<PushClipResult> call(PushClipPayload payload) async {
    onPush?.call();
    pushed.add(payload);
    if (offline) {
      queue.add(payload);
      throw const PushClipException(code: 'OFFLINE');
    }
    final reject = rejectWith;
    if (reject != null) {
      rejectWith = null;
      throw PushClipException(code: reject);
    }
    return PushClipResult(
      accepted: true,
      duplicate: false,
      serverTs: ++_serverTs,
      storageKey: payload.body.storageKey,
    );
  }
}

/// Fake REST upload endpoint: records uploads, returns sequential keys.
class _FakeHttp implements FileHttpTransfer {
  final List<Uri> endpoints = [];
  final List<List<int>> uploadedBodies = [];
  int calls = 0;

  /// When set, invoked with the upload's progress callback before the canned
  /// response resolves (simulates dio ticking per chunk).
  void Function(void Function(int sent, int total) report)? onUpload;

  @override
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
    void Function(int sent, int total)? onSendProgress,
  }) async {
    calls++;
    endpoints.add(endpoint);
    uploadedBodies.add(bytes);
    onUpload?.call(onSendProgress ?? (_, __) {});
    return FileUploadResponse(
      storageKey: 'key-$calls',
      size: bytes.length,
    );
  }

  @override
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    required int? end,
    required Map<String, String> headers,
  }) async => throw UnimplementedError();
}

class _FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => 'sig';

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

ClipSendService _buildService(
  _FakeSessionPush push, {
  required _FakeHttp http,
  _FakeClock? clock,
  int maxBytes = 50 * 1024 * 1024,
  List<int>? fileBytes,
  OutboundContentCache? contentCache,
}) {
  final uploader = FileUploader(
    baseRestUri: Uri.parse('https://hub.local:8443'),
    signer: RestSigner(deviceId: 'device-1'),
    keystore: _FakeKeystore(),
    http: http,
  );
  return ClipSendService(
    push: push.call,
    fileRouter: FileRouter(uploader: uploader),
    sourceDevice: 'device-1',
    sourceApp: 'share',
    dedupGuard: DedupGuard(now: (clock ?? _FakeClock(DateTime(2026, 1, 1))).now),
    maxBytes: maxBytes,
    contentCache: contentCache,
    readFileBytes: fileBytes == null ? (_) async => throw UnimplementedError() : (_) async => fileBytes,
    fileSizeOf: fileBytes == null ? (_) async => throw UnimplementedError() : (_) async => fileBytes.length,
  );
}

/// Records cache writes into a shared trace list (persist-before-send order).
class _RecordingCache implements OutboundContentCache {
  _RecordingCache(this.trace);

  final List<String> trace;
  final Map<String, List<int>> written = {};

  @override
  Future<void> write(String dedupHash, List<int> bytes) async {
    trace.add('cache');
    written[dedupHash] = bytes;
  }
}

SendStage? _lastStage(List<SendProgress> events) =>
    events.isEmpty ? null : events.last.stage;

void main() {
  group('AC-T29-2 ClipSendService.sendText', () {
    test('pushes a text payload whose dedup_hash is sha256(utf8(text))', () async {
      final push = _FakeSessionPush();
      final service = _buildService(push, http: _FakeHttp());

      final result = await service.sendText('hello qcopy');

      expect(result.status, SendStatus.sent);
      expect(push.pushed, hasLength(1));
      final payload = push.pushed.single;
      expect(payload.type, ClipType.text);
      expect(payload.body.text, 'hello qcopy');
      expect(payload.sourceDevice, 'device-1');
      expect(payload.sourceApp, 'share');
      expect(
        payload.dedupHash,
        await const Sha256Hasher().hashBytes('hello qcopy'.codeUnits),
        reason: 'text dedup_hash must be sha256 of the UTF-8 bytes',
      );
      expect(result.serverTs, 1001);
    });

    test('rejects empty text with ArgumentError (input validation)', () async {
      final push = _FakeSessionPush();
      final service = _buildService(push, http: _FakeHttp());

      await expectLater(service.sendText(''), throwsArgumentError);
      expect(push.pushed, isEmpty);
    });

    test('suppresses an identical re-send inside the 10s dedup window', () async {
      final push = _FakeSessionPush();
      final clock = _FakeClock(DateTime(2026, 1, 1));
      final service = _buildService(push, http: _FakeHttp(), clock: clock);

      await service.sendText('same content');
      final second = await service.sendText('same content');

      expect(second.status, SendStatus.deduped);
      expect(push.pushed, hasLength(1), reason: 'deduped send must not reach the hub');
      expect(second.dedupHash, isNotNull);
    });

    test('re-sends identical content after the 10s window expires', () async {
      final push = _FakeSessionPush();
      final clock = _FakeClock(DateTime(2026, 1, 1));
      final service = _buildService(push, http: _FakeHttp(), clock: clock);

      await service.sendText('loop guard');
      clock.advanceMs(10 * 1000); // window is half-open: at exactly 10s it expired
      final second = await service.sendText('loop guard');

      expect(second.status, SendStatus.sent);
      expect(push.pushed, hasLength(2));
    });
  });

  group('AC-T29-2 ClipSendService 512KB shunt', () {
    test('a file at exactly the 512KB threshold is inlined as file_small', () async {
      final push = _FakeSessionPush();
      final http = _FakeHttp();
      final bytes = List<int>.generate(kFileSmallInlineThreshold, (i) => i & 0xff);
      final service = _buildService(push, http: http, fileBytes: bytes);

      final result = await service.sendFile(
        const PickedFile(path: '/tmp/report.zip', name: 'report.zip'),
      );

      expect(result.status, SendStatus.sent);
      final payload = push.pushed.single;
      expect(payload.type, ClipType.fileSmall);
      expect(payload.body.dataB64, isNotNull, reason: '≤512KB must be inline base64');
      expect(payload.body.storageKey, isNull);
      expect(http.calls, 0, reason: 'inline path must not hit the REST endpoint');
    });

    test('a file one byte over the threshold uploads and sends file_large', () async {
      final push = _FakeSessionPush();
      final http = _FakeHttp();
      final bytes = List<int>.generate(kFileSmallInlineThreshold + 1, (i) => i & 0xff);
      final service = _buildService(push, http: http, fileBytes: bytes);

      final result = await service.sendFile(
        const PickedFile(path: '/tmp/big.zip', name: 'big.zip'),
      );

      expect(result.status, SendStatus.sent);
      expect(http.calls, 1, reason: '>512KB must upload first');
      expect(http.uploadedBodies.single, bytes);
      final payload = push.pushed.single;
      expect(payload.type, ClipType.fileLarge);
      expect(payload.body.storageKey, 'key-1');
      expect(payload.body.dataB64, isNull);
    });

    test('image bytes are routed through the same shunt with image naming', () async {
      final push = _FakeSessionPush();
      final http = _FakeHttp();
      final service = _buildService(push, http: http);
      final pngBytes = List<int>.generate(64 * 1024, (i) => i & 0xff);

      final result = await service.sendImageBytes(pngBytes);

      expect(result.status, SendStatus.sent);
      final payload = push.pushed.single;
      expect(payload.type, ClipType.fileSmall);
      expect(payload.body.mime, 'image/png');
      expect(payload.body.filename, isNotNull);
      expect(payload.body.dataB64, isNotNull);
      expect(
        payload.dedupHash,
        await const Sha256Hasher().hashBytes(pngBytes),
      );
    });

    test('sendImageBytes rejects empty byte lists (input validation)', () async {
      final service = _buildService(_FakeSessionPush(), http: _FakeHttp());

      await expectLater(service.sendImageBytes(const <int>[]), throwsArgumentError);
    });

    test('oversized content beyond maxBytes fails without pushing or reading', () async {
      final push = _FakeSessionPush();
      final http = _FakeHttp();
      var readCalled = false;
      final uploader = FileUploader(
        baseRestUri: Uri.parse('https://hub.local:8443'),
        signer: RestSigner(deviceId: 'device-1'),
        keystore: _FakeKeystore(),
        http: http,
      );
      final service = ClipSendService(
        push: push.call,
        fileRouter: FileRouter(uploader: uploader),
        sourceDevice: 'device-1',
        maxBytes: 1024,
        readFileBytes: (_) async {
          readCalled = true;
          return List<int>.filled(2048, 7);
        },
        fileSizeOf: (_) async => 2048,
      );

      final result = await service.sendFile(
        const PickedFile(path: '/tmp/huge.bin', name: 'huge.bin'),
      );

      expect(result.status, SendStatus.failed);
      expect(result.code, 'OVERSIZED');
      expect(push.pushed, isEmpty);
      expect(readCalled, isFalse, reason: 'size guard must fire before bytes are read');
    });
  });

  group('AC-T29-2 offline and hub rejection paths', () {
    test('offline push parks the payload in the session queue (queuedOffline)', () async {
      final push = _FakeSessionPush()..offline = true;
      final service = _buildService(push, http: _FakeHttp());

      final result = await service.sendText('offline text');

      expect(result.status, SendStatus.queuedOffline);
      expect(result.code, 'OFFLINE');
      expect(push.queue, hasLength(1), reason: 'session queue holds the payload for drain');
      expect(push.queue.single.body.text, 'offline text');
    });

    test('STREAM_CLOSED (transport died mid-await) is also the queued path', () async {
      final push = _FakeSessionPush()..rejectWith = 'STREAM_CLOSED';
      final service = _buildService(push, http: _FakeHttp());

      final result = await service.sendText('dying stream');

      expect(result.status, SendStatus.queuedOffline);
    });

    test('hub business rejection fails the send and does NOT queue', () async {
      final push = _FakeSessionPush()..rejectWith = 'QUOTA_EXCEEDED';
      final service = _buildService(push, http: _FakeHttp());

      final result = await service.sendText('too much');

      expect(result.status, SendStatus.failed);
      expect(result.code, 'QUOTA_EXCEEDED');
      expect(push.queue, isEmpty, reason: 'retrying a poisoned payload would loop');
    });

    test('a DUP_PUSH ack maps to the duplicate status (not an error)', () async {
      final push = _FakeSessionPush();
      // Duplicates come back as results (not exceptions), so script the push
      // answer via a thin wrapper answering one DUP_PUSH-shaped ACK.
      final uploader = FileUploader(
        baseRestUri: Uri.parse('https://hub.local:8443'),
        signer: RestSigner(deviceId: 'device-1'),
        keystore: _FakeKeystore(),
        http: _FakeHttp(),
      );
      final service = ClipSendService(
        push: _DupAnsweringPush(push).call,
        fileRouter: FileRouter(uploader: uploader),
        sourceDevice: 'device-1',
        dedupGuard: DedupGuard(now: () => DateTime(2026, 1, 1)),
        readFileBytes: (_) async => throw UnimplementedError(),
      );

      final result = await service.sendText('dup me');

      expect(result.status, SendStatus.duplicate);
    });
  });

  group('AC-T29-4 failed sends stay retryable', () {
    test('re-sending after a hub rejection succeeds on the second attempt', () async {
      final push = _FakeSessionPush()..rejectWith = 'SCHEMA_INVALID';
      final service = _buildService(push, http: _FakeHttp());

      final first = await service.sendText('retry me');
      expect(first.status, SendStatus.failed);

      // The failure must not arm the dedup window, otherwise the user's retry
      // would be silently swallowed.
      final second = await service.sendText('retry me');
      expect(second.status, SendStatus.sent);
      expect(push.pushed, hasLength(2));
    });
  });

  group('AC-T29-5 share-to-push latency (text, no blocking path)', () {
    test('sendText completes in well under 1s with an instant fake hub', () async {
      final push = _FakeSessionPush();
      final service = _buildService(push, http: _FakeHttp());
      final watch = Stopwatch()..start();

      final result = await service.sendText('fast path');

      watch.stop();
      expect(result.status, SendStatus.sent);
      expect(
        watch.elapsed,
        lessThan(const Duration(seconds: 1)),
        reason: 'PRD §5: share menu → PUSH complete < 1s (text)',
      );
    });
  });

  group('persist-before-send content cache', () {
    test('image bytes are cached before the push reaches the session',
        () async {
      final trace = <String>[];
      final push = _FakeSessionPush()..onPush = () => trace.add('push');
      final cache = _RecordingCache(trace);
      final service = _buildService(
        push,
        http: _FakeHttp(),
        contentCache: cache,
      );

      await service.sendImageBytes(const [1, 2, 3, 4], filename: 'shot.png');

      expect(trace, ['cache', 'push']);
      expect(cache.written.values.single, [1, 2, 3, 4]);
    });

    test('a failed push still leaves the image cached (retryable picture)',
        () async {
      final push = _FakeSessionPush()..rejectWith = 'QUOTA_EXCEEDED';
      final cache = _RecordingCache(<String>[]);
      final service = _buildService(
        push,
        http: _FakeHttp(),
        contentCache: cache,
      );

      final result = await service.sendImageBytes(const [7, 7]);

      expect(result.status, SendStatus.failed);
      expect(cache.written, hasLength(1));
    });

    test('non-image files are not cached (nothing to preview)', () async {
      final cache = _RecordingCache(<String>[]);
      final service = _buildService(
        _FakeSessionPush(),
        http: _FakeHttp(),
        contentCache: cache,
        fileBytes: List<int>.filled(1024, 5),
      );

      await service.sendFile(const PickedFile(path: '/tmp/a.zip', name: 'a.zip'));

      expect(cache.written, isEmpty);
    });
  });

  group('progress stream', () {
    test('text sends emit hashing → pushing stages', () async {
      final push = _FakeSessionPush();
      final service = _buildService(push, http: _FakeHttp());
      final events = <SendProgress>[];
      final sub = service.progress.listen(events.add);

      await service.sendText('progress text');
      await sub.cancel();

      expect(events.map((e) => e.stage), containsAllInOrder([SendStage.hashing, SendStage.pushing]));
    });

    test('large-file sends surface the uploading stage before pushing', () async {
      final push = _FakeSessionPush();
      final http = _FakeHttp();
      final bytes = List<int>.generate(kFileSmallInlineThreshold + 10, (i) => i & 0xff);
      final service = _buildService(push, http: http, fileBytes: bytes);
      final events = <SendProgress>[];
      final sub = service.progress.listen(events.add);

      await service.sendFile(const PickedFile(path: '/tmp/v.bin', name: 'v.bin'));
      await sub.cancel();

      expect(
        events.map((e) => e.stage),
        containsAllInOrder([SendStage.hashing, SendStage.uploading, SendStage.pushing]),
      );
      expect(_lastStage(events), SendStage.pushing);
    });

    test('large-file uploads carry real (sent/total) progress fractions',
        () async {
      final push = _FakeSessionPush();
      final http = _FakeHttp();
      final bytes = List<int>.generate(kFileSmallInlineThreshold + 10, (i) => i & 0xff);
      http.onUpload = (report) {
        report(bytes.length ~/ 2, bytes.length);
        report(bytes.length, bytes.length);
      };
      final service = _buildService(push, http: http, fileBytes: bytes);
      final events = <SendProgress>[];
      final sub = service.progress.listen(events.add);

      await service.sendFile(const PickedFile(path: '/tmp/v.bin', name: 'v.bin'));
      // Flush the broadcast stream's async deliveries before unsubscribing.
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      final uploadFractions = [
        for (final e in events)
          if (e.stage == SendStage.uploading && e.fraction != null) e.fraction!,
      ];
      expect(uploadFractions, [0.5, 1.0]);
    });

    test('small inline file sends never enter the uploading stage',
        () async {
      final push = _FakeSessionPush();
      final service = _buildService(
        push,
        http: _FakeHttp(),
        fileBytes: const [1, 2, 3],
      );
      final events = <SendProgress>[];
      final sub = service.progress.listen(events.add);

      await service.sendFile(const PickedFile(path: '/tmp/s.txt', name: 's.txt'));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(events.every((e) => e.stage != SendStage.uploading), isTrue);
    });

    test('upload callbacks collapse to whole-percent ticks (UI freeze guard)',
        () async {
      final push = _FakeSessionPush();
      final http = _FakeHttp();
      final total = kFileSmallInlineThreshold + 1000;
      final bytes = List<int>.generate(total, (i) => i & 0xff);
      http.onUpload = (report) {
        // dio pumps a callback per chunk; several land inside the same whole
        // percent. Only the crossings may reach the UI, or every chunk would
        // rebuild the page (the send-freeze regression).
        report(total ~/ 2, total);
        report(total ~/ 2 + 10, total);
        report(total, total);
      };
      final service = _buildService(push, http: http, fileBytes: bytes);
      final events = <SendProgress>[];
      final sub = service.progress.listen(events.add);

      await service.sendFile(const PickedFile(path: '/tmp/v.bin', name: 'v.bin'));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      final uploadFractions = [
        for (final e in events)
          if (e.stage == SendStage.uploading && e.fraction != null) e.fraction!,
      ];
      // 3 callbacks → 2 ticks (50% twice, then 100%).
      expect(uploadFractions, [0.5, 1.0]);
    });
  });
}

/// Push double answering the next call with a DUP_PUSH-shaped result.
class _DupAnsweringPush {
  _DupAnsweringPush(this._inner);

  final _FakeSessionPush _inner;

  Future<PushClipResult> call(PushClipPayload payload) async {
    _inner.pushed.add(payload);
    return const PushClipResult(
      accepted: false,
      duplicate: true,
      serverTs: 42,
      code: kDupPushCode,
    );
  }
}
