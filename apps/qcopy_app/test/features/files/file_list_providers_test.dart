// T-24 RED: FileListNotifier unit tests (Riverpod, with fakes).
//
// Seam under test: FileListNotifier — the AsyncNotifier backing the file list
// page. It loads file items from LocalStore, applies search/filter debounce,
// manages download lifecycle states, and handles PIN/delete.
//
// AC coverage:
//   AC-T24-1  file_large loads as metadata only, NO auto-download
//   AC-T24-2  startDownload triggers downloadFn, updates progress
//   AC-T24-3  downloaded cached → re-enqueue is a no-op
//   AC-T24-4  error classification: NOT_FOUND/QUOTA/timeout/integrity
//   AC-T24-5  focusKey set for notification jump
//   AC-T24-6  max 2 parallel via concurrency controller
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/sync_providers.dart'
    show clipLedgerProvider, loadedLocalStoreProvider;
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Test doubles
// ---------------------------------------------------------------------------

class _FakeLocalStore implements LocalStore {
  _FakeLocalStore(List<RecentItem> initial) : _items = [...initial];

  final List<RecentItem> _items;

  List<RecentItem> get items => List<RecentItem>.from(_items);

  @override
  Future<int?> getCursor() async => null;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    final sorted = [..._items]
      ..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> upsert(RecentItem record) async {
    final idx = _items.indexWhere((i) => i.dedupHash == record.dedupHash);
    if (idx >= 0) {
      _items[idx] = record;
    } else {
      _items.add(record);
    }
  }

  @override
  Future<void> delete(String dedupHash) async {
    _items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<void> close() async {}
}

/// Records the control envelopes (PIN / DELETE) the notifier sends; can be
/// scripted to throw like an offline session.
class _RecordingChannel implements PinChannel {
  _RecordingChannel({this.failWith});

  final Object? failWith;
  final List<MessageEnvelope> sent = [];

  @override
  Future<void> send(MessageEnvelope envelope) async {
    if (failWith != null) throw failWith!;
    sent.add(envelope);
  }
}

/// Fake download service: records calls and gives manual completion control.
class _FakeDownloadService implements FileDownloadService {
  final List<_FakeDownload> calls = [];

