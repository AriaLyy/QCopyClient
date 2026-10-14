// T-31: AssistantNotifier — list/search/filter/pin/delete/send state logic
// (AC-T31-1/3/4/6). Seams under test (pre-agreed): the AssistantNotifier
// public interface against a fake LocalStore, a recording PinChannel, the
// real ClipSendService over scripted push fakes, and a scripted resync fn.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/outbound_content_cache.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// -- Fakes -------------------------------------------------------------------

class FakeLocalStore implements LocalStore {
  FakeLocalStore([List<RecentItem>? seed]) : items = [...?seed];

  final List<RecentItem> items;
  bool failGetRecent = false;
  int upsertCalls = 0;

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    if (failGetRecent) throw StateError('cache corrupted');
    final sorted = [...items]
      ..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> upsert(RecentItem record) async {
    upsertCalls++;
    items
      ..removeWhere((i) => i.dedupHash == record.dedupHash)
      ..add(record);
  }

  @override
  Future<void> delete(String dedupHash) async {
    items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<void> close() async {}
}

class RecordingPinChannel implements PinChannel {
  RecordingPinChannel({this.failWith});

  final Object? failWith;
  final List<MessageEnvelope> sent = [];

  @override
  Future<void> send(MessageEnvelope envelope) async {
    if (failWith != null) throw failWith!;
    sent.add(envelope);
  }
}

class FakeHttp implements FileHttpTransfer {
  /// When set, [upload] parks on this completer so tests can observe the
  /// indeterminate `uploading` stage deterministically.
  Completer<void>? uploadGate;

  /// When set, invoked with the upload's progress callback (after the gate)
  /// so tests can drive determinate fractions.
  void Function(void Function(int sent, int total) report)? uploadScript;

  @override
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
    void Function(int sent, int total)? onSendProgress,
  }) async {
    // The progress script runs BEFORE the gate: mid-upload observation needs
    // fractions already applied while the upload is still parked.
    final script = uploadScript;
    if (script != null) script.call(onSendProgress ?? (_, __) {});
    final gate = uploadGate;
    if (gate != null) await gate.future;
    return FileUploadResponse(storageKey: 'key-1', size: bytes.length);
  }

  @override
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    required int? end,
    required Map<String, String> headers,
  }) async => throw UnimplementedError();
}

class FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => 'sig';

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

/// Scripted session push: returns queued results or throws the scripted
/// exception (mirrors MobileSyncSession.push classification).
class ScriptedPush {
  final List<PushClipPayload> payloads = [];
  Future<PushClipResult> Function(PushClipPayload payload)? behavior;

  Future<PushClipResult> call(PushClipPayload payload) {
    payloads.add(payload);
    final b = behavior;
    if (b == null) {
      return Future.value(const PushClipResult(
        accepted: true,
        duplicate: false,
        serverTs: 42,
      ));
    }
    return b(payload);
  }
}

ClipSendService _sendService(
  ScriptedPush push, {
  List<int>? fileBytes,
  FakeHttp? http,
  OutboundContentCache? contentCache,
}) {
  return ClipSendService(
    push: push.call,
    fileRouter: FileRouter(
      uploader: FileUploader(
        baseRestUri: Uri.parse('https://hub.local:8443'),
        signer: RestSigner(deviceId: 'device-1'),
        keystore: FakeKeystore(),
        http: http ?? FakeHttp(),
      ),
    ),
    sourceDevice: 'device-1',
    sourceApp: 'assistant',
    dedupGuard: DedupGuard(now: () => DateTime(2026, 1, 1)),
    contentCache: contentCache,
    readFileBytes: fileBytes == null
        ? (_) async => throw UnimplementedError()
        : (_) async => fileBytes,
    fileSizeOf: fileBytes == null
        ? (_) async => throw UnimplementedError()
        : (_) async => fileBytes.length,
  );
}

