// T-29 (AC-T29-3 / AC-T29-4): share-entry orchestration tests.
//
// Seam under test: ShareEntryService — the coordinator wiring ShareReceiver →
// ClipSendService → ShareProgressFeedback with the PM decision-① split
// (foreground shares → SnackBar feedback, cold-start shares → notification
// feedback). The receiver/feedback sides are fakes at the domain seams; the
// sender is a REAL ClipSendService over a fake session push, so the
// orchestration is exercised against the actual pipeline.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/seams/share_progress_feedback.dart';
import 'package:qcopy_app/domain/seams/share_receiver.dart';
import 'package:qcopy_app/services/share_entry_service.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Scripted share source standing in for ShareReceiver.
class _FakeReceiver implements ShareReceiver {
  // Sync delivery so a share emitted before `await service.idle` is already
  // counted as in-flight (mirrors the plugin's hot event stream).
  final StreamController<SharedContent> _controller =
      StreamController<SharedContent>.broadcast(sync: true);

  List<SharedContent> coldStartItems = <SharedContent>[];
  int coldStartCalls = 0;

  void emit(SharedContent content) => _controller.add(content);

  @override
  Stream<SharedContent> get shared => _controller.stream;

  @override
  Future<List<SharedContent>> consumeColdStart() async {
    coldStartCalls++;
    return coldStartItems;
  }

  Future<void> dispose() => _controller.close();
}

/// Recording feedback double.
class _RecordingFeedback implements ShareProgressFeedback {
  final List<(String, double?)> progressCalls = [];
  final List<String> completions = [];
  final List<(String, VoidCallback)> failures = [];

  /// When > 0, feedback calls throw (interruption scenario), decrementing.
  int throwNext = 0;

  void _maybeThrow() {
    if (throwNext > 0) {
      throwNext--;
      throw StateError('feedback surface broken');
    }
  }

  @override
  void showProgress(String title, double? fraction) {
    _maybeThrow();
    progressCalls.add((title, fraction));
  }

  @override
  void complete(String summary) {
    _maybeThrow();
    completions.add(summary);
  }

  @override
  void fail(String reason, {required VoidCallback onRetry}) {
    _maybeThrow();
    failures.add((reason, onRetry));
  }
}

const _labels = ShareFeedbackLabels(
  sending: 'SENDING',
  sent: 'SENT',
  duplicate: 'DUP',
  queued: 'QUEUED',
  deduped: 'UNCHANGED',
  failed: 'FAILED',
  syncedItems: _syncedItemsLabel,
  retryLabel: 'RETRY',
);

String _syncedItemsLabel(int count) => 'SYNCED $count';

/// Session-push fake (same semantics as send_clip_test).
class _FakePush {
  final pushed = <PushClipPayload>[];
  String? rejectCode;

  /// 1-based push call number that rejects with [rejectCode] (0 = never).
  int rejectOnCall = 0;
  bool offline = false;

  Future<PushClipResult> call(PushClipPayload payload) async {
    pushed.add(payload);
    if (offline) {
      throw const PushClipException(code: 'OFFLINE');
    }
    final reject = rejectCode;
    if (reject != null && pushed.length == rejectOnCall) {
      rejectCode = null;
      throw PushClipException(code: reject);
    }
    return PushClipResult(
      accepted: true,
      duplicate: false,
      serverTs: 7,
      storageKey: payload.body.storageKey,
    );
  }
}

ShareEntryService _buildService(
  _FakePush push, {
  required _RecordingFeedback foreground,
  required _RecordingFeedback coldStart,
  _FakeReceiver? receiver,
}) {
  final sender = ClipSendService(
    push: push.call,
    fileRouter: FileRouter(
      uploader: FileUploader(
        baseRestUri: Uri.parse('https://hub.local:8443'),
        signer: RestSigner(deviceId: 'd1'),
        keystore: _FakeKeystore(),
        http: _NoopHttp(),
      ),
    ),
    sourceDevice: 'd1',
    // Distinct content per path so batch items stay distinguishable for the
    // dedup guard (identical bytes would make later items "deduped").
    readFileBytes: (path) async => utf8.encode(path),
    fileSizeOf: (path) async => path.length,
  );
  return ShareEntryService(
    receiver: receiver ?? _FakeReceiver(),
    sender: sender,
    labels: _labels,
    foregroundFeedback: foreground,
    coldStartFeedback: coldStart,
  );
}

class _FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => 'sig';

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

class _NoopHttp implements FileHttpTransfer {
  @override
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
    void Function(int sent, int total)? onSendProgress,
  }) async =>
      FileUploadResponse(storageKey: 'k', size: bytes.length);

  @override
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    required int? end,
    required Map<String, String> headers,
  }) async =>
      throw UnimplementedError();
}