  @override
  Future<void> download({
    required String storageKey,
    int? expectedBytes,
    required void Function(double progress) onProgress,
  }) async {
    final pending = _FakeDownload(storageKey);
    calls.add(pending);
    // Simulate progress then complete.
    onProgress(0.0);
    await pending.done;
    onProgress(1.0);
  }
}

class _FakeDownload {
  _FakeDownload(this.storageKey);
  final String storageKey;
  final Completer<void> _c = Completer<void>();
  Future<void> get done => _c.future;
  void complete() => _c.isCompleted ? null : _c.complete();
  void fail(Object e) => _c.isCompleted ? null : _c.completeError(e);
}

ProviderContainer _container({
  required _FakeLocalStore store,
  required _FakeDownloadService downloader,
  PinChannel? channel,
}) {
  return ProviderContainer(
    overrides: [
      fileListLocalStoreProvider.overrideWithValue(store),
      fileDownloadServiceProvider.overrideWithValue(downloader),
      // Control-message seam (#8/#9); null = unwired (offline degradation).
      if (channel != null)
        fileListControlChannelProvider.overrideWithValue(channel),
    ],
  );
}

Future<FileListViewState> _read(ProviderContainer c) async {
  c.read(fileListNotifierProvider.notifier);
  await Future<void>.delayed(Duration.zero);
  return c.read(fileListNotifierProvider).requireValue;
}

RecentItem _fileLarge({
  required String hash,
  String filename = 'report.pdf',
  String mime = 'application/pdf',
  int size = 524288,
  String? storageKey,
  int serverTs = 3000,
  bool pinned = false,
}) {
  final meta = FileMetadata(
    filename: filename,
    mime: mime,
    size: size,
    storageKey: storageKey ?? hash,
  );
  return RecentItem(
    dedupHash: hash,
    type: ClipItemType.fileLarge,
    payload: jsonEncode(meta.toJson()),
    serverTs: serverTs,
    clientTs: serverTs,
    pinned: pinned,
  );
}

void main() {
  // -----------------------------------------------------------------------
  // AC-T24-1: Load file items without auto-download
  // -----------------------------------------------------------------------

  group('FileListNotifier (AC-T24-1: load)', () {
    test('build loads file items from LocalStore', () async {
      final store = _FakeLocalStore([
        _fileLarge(hash: 'f1', filename: 'alpha.pdf'),
        _fileLarge(hash: 'f2', filename: 'beta.zip'),
      ]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final state = await _read(c);
      expect(state.fileItems.length, 2);
      expect(state.isLoading, isFalse);
    });

    test('file_large load does NOT trigger download (AC-T24-1)', () async {
      final store = _FakeLocalStore([
        _fileLarge(hash: 'f1'),
        _fileLarge(hash: 'f2'),
      ]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      await _read(c);

      // No downloads should be triggered by loading.
      expect(dl.calls, isEmpty);
    });

    test('build with empty store returns isEmpty state', () async {
      final store = _FakeLocalStore([]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final state = await _read(c);
      expect(state.isEmpty, isTrue);
    });
  });

  // -----------------------------------------------------------------------
  // AC-T24-2: Start download → progress → complete
  // -----------------------------------------------------------------------

  group('FileListNotifier (AC-T24-2: download lifecycle)', () {
    test('startDownload triggers download and updates state to downloading',
        () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.startDownload('f1');

      // Allow microtask to flush.
      await Future<void>.delayed(Duration.zero);

      final state = c.read(fileListNotifierProvider).requireValue;
      expect(state.downloadStateFor('f1').status, DownloadStatus.downloading);
    });

    test('download completion sets status to downloaded (AC-T24-3)', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.startDownload('f1');
      await Future<void>.delayed(Duration.zero);

      // Complete the download.
      dl.calls.first.complete();
      await Future<void>.delayed(Duration.zero);

      final state = c.read(fileListNotifierProvider).requireValue;
      expect(state.downloadStateFor('f1').status, DownloadStatus.downloaded);
    });
  });

  // -----------------------------------------------------------------------
  // AC-T24-3: Downloaded cached → no re-download
  // -----------------------------------------------------------------------

  group('FileListNotifier (AC-T24-3: cache)', () {
    test('startDownload on a text clip is a no-op — its body IS the payload, '
        'so the hub has no blob and a transfer could only fail', () async {
      final store = _FakeLocalStore([
        const RecentItem(
          dedupHash: 't1',
          type: ClipItemType.text,
          payload: 'hello',
          serverTs: 1,
          clientTs: 1,
        ),
      ]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.startDownload('t1');
      await Future<void>.delayed(Duration.zero);

      expect(dl.calls, isEmpty);
      expect(
        c.read(fileListNotifierProvider)
            .requireValue
            .downloadStateFor('t1')
            .status,
        DownloadStatus.notDownloaded,
      );
    });

    test('startDownload on already-downloaded item is a no-op', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      // First download.
      notifier.startDownload('f1');
      await Future<void>.delayed(Duration.zero);
      dl.calls.first.complete();
      await Future<void>.delayed(Duration.zero);

      // Second call should not trigger another download.
      notifier.startDownload('f1');
      await Future<void>.delayed(Duration.zero);

      expect(dl.calls.length, 1);
    });
  });

  // -----------------------------------------------------------------------
  // AC-T24-4: Error classification
  // -----------------------------------------------------------------------

  group('FileListNotifier (AC-T24-4: error classification)', () {
    test('NOT_FOUND error → failed, not retryable', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.startDownload('f1');
      await Future<void>.delayed(Duration.zero);

      dl.calls.first.fail(FileNotFoundException('gone'));
      await Future<void>.delayed(Duration.zero);

      final state = c.read(fileListNotifierProvider).requireValue;
      final dlState = state.downloadStateFor('f1');
      expect(dlState.status, DownloadStatus.failed);
      expect(dlState.errorCode, 'NOT_FOUND');
      expect(dlState.isRetryable, isFalse);
    });

    test('QUOTA_EXCEEDED error → failed, not retryable', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.startDownload('f1');
      await Future<void>.delayed(Duration.zero);

      dl.calls.first.fail(const QuotaExceededException('quota full'));
      await Future<void>.delayed(Duration.zero);

      final state = c.read(fileListNotifierProvider).requireValue;
      final dlState = state.downloadStateFor('f1');
      expect(dlState.status, DownloadStatus.failed);
      expect(dlState.errorCode, 'QUOTA_EXCEEDED');
      expect(dlState.isRetryable, isFalse);
    });

    test('FileIntegrityException → failed, INTEGRITY_FAIL, not retryable',
        () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.startDownload('f1');
      await Future<void>.delayed(Duration.zero);

      dl.calls.first.fail(const FileIntegrityException(
        expected: 'f1',
        actual: 'wrong',
      ));
      await Future<void>.delayed(Duration.zero);

      final state = c.read(fileListNotifierProvider).requireValue;
      final dlState = state.downloadStateFor('f1');
      expect(dlState.status, DownloadStatus.failed);
      expect(dlState.errorCode, 'INTEGRITY_FAIL');
      expect(dlState.isRetryable, isFalse);
    });

    test('generic timeout/network error → failed, retryable', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.startDownload('f1');
      await Future<void>.delayed(Duration.zero);

      dl.calls.first.fail(TimeoutException('timed out'));
      await Future<void>.delayed(Duration.zero);

      final state = c.read(fileListNotifierProvider).requireValue;
      final dlState = state.downloadStateFor('f1');
      expect(dlState.status, DownloadStatus.failed);
      expect(dlState.isRetryable, isTrue);
    });
  });

  // -----------------------------------------------------------------------
  // AC-T24-5: Focus key for notification jump
  // -----------------------------------------------------------------------

  group('FileListNotifier (AC-T24-5: focus)', () {
    test('setFocusKey stores the key for highlight', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.setFocusKey('f1');
      final state = c.read(fileListNotifierProvider).requireValue;
      expect(state.focusKey, 'f1');
    });

    test('clearFocusKey resets focus', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.setFocusKey('f1');
      notifier.clearFocusKey();
      final state = c.read(fileListNotifierProvider).requireValue;
      expect(state.focusKey, isNull);
    });
  });

  // -----------------------------------------------------------------------
  // Search / filter
  // -----------------------------------------------------------------------

  group('FileListNotifier (search)', () {
    test('setQuery applies filter after 200ms debounce', () async {
      final store = _FakeLocalStore([
        _fileLarge(hash: 'f1', filename: 'apple'),
        _fileLarge(hash: 'f2', filename: 'banana'),
      ]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.setQuery('apple');

      // Before debounce.
      var state = c.read(fileListNotifierProvider).requireValue;
      expect(state.filteredFileItems.length, 2,
          reason: 'Filter not applied before debounce');

      await Future<void>.delayed(const Duration(milliseconds: 250));

      state = c.read(fileListNotifierProvider).requireValue;
      expect(state.filteredFileItems.length, 1);
      expect(state.filteredFileItems.first.dedupHash, 'f1');
    });

    test('setFilter changes the type filter', () async {
      final store = _FakeLocalStore([
        _fileLarge(hash: 'f1', mime: 'application/pdf'),
        _fileLarge(hash: 'f2', mime: 'image/png'),
      ]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      await _read(c);

      notifier.setFilter(FileFilterType.image);
      final state = c.read(fileListNotifierProvider).requireValue;
      expect(state.filteredFileItems.length, 1);
      expect(state.filteredFileItems.first.dedupHash, 'f2');
    });
  });

  // -----------------------------------------------------------------------
  // PIN / delete
  // -----------------------------------------------------------------------

  group('FileListNotifier (PIN/delete)', () {
    test('togglePin flips pinned flag and persists', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1', pinned: false)]);
      final dl = _FakeDownloadService();
      final channel = _RecordingChannel();
      final c = _container(store: store, downloader: dl, channel: channel);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      final state = await _read(c);

      await notifier.togglePin(state.fileItems.first);

      final updated = c.read(fileListNotifierProvider).requireValue;
      expect(updated.fileItems.first.pinned, isTrue);
      expect(store.items.first.pinned, isTrue);
    });

    test('togglePin sends the hub PIN envelope (#9)', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1', pinned: false)]);
      final dl = _FakeDownloadService();
      final channel = _RecordingChannel();
      final c = _container(store: store, downloader: dl, channel: channel);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      final state = await _read(c);

      await notifier.togglePin(state.fileItems.first);

      expect(channel.sent, hasLength(1));
      final env = channel.sent.single;
      expect(env.type, MessageType.pin);
      expect(env.proto, 'v1');
      final payload = env.payload as PinPayload;
      expect(payload.recordId, 'f1');
      expect(payload.pinned, isTrue);
    });

    test('togglePin with a failed channel leaves the pin untouched (#9)',
        () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1', pinned: false)]);
      final dl = _FakeDownloadService();
      final channel =
          _RecordingChannel(failWith: PushClipException(code: 'OFFLINE'));
      final c = _container(store: store, downloader: dl, channel: channel);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      final state = await _read(c);

      await notifier.togglePin(state.fileItems.first);

      final updated = c.read(fileListNotifierProvider).requireValue;
      expect(updated.fileItems.first.pinned, isFalse,
          reason: 'hub-first: the local flag must not flip on channel failure');
      expect(store.items.first.pinned, isFalse);
      expect(channel.sent, isEmpty);
    });

    test('togglePin degrades to no-op while unpaired (no channel seam)',
        () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1', pinned: false)]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      final state = await _read(c);

      await notifier.togglePin(state.fileItems.first);

      final updated = c.read(fileListNotifierProvider).requireValue;
      expect(updated.fileItems.first.pinned, isFalse);
      expect(store.items.first.pinned, isFalse);
    });

    test('delete removes item from state and store', () async {
      final store = _FakeLocalStore([
        _fileLarge(hash: 'f1'),
        _fileLarge(hash: 'f2'),
      ]);
      final dl = _FakeDownloadService();
      final c = _container(store: store, downloader: dl);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      final state = await _read(c);

      await notifier.delete(state.fileItems.first);

      final updated = c.read(fileListNotifierProvider).requireValue;
      expect(updated.fileItems.length, 1);
      expect(store.items.length, 1);
    });

    test('delete sends the hub DELETE envelope with the record id (#8)',
        () async {
      final store = _FakeLocalStore([
        _fileLarge(hash: 'f1'),
        _fileLarge(hash: 'f2'),
      ]);
      final dl = _FakeDownloadService();
      final channel = _RecordingChannel();
      final c = _container(store: store, downloader: dl, channel: channel);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      final state = await _read(c);

      await notifier.delete(state.fileItems.first);
      // The envelope send is fire-and-forget; let the microtask land.
      await Future<void>.delayed(Duration.zero);

      expect(channel.sent, hasLength(1));
      final env = channel.sent.single;
      expect(env.type, MessageType.delete);
      expect(env.proto, 'v1');
      expect((env.payload as DeletePayload).recordId, 'f1');
      // Local deletion is unaffected by the remote send.
      expect(store.items.map((i) => i.dedupHash), ['f2']);
    });

    test('delete with a failed channel still deletes locally (#8)', () async {
      final store = _FakeLocalStore([
        _fileLarge(hash: 'f1'),
        _fileLarge(hash: 'f2'),
      ]);
      final dl = _FakeDownloadService();
      final channel =
          _RecordingChannel(failWith: PushClipException(code: 'OFFLINE'));
      final c = _container(store: store, downloader: dl, channel: channel);
      addTearDown(c.dispose);

      final notifier = c.read(fileListNotifierProvider.notifier);
      final state = await _read(c);

      await notifier.delete(state.fileItems.first);
      await Future<void>.delayed(Duration.zero);

      // Optimistic local delete stands; the remote send failed fast.
      expect(store.items.map((i) => i.dedupHash), ['f2']);
      expect(c.read(fileListNotifierProvider).requireValue.fileItems.length, 1);
    });
  });

  // -----------------------------------------------------------------------
  // Bug 7 (2026-10): the file list must follow the clip ledger live
  // -----------------------------------------------------------------------

  group('FileListNotifier (ledger live feed)', () {
    ProviderContainer _ledgerContainer(_FakeLocalStore store) {
      final c = ProviderContainer(
        overrides: [
          fileListLocalStoreProvider.overrideWithValue(store),
          fileDownloadServiceProvider.overrideWithValue(_FakeDownloadService()),
        ],
      );
      addTearDown(c.dispose);
      // The ledger persists into the same store the list reads.
      c.read(loadedLocalStoreProvider.notifier).state = store;
      return c;
    }

    test('a landed zip joins the list without a reload (Bug 7)', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final c = _ledgerContainer(store);

      await _read(c);
      expect(
        c.read(fileListNotifierProvider).requireValue.fileItems
            .map((i) => i.dedupHash),
        ['f1'],
      );

      // The watcher's own upload lands through the ledger — it used to reach
      // the chat page only, so an uploaded zip never showed up here.
      final zip = _fileLarge(
        hash: 'zip1',
        filename: 'archive.zip',
        mime: 'application/zip',
        serverTs: 4000,
      );
      await c.read(clipLedgerProvider).record(zip);
      await Future<void>.delayed(Duration.zero);

      final state = c.read(fileListNotifierProvider).requireValue;
      expect(
        state.fileItems.map((i) => i.dedupHash),
        ['zip1', 'f1'],
        reason: 'serverTs DESC: the fresh upload leads the list',
      );
      // The ledger already persisted it; the live merge is display-only.
      expect(store.items.map((i) => i.dedupHash), contains('zip1'));
    });

    test('a landed text clip stays out of the file list', () async {
      final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
      final c = _ledgerContainer(store);

      await _read(c);

      await c.read(clipLedgerProvider).record(
        RecentItem(
          dedupHash: 't1',
          type: ClipItemType.text,
          payload: 'hello',
          serverTs: 5000,
          clientTs: 5000,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final state = c.read(fileListNotifierProvider).requireValue;
      expect(state.fileItems.map((i) => i.dedupHash), ['f1'],
          reason: 'text/image clips belong to the chat list, not this one');
      expect(state.items.map((i) => i.dedupHash), isNot(contains('t1')));
    });
  });
}