const textItem = RecentItem(
  dedupHash: 't1',
  type: ClipItemType.text,
  payload: 'Quarterly report notes',
  serverTs: 300,
  clientTs: 290,
  sourceDevice: 'Mac-MBP',
);
const imageItem = RecentItem(
  dedupHash: 'i1',
  type: ClipItemType.image,
  payload: 'img-key-1',
  serverTs: 200,
  clientTs: 190,
  sourceDevice: 'Win-PC',
);
const fileItem = RecentItem(
  dedupHash: 'f1',
  type: ClipItemType.fileLarge,
  payload: 'report.zip',
  serverTs: 100,
  clientTs: 90,
  sourceDevice: 'Mac-MBP',
);
const pinnedItem = RecentItem(
  dedupHash: 'p1',
  type: ClipItemType.text,
  payload: 'password vault',
  serverTs: 50,
  clientTs: 40,
  sourceDevice: 'Win-PC',
  pinned: true,
);

/// Builds a container with every assistant seam overridden.
ProviderContainer _container({
  required FakeLocalStore store,
  RecordingPinChannel? channel,
  ClipSendService? sendService,
  Future<CursorReplayResult> Function()? resync,
  ImagePreviewStore? previews,
}) {
  return ProviderContainer(overrides: [
    syncLocalStoreProvider.overrideWithValue(store),
    pinChannelProvider.overrideWithValue(channel ?? RecordingPinChannel()),
    if (sendService != null)
      clipSendServiceProvider.overrideWithValue(sendService),
    if (resync != null) assistantResyncProvider.overrideWithValue(resync),
    if (previews != null)
      imagePreviewStoreProvider.overrideWithValue(previews),
  ]);
}

Future<AssistantState> _loaded(ProviderContainer c) =>
    c.read(assistantNotifierProvider.future);