void main() {
  group('AC-T29-3 foreground shares', () {
    test('text share: progress is shown before the sent completion', () async {
      final push = _FakePush();
      final foreground = _RecordingFeedback();
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedText('foreground note'));
      await service.idle;
      await service.stop();

      expect(push.pushed.single.body.text, 'foreground note');
      expect(foreground.progressCalls, isNotEmpty);
      expect(foreground.completions, [_labels.sent]);
    });

    test('image share routes the bytes through the pipeline', () async {
      final push = _FakePush();
      final foreground = _RecordingFeedback();
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedImage(uri: '/cache/x.png', bytes: [1, 2, 3]));
      await service.idle;
      await service.stop();

      expect(push.pushed.single.type, ClipType.fileSmall);
      expect(foreground.completions, [_labels.sent]);
    });

    test('empty share intents are dropped without feedback or send', () async {
      final push = _FakePush();
      final foreground = _RecordingFeedback();
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedText('   '));
      await service.idle;
      await service.stop();

      expect(push.pushed, isEmpty);
      expect(foreground.progressCalls, isEmpty);
      expect(foreground.completions, isEmpty);
    });

    test('offline send completes with the queued summary (session queue path)', () async {
      final push = _FakePush()..offline = true;
      final foreground = _RecordingFeedback();
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedText('offline share'));
      await service.idle;
      await service.stop();

      expect(foreground.completions, [_labels.queued]);
      expect(foreground.failures, isEmpty);
    });

    test('a broken feedback surface never breaks the send (interruption)', () async {
      final push = _FakePush();
      final foreground = _RecordingFeedback()..throwNext = 1;
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedText('resilient'));
      await service.idle;
      await service.stop();

      expect(push.pushed, hasLength(1), reason: 'feedback errors must be isolated');
      expect(foreground.completions, [_labels.sent]);
    });

    test('a multi-file share completes with the item-count summary', () async {
      final push = _FakePush();
      final foreground = _RecordingFeedback();
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedFiles([
        SharedFileRef(uri: '/cache/a.bin', name: 'a.bin'),
        SharedFileRef(uri: '/cache/b.bin', name: 'b.bin'),
      ]));
      await service.idle;
      await service.stop();

      expect(push.pushed, hasLength(2));
      expect(foreground.completions, [_labels.syncedItems(2)]);
    });

    test(
        'shared image from an extension-less Android URI gets its real '
        'extension and MIME from magic bytes', () async {
      final push = _FakePush();
      final foreground = _RecordingFeedback();
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedImage(
        uri: '/cache/1000012345',
        bytes: [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46],
      ));
      await service.idle;
      await service.stop();

      expect(push.pushed, hasLength(1));
      expect(push.pushed.single.body.filename, '1000012345.jpg');
      expect(push.pushed.single.body.mime, 'image/jpeg');
    });
  });

  group('AC-T29-3 cold-start shares', () {
    test('cold-start payload is handled through the cold-start feedback', () async {
      final push = _FakePush();
      final coldStart = _RecordingFeedback();
      final receiver = _FakeReceiver()
        ..coldStartItems = [const SharedText('cold boot')];
      final service = _buildService(
        push,
        foreground: _RecordingFeedback(),
        coldStart: coldStart,
        receiver: receiver,
      );

      await service.handleColdStart();

      expect(receiver.coldStartCalls, 1);
      expect(push.pushed.single.body.text, 'cold boot');
      expect(coldStart.completions, [_labels.sent]);
    });

    test('an empty cold-start payload triggers nothing (boundary)', () async {
      final push = _FakePush();
      final coldStart = _RecordingFeedback();
      final service = _buildService(
        push,
        foreground: _RecordingFeedback(),
        coldStart: coldStart,
      );

      await service.handleColdStart();

      expect(push.pushed, isEmpty);
      expect(coldStart.progressCalls, isEmpty);
    });
  });

  group('AC-T29-4 failures stay retryable', () {
    test('hub rejection fails with a retry action that re-sends successfully', () async {
      final push = _FakePush()
      ..rejectCode = 'QUOTA_EXCEEDED'
      ..rejectOnCall = 1;
      final foreground = _RecordingFeedback();
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedText('will fail first'));
      await service.idle;

      expect(foreground.failures, hasLength(1));
      final (reason, retry) = foreground.failures.single;
      expect(reason, contains(_labels.failed));
      expect(push.pushed, hasLength(1));

      retry();
      await service.idle;
      await service.stop();

      expect(push.pushed, hasLength(2), reason: 'retry must re-send the content');
      expect(foreground.completions, contains(_labels.sent));
    });

    test('a double retry tap only re-sends once (debounced)', () async {
      final push = _FakePush()
      ..rejectCode = 'SCHEMA_INVALID'
      ..rejectOnCall = 1;
      final foreground = _RecordingFeedback();
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedText('tap tap'));
      await service.idle;
      final (_, retry) = foreground.failures.single;

      retry();
      retry(); // second tap while the first retry is still in flight
      await service.idle;
      await service.stop();

      expect(push.pushed, hasLength(2), reason: 'only the first retry may run');
    });

    test('retrying a multi-file batch skips the items already delivered', () async {
      final push = _FakePush()
        ..rejectCode = 'QUOTA_EXCEEDED'
        ..rejectOnCall = 2; // item a delivers; item b is rejected
      final foreground = _RecordingFeedback();
      final receiver = _FakeReceiver();
      final service = _buildService(
        push,
        foreground: foreground,
        coldStart: _RecordingFeedback(),
        receiver: receiver,
      );
      service.start();

      receiver.emit(const SharedFiles([
        SharedFileRef(uri: '/cache/a.bin', name: 'a.bin'),
        SharedFileRef(uri: '/cache/b.bin', name: 'b.bin'),
      ]));
      await service.idle;
      // Item a succeeded; item b hit the armed rejection.
      expect(push.pushed, hasLength(2));
      expect(foreground.failures, hasLength(1));

      final (_, retry) = foreground.failures.single;
      retry();
      await service.idle;
      await service.stop();

      expect(push.pushed, hasLength(3), reason: 'retry re-sends only the undelivered item');
      expect(
        foreground.completions,
        contains(_labels.syncedItems(2)),
        reason: 'retry batch completes: a deduped + b sent both count as handled',
      );
    });
  });
}