void main() {
  group('AC-T31-1 AssistantNotifier data states', () {
    test('build loads the cached items in LWW order', () async {
      final store = FakeLocalStore(const [textItem, imageItem, fileItem]);
      final container = _container(store: store);
      addTearDown(container.dispose);

      final state = await _loaded(container);

      expect(state.items.map((i) => i.dedupHash), ['t1', 'i1', 'f1']);
      expect(state.filter, AssistantFilter.all);
      expect(state.activeQuery, isEmpty);
    });

    test('a store read failure surfaces as the error state', () async {
      final store = FakeLocalStore(const [])..failGetRecent = true;
      final container = _container(store: store);
      addTearDown(container.dispose);

      await expectLater(
        container.read(assistantNotifierProvider.future),
        throwsStateError,
      );
      expect(container.read(assistantNotifierProvider).hasError, isTrue);
    });

    test('reload after a transient failure recovers (error retry path)',
        () async {
      final store = FakeLocalStore(const [textItem]);
      final container = _container(store: store);
      addTearDown(container.dispose);

      await _loaded(container);
      store.failGetRecent = true;
      await container.read(assistantNotifierProvider.notifier).reload();
      expect(container.read(assistantNotifierProvider).hasError, isTrue);

      store.failGetRecent = false;
      await container.read(assistantNotifierProvider.notifier).reload();
      final state = await _loaded(container);
      expect(state.items, hasLength(1));
    });
  });

  group('AC-T31-3 AssistantNotifier send pipeline', () {
    test('sendText succeeds: entry appears in-flight then clears', () async {
      final push = ScriptedPush();
      final gate = Completer<void>();
      push.behavior = (p) async {
        await gate.future;
        return const PushClipResult(
            accepted: true, duplicate: false, serverTs: 7);
      };
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(push),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      final future =
          container.read(assistantNotifierProvider.notifier).sendText('hi');
      // In-flight: the sending section carries the entry.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      var state = container.read(assistantNotifierProvider).value!;
      expect(state.sending, hasLength(1));
      expect(state.sending.single.label, 'hi');
      expect(state.sending.single.status, SendEntryStatus.active);

      gate.complete();
      final result = await future;
      expect(result.status, SendStatus.sent);
      state = container.read(assistantNotifierProvider).value!;
      expect(state.sending, isEmpty);
      expect(push.payloads.single.body.text, 'hi');
    });

    test('sendText failure keeps a retryable entry; retry clears it',
        () async {
      final push = ScriptedPush()
        ..behavior =
            (p) => throw const PushClipException(code: 'QUOTA_EXCEEDED');
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(push),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      final notifier = container.read(assistantNotifierProvider.notifier);
      final result = await notifier.sendText('boom');
      expect(result.status, SendStatus.failed);
      expect(result.code, 'QUOTA_EXCEEDED');

      var state = container.read(assistantNotifierProvider).value!;
      expect(state.sending.single.status, SendEntryStatus.failed);
      expect(state.sending.single.errorCode, 'QUOTA_EXCEEDED');

      push.behavior = null; // retry succeeds
      await notifier.retrySend(state.sending.single.id);
      state = container.read(assistantNotifierProvider).value!;
      expect(state.sending, isEmpty);
    });

    test('sendText offline parks the entry in the queue state', () async {
      final push = ScriptedPush()
        ..behavior = (p) => throw const PushClipException(code: 'OFFLINE');
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(push),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      final result =
          await container.read(assistantNotifierProvider.notifier).sendText('x');
      expect(result.status, SendStatus.queuedOffline);
      final state = container.read(assistantNotifierProvider).value!;
      expect(state.sending.single.status, SendEntryStatus.queuedOffline);
    });

    test('sendFiles routes a small file inline and clears the entry',
        () async {
      final push = ScriptedPush();
      final small = List<int>.filled(1024, 7); // ≤512KB → inline
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(push, fileBytes: small),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      final results = await container
          .read(assistantNotifierProvider.notifier)
          .sendFiles(const [
            PickedFile(path: '/tmp/notes.txt', name: 'notes.txt'),
          ]);

      expect(results.single.status, SendStatus.sent);
      expect(push.payloads.single.type, ClipType.fileSmall);
      final state = container.read(assistantNotifierProvider).value!;
      expect(state.sending, isEmpty);
    });

    test('sendFiles on a large file surfaces the uploading progress stage',
        () async {
      final push = ScriptedPush();
      final gate = Completer<void>();
      push.behavior = (p) async {
        await gate.future;
        return const PushClipResult(
            accepted: true, duplicate: false, serverTs: 1);
      };
      final large = List<int>.filled(600 * 1024, 1); // >512KB → upload
      final http = FakeHttp()..uploadGate = Completer<void>();
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(push, fileBytes: large, http: http),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      final notifier = container.read(assistantNotifierProvider.notifier);
      final future = notifier.sendFiles(
          const [PickedFile(path: '/tmp/big.bin', name: 'big.bin')]);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      var state = container.read(assistantNotifierProvider).value!;
      expect(state.sending, hasLength(1));
      expect(state.sending.single.stage, SendStage.uploading);

      http.uploadGate!.complete();
      gate.complete();
      final results = await future;
      expect(results.single.status, SendStatus.sent);
      state = container.read(assistantNotifierProvider).value!;
      expect(state.sending, isEmpty);
    });

    test('an accepted text send mirrors as this device\'s own item', () async {
      final push = ScriptedPush();
      final store = FakeLocalStore(const []);
      final container = _container(
        store: store,
        sendService: _sendService(push),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      await container
          .read(assistantNotifierProvider.notifier)
          .sendText('hello world');

      // BR-M04: the hub never echoes a clip back to its source device, so
      // the stream only shows the send because the notifier mirrored it.
      final state = container.read(assistantNotifierProvider).value!;
      expect(state.items, hasLength(1));
      final echoed = state.items.single;
      expect(echoed.type, ClipItemType.text);
      expect(echoed.payload, 'hello world');
      expect(echoed.sourceDevice, 'device-1');
      expect(echoed.sourceApp, 'assistant');
      expect(echoed.serverTs, 42);
      expect(echoed.dedupHash, isNotEmpty);
      // Persisted, not just in memory (restart-safe).
      expect(store.items.single.dedupHash, echoed.dedupHash);
      expect(store.items.single.payload, 'hello world');
    });

    test('the mirrored echo is durable: a reload reads it back from cache',
        () async {
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(ScriptedPush()),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      await container.read(assistantNotifierProvider.notifier).sendText('kept');
      await container.read(assistantNotifierProvider.notifier).reload();

      final state = container.read(assistantNotifierProvider).value!;
      expect(state.items.single.payload, 'kept');
    });

    test('an accepted file send mirrors as a file bubble named by filename',
        () async {
      final push = ScriptedPush();
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(push, fileBytes: List<int>.filled(1024, 7)),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      await container.read(assistantNotifierProvider.notifier).sendFiles(const [
        PickedFile(path: '/tmp/notes.txt', name: 'notes.txt'),
      ]);

      final echoed =
          container.read(assistantNotifierProvider).value!.items.single;
      expect(echoed.type, ClipItemType.fileSmall);
      // The bubble is named by filename; the payload itself carries the full
      // metadata the file list and the download size bound need.
      expect(clipDisplayLabel(echoed), 'notes.txt');
      expect(FileMetadata.decodePayload(echoed.payload)!.size, 1024);
      expect(echoed.sourceDevice, 'device-1');
    });

    test('a rejected or offline send does not mirror (no phantom bubble)',
        () async {
      final push = ScriptedPush()
        ..behavior =
            (p) => throw const PushClipException(code: 'QUOTA_EXCEEDED');
      final store = FakeLocalStore(const []);
      final container = _container(
        store: store,
        sendService: _sendService(push),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      await container.read(assistantNotifierProvider.notifier).sendText('nope');

      expect(container.read(assistantNotifierProvider).value!.items, isEmpty);
      expect(store.items, isEmpty);

      push.behavior = (p) => throw const PushClipException(code: 'OFFLINE');
      await container
          .read(assistantNotifierProvider.notifier)
          .sendText('later');

      final state = container.read(assistantNotifierProvider).value!;
      expect(state.items, isEmpty);
      // The rejected send stays as its own retryable row, the offline one as
      // a queued row — neither becomes a phantom bubble.
      expect(state.sending.map((e) => e.status),
          [SendEntryStatus.failed, SendEntryStatus.queuedOffline]);
    });

    test('a deduped re-send keeps one bubble (10s loop guard, BR-T02)',
        () async {
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(ScriptedPush()),
      );
      addTearDown(container.dispose);
      await _loaded(container);
      final notifier = container.read(assistantNotifierProvider.notifier);

      await notifier.sendText('twice');
      final second = await notifier.sendText('twice');

      expect(second.status, SendStatus.deduped);
      expect(
          container.read(assistantNotifierProvider).value!.items, hasLength(1));
    });

    test('upload fractions land on the live sending entry (drop progress)',
        () async {
      final push = ScriptedPush();
      final gate = Completer<void>();
      final large = List<int>.filled(600 * 1024, 1);
      final http = FakeHttp()
        ..uploadGate = gate
        ..uploadScript = (report) {
          report(large.length ~/ 2, large.length);
        };
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(push, fileBytes: large, http: http),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      final future = container
          .read(assistantNotifierProvider.notifier)
          .sendFiles(const [
        PickedFile(path: '/tmp/big.bin', name: 'big.bin', size: 614400),
      ]);

      // Poll (bounded) until the upload callback has landed on the entry —
      // the tick count depends on how many microtasks hashing + routing
      // take, so a fixed pump count is flaky.
      var mid = container.read(assistantNotifierProvider).value!;
      for (var i = 0;
          i < 20 && mid.sending.single.fraction == null;
          i++) {
        await Future<void>.delayed(Duration.zero);
        mid = container.read(assistantNotifierProvider).value!;
      }

      // Mid-upload: the entry carries the determinate fraction and the size
      // the picker reported (the card's "filename · size" line).
      expect(mid.sending.single.stage, SendStage.uploading);
      expect(mid.sending.single.fraction, closeTo(0.5, 0.001));
      expect(mid.sending.single.totalBytes, 614400);

      gate.complete();
      await future;
      expect(container.read(assistantNotifierProvider).value!.sending,
          isEmpty);
    });

    test('a ledger clip (watcher send / received broadcast) lands live',
        () async {
      final store = FakeLocalStore(const []);
      final container = ProviderContainer(overrides: [
        syncLocalStoreProvider.overrideWithValue(store),
        // The ledger reads the loaded-store slot; point it at the same fake
        // so the persist path of record() is exercised too.
        loadedLocalStoreProvider.overrideWith((ref) => store),
      ]);
      addTearDown(container.dispose);
      await _loaded(container);

      // The desktop watcher / broadcast pipelines record through the ledger;
      // the open chat must show the clip without any resync.
      await container.read(clipLedgerProvider).record(const RecentItem(
            dedupHash: 'in1',
            type: ClipItemType.text,
            payload: 'received text',
            serverTs: 900,
            clientTs: 890,
            sourceDevice: 'Mac-MBP',
          ));
      // Flush the feed's delivery microtask.
      await Future<void>.delayed(Duration.zero);

      final state = container.read(assistantNotifierProvider).value!;
      expect(state.items.single.dedupHash, 'in1');
      expect(state.items.single.payload, 'received text');
      // The ledger already persisted the record before emitting it.
      expect(store.items.single.dedupHash, 'in1');
    });

    test('an accepted image send persists its preview for the echo bubble',
        () async {
      final temp = await Directory.systemTemp.createTemp('qcopy_prev_test');
      addTearDown(() => temp.delete(recursive: true));
      final previews = ImagePreviewStore(resolveBaseDir: () async => temp);
      final container = _container(
        store: FakeLocalStore(const []),
        sendService: _sendService(ScriptedPush(), contentCache: previews),
        previews: previews,
      );
      addTearDown(container.dispose);
      await _loaded(container);

      final bytes = Uint8List.fromList(List<int>.generate(64, (i) => i));
      await container
          .read(assistantNotifierProvider.notifier)
          .sendImageAttachments([
        PickedFile(path: '/tmp/pic.png', name: 'pic.png', bytes: bytes),
      ]);

      final hash = container
          .read(assistantNotifierProvider)
          .value!
          .items
          .single
          .dedupHash;
      expect(await previews.read(hash), bytes);
      // The sending card carries the payload size (WeChat-style file card).
      expect(container.read(assistantNotifierProvider).value!.sending, isEmpty);
    });
  });

  group('AC-T31-4 AssistantNotifier pin', () {
    test('togglePin sends the PIN message and moves the item to the pinned '
        'section with the chip count linked', () async {
      final channel = RecordingPinChannel();
      final store = FakeLocalStore(const [textItem, pinnedItem]);
      final container = _container(store: store, channel: channel);
      addTearDown(container.dispose);
      await _loaded(container);

      var state = container.read(assistantNotifierProvider).value!;
      expect(state.pinnedCount, 1);

      await container
          .read(assistantNotifierProvider.notifier)
          .togglePin(textItem);

      final payload = channel.sent.single.payload as PinPayload;
      expect(payload.recordId, 't1');
      expect(payload.pinned, isTrue);

      state = container.read(assistantNotifierProvider).value!;
      expect(state.pinnedCount, 2);
      expect(
        state.visiblePinned.map((i) => i.dedupHash),
        containsAll(['t1', 'p1']),
      );
      expect(
          store.items.firstWhere((i) => i.dedupHash == 't1').pinned, isTrue);
    });

    test('togglePin on a pinned item unpins it', () async {
      final channel = RecordingPinChannel();
      final store = FakeLocalStore(const [pinnedItem]);
      final container = _container(store: store, channel: channel);
      addTearDown(container.dispose);
      await _loaded(container);

      await container
          .read(assistantNotifierProvider.notifier)
          .togglePin(pinnedItem);

      final payload = channel.sent.single.payload as PinPayload;
      expect(payload.pinned, isFalse);
      final state = container.read(assistantNotifierProvider).value!;
      expect(state.pinnedCount, 0);
      expect(state.visiblePinned, isEmpty);
    });

    test('a channel failure keeps the pin state unchanged', () async {
      final channel =
          RecordingPinChannel(failWith: StateError('session offline'));
      final store = FakeLocalStore(const [textItem]);
      final container = _container(store: store, channel: channel);
      addTearDown(container.dispose);
      await _loaded(container);

      await container
          .read(assistantNotifierProvider.notifier)
          .togglePin(textItem);

      final state = container.read(assistantNotifierProvider).value!;
      expect(state.pinnedCount, 0);
      expect(store.items.single.pinned, isFalse);
    });
  });

  group('AC-T31-6 AssistantNotifier search / filter / delete / refresh', () {
    test('search debounces 200ms (fake_async) and stays pending before it',
        () async {
      final store = FakeLocalStore(const [textItem, imageItem, fileItem]);
      final container = _container(store: store);
      addTearDown(container.dispose);
      await _loaded(container);
      final notifier = container.read(assistantNotifierProvider.notifier);

      fakeAsync((async) {
        notifier.search('quarterly');
        async.elapse(const Duration(milliseconds: 199));
        expect(
          container.read(assistantNotifierProvider).value!.activeQuery,
          isEmpty,
        );
        async.elapse(const Duration(milliseconds: 1));
        expect(
          container.read(assistantNotifierProvider).value!.activeQuery,
          'quarterly',
        );
      });
      // The debounce timer fired inside fakeAsync; no fake timer leaks.
      expect(
        container.read(assistantNotifierProvider).value!.visibleRecent
            .map((i) => i.dedupHash),
        ['t1'],
      );
    });

    test('search fuzzy-matches content, filename and source device',
        () async {
      final store = FakeLocalStore(const [textItem, imageItem, fileItem]);
      final container = _container(store: store);
      addTearDown(container.dispose);
      await _loaded(container);
      final notifier = container.read(assistantNotifierProvider.notifier);
      List<String> visible() => container
          .read(assistantNotifierProvider)
          .value!
          .visibleRecent
          .map((i) => i.dedupHash)
          .toList();

      // filename (case-insensitive)
      notifier.search('REPORT.ZIP');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(visible(), ['f1']);

      // source device
      notifier.search('win-pc');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(visible(), ['i1']);

      // no match
      notifier.search('nomatch');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(visible(), isEmpty);
    });

    test('the filter matrix: type chips and AND stacking', () async {
      final store =
          FakeLocalStore(const [textItem, imageItem, fileItem, pinnedItem]);
      final container = _container(store: store);
      addTearDown(container.dispose);
      await _loaded(container);
      final notifier = container.read(assistantNotifierProvider.notifier);
      AssistantState read() =>
          container.read(assistantNotifierProvider).value!;

      // text chip: recent text items + pinned text items in their section
      notifier.applyFilter(AssistantFilter.text);
      expect(read().visibleRecent.map((i) => i.dedupHash), ['t1']);
      expect(read().visiblePinned.map((i) => i.dedupHash), ['p1']);

      // image chip
      notifier.applyFilter(AssistantFilter.image);
      expect(read().visibleRecent.map((i) => i.dedupHash), ['i1']);
      expect(read().visiblePinned, isEmpty);

      // file chip
      notifier.applyFilter(AssistantFilter.file);
      expect(read().visibleRecent.map((i) => i.dedupHash), ['f1']);
      // Pinned items keep their conversation position under every chip.

      // AND stacking: chip + keyword that does not match → empty
      notifier.search('nomatch');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(read().hasVisibleItems, isFalse);

      // tapping the active chip again returns to All
      notifier.search('');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      notifier.applyFilter(AssistantFilter.file);
      expect(read().filter, AssistantFilter.all);
      expect(read().hasVisibleItems, isTrue);
    });

    test('type chip empty states are derivable (no text items scenario)',
        () async {
      final store = FakeLocalStore(const [imageItem, fileItem]);
      final container = _container(store: store);
      addTearDown(container.dispose);
      await _loaded(container);

      container
          .read(assistantNotifierProvider.notifier)
          .applyFilter(AssistantFilter.text);
      final state = container.read(assistantNotifierProvider).value!;
      expect(state.hasVisibleItems, isFalse);
      expect(state.filter, AssistantFilter.text);
    });

    test('deleteItem removes locally; undoDelete restores within the window',
        () async {
      final store = FakeLocalStore(const [textItem, imageItem]);
      final container = ProviderContainer(overrides: [
        syncLocalStoreProvider.overrideWithValue(store),
        assistantUndoWindowProvider
            .overrideWithValue(const Duration(milliseconds: 60)),
      ]);
      addTearDown(container.dispose);
      await _loaded(container);
      final notifier = container.read(assistantNotifierProvider.notifier);

      await notifier.deleteItem(textItem);
      expect(store.items.map((i) => i.dedupHash), ['i1']);
      expect(
        container.read(assistantNotifierProvider).value!.items,
        hasLength(1),
      );

      // Still inside the 60ms undo window.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await notifier.undoDelete();
      expect(store.items.map((i) => i.dedupHash), containsAll(['t1', 'i1']));
      expect(
        container.read(assistantNotifierProvider).value!.items,
        hasLength(2),
      );
    });

    test('the undo window expires (delete commits, undo is a no-op)',
        () async {
      final store = FakeLocalStore(const [textItem]);
      final container = ProviderContainer(overrides: [
        syncLocalStoreProvider.overrideWithValue(store),
        assistantUndoWindowProvider
            .overrideWithValue(const Duration(milliseconds: 40)),
      ]);
      addTearDown(container.dispose);
      await _loaded(container);
      final notifier = container.read(assistantNotifierProvider.notifier);

      await notifier.deleteItem(textItem);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await notifier.undoDelete(); // window closed — nothing to restore
      expect(store.items, isEmpty);
      expect(
        container.read(assistantNotifierProvider).value!.items,
        isEmpty,
      );
    });

    test('refresh replays SYNC records into the cache and reloads',
        () async {
      final record = BroadcastClipPayload(
        type: ClipType.text,
        body: const ClipBody(text: 'replayed'),
        sourceDevice: 'Mac-MBP',
        sourceApp: 'desktop',
        clientTs: 10,
        serverTs: 999,
        recordId: 'rec-999',
        dedupHash: 'replay-1',
      ).toJson();
      final store = FakeLocalStore(const [textItem]);
      final container = _container(
        store: store,
        resync: () async => CursorReplayResult(
          records: [record],
          finalCursor: 999,
          fullRefetchTriggered: false,
          success: true,
        ),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      await container.read(assistantNotifierProvider.notifier).refresh();

      final state = container.read(assistantNotifierProvider).value!;
      expect(state.items.first.dedupHash, 'replay-1');
      expect(state.items.first.payload, 'replayed');
    });

    test('refresh preserves a locally pinned item over the replayed flag',
        () async {
      final record = BroadcastClipPayload(
        type: ClipType.text,
        body: const ClipBody(text: 'password vault'),
        sourceDevice: 'Win-PC',
        sourceApp: 'desktop',
        clientTs: 40,
        serverTs: 50,
        recordId: 'rec-p1',
        dedupHash: 'p1',
      ).toJson();
      final store = FakeLocalStore(const [pinnedItem]);
      final container = _container(
        store: store,
        resync: () async => CursorReplayResult(
          records: [record],
          finalCursor: 50,
          fullRefetchTriggered: false,
          success: true,
        ),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      await container.read(assistantNotifierProvider.notifier).refresh();

      expect(store.items.single.pinned, isTrue);
    });

    test('refresh tolerates a resync seam failure (offline) and reloads',
        () async {
      final store = FakeLocalStore(const [textItem]);
      final container = _container(
        store: store,
        resync: () async => throw StateError('offline'),
      );
      addTearDown(container.dispose);
      await _loaded(container);

      await container.read(assistantNotifierProvider.notifier).refresh();
      expect(
        container.read(assistantNotifierProvider).value!.items,
        hasLength(1),
      );
    });
  });
}
