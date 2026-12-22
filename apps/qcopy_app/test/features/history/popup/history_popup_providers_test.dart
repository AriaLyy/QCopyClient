// T-20 RED→GREEN: ClipHistoryNotifier unit tests.
//
// Seam under test: ClipHistoryNotifier — the Riverpod AsyncNotifier backing
// the history popup. It loads items from LocalStore (T-15), applies local
// fuzzy search with 200 ms debounce, and persists PIN/delete/select mutations.
//
// AC coverage:
//   AC-T20-1  load three-type recent items
//   AC-T20-2  selectAndCopy writes clipboard + bumps client_ts to top
//   AC-T20-3  search / PIN / UNPIN / delete
//   AC-T20-4  pinned vs recent sections
//   AC-T20-5  offline read-only
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart'
    show debugSearchHaystackBuilds;
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/domain/usecases/toggle_favorite.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/outbox_sync.dart';
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Test fakes
// ---------------------------------------------------------------------------

/// In-memory [LocalStore] double for notifier tests.
class _FakeLocalStore implements LocalStore {
  _FakeLocalStore(List<RecentItem> initial) : _items = [...initial];

  final List<RecentItem> _items;
  int? cursor;

  /// Snapshot of current items (sorted by server_ts DESC like the real store).
  List<RecentItem> get items => List<RecentItem>.from(_items);

  @override
  Future<int?> getCursor() async => cursor;

  @override
  Future<void> setCursor(int serverTs) async => cursor = serverTs;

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

/// Fake [ClipboardInterface] recording writeText calls.
class _FakeClipboard implements ClipboardInterface {
  final List<String> writes = [];

  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();

  @override
  void writeText(String text) => writes.add(text);

  @override
  Stream<int> get changeCount => const Stream<int>.empty();
}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

/// [LocalStore] whose getRecent blocks until released — lets tests stage
/// provider events while the notifier's load is still in flight.
class _GatedLocalStore extends _FakeLocalStore {
  _GatedLocalStore(super.initial);

  final Completer<void> _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    await _gate.future;
    return super.getRecent(limit);
  }
}

RecentItem _textItem({
  required String hash,
  required String text,
  int serverTs = 1000,
  int clientTs = 1000,
  String? sourceApp,
  bool pinned = false,
}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: text,
      serverTs: serverTs,
      clientTs: clientTs,
      sourceApp: sourceApp,
      pinned: pinned,
    );

RecentItem _imageItem({
  required String hash,
  int serverTs = 2000,
  int clientTs = 2000,
  bool pinned = false,
}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.image,
      payload: null,
      serverTs: serverTs,
      clientTs: clientTs,
      pinned: pinned,
    );

RecentItem _fileItem({
  required String hash,
  String payload = 'report.pdf',
  int serverTs = 3000,
  int clientTs = 3000,
  bool pinned = false,
}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.fileLarge,
      payload: payload,
      serverTs: serverTs,
      clientTs: clientTs,
      pinned: pinned,
    );

/// Builds a ProviderContainer with overridden [localStoreProvider] and
/// [clipboardProvider].
ProviderContainer _container({
  required _FakeLocalStore store,
  required _FakeClipboard clipboard,
  PinChannel? channel,
}) {
  return ProviderContainer(
    overrides: [
      localStoreProvider.overrideWithValue(store),
      clipboardProvider.overrideWithValue(clipboard),
      toggleFavoriteProvider.overrideWithValue(
        ToggleFavorite(localStore: store, ledger: ClipLedger()),
      ),
      outboxSyncProvider.overrideWithValue(_RecordingOutbox()),
      // Control-message seam (#8/#9); null = unwired (offline degradation).
      if (channel != null)
        historyControlChannelProvider.overrideWithValue(channel),
    ],
  );
}

/// Reads the notifier and waits for the initial async build to settle.
Future<ClipHistoryState> _read(ProviderContainer container) async {
  // Read initializes the notifier (side effect); the value itself is read
  // by the caller below.
  container.read(clipHistoryNotifierProvider.notifier);
  // Allow the async build() future to complete.
  await Future<void>.delayed(Duration.zero);
  final asyncValue = container.read(clipHistoryNotifierProvider);
  return asyncValue.requireValue;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------


/// Records flush requests; nothing leaves the device in these tests.
class _RecordingOutbox extends OutboxSync {
  _RecordingOutbox({LocalStore? store}) : super(
    localStore: store ?? _NeverStore(),
    ledger: ClipLedger(),
    transport: _NeverTransport(),
    removeItem: RemoveItem(
        localStore: store ?? _NeverStore(), ledger: ClipLedger()),
  );

  int flushes = 0;

  @override
  Future<OutboxFlushReport> flush() async {
    flushes++;
    return const OutboxFlushReport();
  }
}

class _NeverStore implements LocalStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NeverTransport implements ControlTransport {
  @override
  bool get isOnline => false;

  @override
  Future<MessageEnvelope?> request(
    MessageEnvelope envelope, {
    required Duration timeout,
  }) async => null;
}

void main() {
  group('ClipHistoryState (pure)', () {
    test('filteredItems is empty when items is empty', () {
      final state = ClipHistoryState(items: const []);
      expect(state.filteredItems, isEmpty);
      expect(state.isEmpty, isTrue);
      expect(state.hasNoResults, isFalse);
    });

    test(
        'filteredItems returns all when query is empty, sorted by clientTs DESC',
        () {
      final items = [
        _textItem(hash: 'a', text: 'A', clientTs: 100),
        _textItem(hash: 'b', text: 'B', clientTs: 300),
        _textItem(hash: 'c', text: 'C', clientTs: 200),
      ];
      final state = ClipHistoryState(items: items);
      final filtered = state.filteredItems;
      expect(filtered.map((i) => i.dedupHash), ['b', 'c', 'a']);
    });

    test('query filters case-insensitively on payload', () {
      final items = [
        _textItem(hash: 'a', text: 'Hello World', clientTs: 100),
        _textItem(hash: 'b', text: 'Goodbye', clientTs: 200),
      ];
      final state = ClipHistoryState(items: items, query: 'hello');
      expect(state.filteredItems.map((i) => i.dedupHash), ['a']);
    });

    test('query filters on sourceApp', () {
      final items = [
        _textItem(hash: 'a', text: 'A', sourceApp: 'Safari', clientTs: 100),
        _textItem(hash: 'b', text: 'B', sourceApp: 'Xcode', clientTs: 200),
      ];
      final state = ClipHistoryState(items: items, query: 'safari');
      expect(state.filteredItems.map((i) => i.dedupHash), ['a']);
    });

    test('hasNoResults when items exist but query matches nothing', () {
      final items = [_textItem(hash: 'a', text: 'ABC')];
      final state = ClipHistoryState(items: items, query: 'xyz');
      expect(state.hasNoResults, isTrue);
      expect(state.isEmpty, isFalse);
    });

    test('pinnedItems and recentItems are separate', () {
      final items = [
        _textItem(hash: 'a', text: 'A', pinned: true, clientTs: 100),
        _textItem(hash: 'b', text: 'B', pinned: false, clientTs: 200),
        _textItem(hash: 'c', text: 'C', pinned: true, clientTs: 300),
      ];
      final state = ClipHistoryState(items: items);
      expect(state.pinnedItems.map((i) => i.dedupHash), ['c', 'a']);
      expect(state.recentItems.map((i) => i.dedupHash), ['b']);
    });

    test('the filtered views share one search text per clip (not one per read)',
        () {
      // 2026-12-20: filteredItems / pinnedItems / recentItems / hasNoResults
      // are re-derived on every read, and each read lowercased every clip's
      // WHOLE payload again — the desktop twin of the phone's keyboard stall
      // (the 200-row window can hold 400k-char clips).
      debugSearchHaystackBuilds = 0;
      final items = [
        _textItem(hash: 'a', text: 'FN config', clientTs: 1),
        _textItem(hash: 'b', text: 'plain', clientTs: 2),
      ];
      final state = ClipHistoryState(items: items, query: 'fn');

      for (var round = 0; round < 3; round++) {
        state.filteredItems;
        state.pinnedItems;
        state.recentItems;
        state.hasNoResults;
      }

      expect(debugSearchHaystackBuilds, items.length);
    });
  });

  group('ClipHistoryNotifier (AC-T20-1: load)', () {
    test('build loads three-type items from LocalStore', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 't1', text: 'hello'),
        _imageItem(hash: 'i1'),
        _fileItem(hash: 'f1'),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final state = await _read(container);
      expect(state.items.length, 3);
      expect(
        state.items.map((i) => i.type).toSet(),
        {ClipItemType.text, ClipItemType.image, ClipItemType.fileLarge},
      );
    });

    test('build sets isLoading false after load', () async {
      final store = _FakeLocalStore([]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final state = await _read(container);
      expect(state.isLoading, isFalse);
    });

    test('build with empty store returns isEmpty state', () async {
      final store = _FakeLocalStore([]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final state = await _read(container);
      expect(state.isEmpty, isTrue);
    });
  });

  group('ClipHistoryNotifier (AC-T20-2: selectAndCopy)', () {
    test('writes text payload to clipboard', () async {
      final clipboard = _FakeClipboard();
      final store = _FakeLocalStore([
        _textItem(hash: 't1', text: 'clipboard text', clientTs: 1000),
      ]);
      final container = _container(store: store, clipboard: clipboard);
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      await _read(container);
      final item = store.items.first;

      await notifier.selectAndCopy(item);

      expect(clipboard.writes, ['clipboard text']);
    });

    test('bumps clientTs so item moves to top of recent section', () async {
      final clipboard = _FakeClipboard();
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A', clientTs: 1000),
        _textItem(hash: 'b', text: 'B', clientTs: 2000),
      ]);
      final container = _container(store: store, clipboard: clipboard);
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);

      // Before: B (2000) is above A (1000)
      expect(state.recentItems.first.dedupHash, 'b');

      // Select A → its clientTs is bumped to now
      final itemA = state.items.firstWhere((i) => i.dedupHash == 'a');
      await notifier.selectAndCopy(itemA);

      final updated = container.read(clipHistoryNotifierProvider).requireValue;
      expect(updated.recentItems.first.dedupHash, 'a');
    });

    test('persists upserted clientTs to LocalStore', () async {
      final clipboard = _FakeClipboard();
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A', clientTs: 1000),
      ]);
      final container = _container(store: store, clipboard: clipboard);
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);

      final before = store.items.first.clientTs;
      await notifier.selectAndCopy(state.items.first);
      final after = store.items.first.clientTs;

      expect(after, greaterThan(before));
    });
  });

  group('ClipHistoryNotifier (AC-T20-3: search)', () {
    test('setQuery applies filter after 200ms debounce', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'apple pie', clientTs: 100),
        _textItem(hash: 'b', text: 'banana', clientTs: 200),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      await _read(container);

      // Set query — filter NOT applied yet (within debounce window).
      notifier.setQuery('apple');
      final before = container.read(clipHistoryNotifierProvider).requireValue;
      expect(before.filteredItems.length, 2,
          reason: 'Filter should not apply before debounce fires');

      // Wait for debounce.
      await Future<void>.delayed(const Duration(milliseconds: 250));

      final after = container.read(clipHistoryNotifierProvider).requireValue;
      expect(after.filteredItems.length, 1);
      expect(after.filteredItems.first.dedupHash, 'a');
    });

    test('clearSearch applies immediately without debounce', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'apple'),
        _textItem(hash: 'b', text: 'banana'),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      var state = await _read(container);

      // Manually set query state.
      notifier.clearSearch();
      await Future<void>.delayed(Duration.zero);

      state = container.read(clipHistoryNotifierProvider).requireValue;
      expect(state.query, isEmpty);
      expect(state.filteredItems.length, 2);
    });
  });

  group('ClipHistoryNotifier (AC-T20-3: togglePin, T-14 local-first)', () {
    test('pins an unpinned item locally and persists', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A', pinned: false),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);
      final item = state.items.first;

      await notifier.togglePin(item);

      final updated = container.read(clipHistoryNotifierProvider).requireValue;
      expect(updated.items.first.pinned, isTrue);
      expect(updated.pinnedItems.first.dedupHash, 'a');
      expect(store.items.first.pinned, isTrue);
      expect(store.items.first.pinSync, PinSync.pending,
          reason: 'the favorite waits for the next flush');
    });

    test('togglePin requests an outbox flush (frame rides the flush)',
        () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A', pinned: false),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);

      await notifier.togglePin(state.items.first);

      // Local-first (T-14): no frame leaves the toggle itself; the
      // pending row rides the next flush (recorded by the fake outbox).
      expect(
          (container.read(outboxSyncProvider) as _RecordingOutbox).flushes,
          1);
      expect(store.items.first.pinned, isTrue);
    });

    test('unpins a pinned item and stays pending', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A', pinned: true),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);

      await notifier.togglePin(state.items.first);

      final updated = container.read(clipHistoryNotifierProvider).requireValue;
      expect(updated.items.first.pinned, isFalse);
      expect(updated.pinnedItems, isEmpty);
      expect(store.items.first.pinSync, PinSync.pending,
          reason: 'the unpin still has to reach the hub');
    });
  });

  group('ClipHistoryNotifier (#8: delete reaches the hub)', () {
    test('delete removes the item locally (queue rides the flush)', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A'),
        _textItem(hash: 'b', text: 'B'),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);

      await notifier.delete(state.items.first);

      final updated = container.read(clipHistoryNotifierProvider).requireValue;
      expect(updated.items.length, 1);
      expect(store.items.length, 1);
    });

    test('delete with a failed channel still deletes locally', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A'),
        _textItem(hash: 'b', text: 'B'),
      ]);
      final channel =
          _RecordingChannel(failWith: PushClipException(code: 'OFFLINE'));
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
        channel: channel,
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);

      await notifier.delete(state.items.first);
      await Future<void>.delayed(Duration.zero);

      // Optimistic local delete stands; the remote send failed fast.
      expect(store.items.map((i) => i.dedupHash), ['b']);
      expect(channel.sent, isEmpty);
    });
  });

  group('ClipHistoryNotifier (AC-T20-3: delete)', () {
    test('removes item from state and store', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A'),
        _textItem(hash: 'b', text: 'B'),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);

      await notifier.delete(state.items.first);

      final updated = container.read(clipHistoryNotifierProvider).requireValue;
      expect(updated.items.length, 1);
      expect(store.items.length, 1);
    });
  });

  group('ClipHistoryNotifier (AC-T20-4: PIN section)', () {
    test('pinned items go to pinnedItems, others to recentItems', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A', pinned: true, clientTs: 100),
        _textItem(hash: 'b', text: 'B', pinned: false, clientTs: 200),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final state = await _read(container);
      expect(state.pinnedItems.map((i) => i.dedupHash), ['a']);
      expect(state.recentItems.map((i) => i.dedupHash), ['b']);
    });
  });

  group('ClipHistoryNotifier (AC-T20-5: offline read-only)', () {
    test('setOffline toggles the offline flag', () async {
      final store = _FakeLocalStore([_textItem(hash: 'a', text: 'A')]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      await _read(container);

      notifier.setOffline(true);
      var state = container.read(clipHistoryNotifierProvider).requireValue;
      expect(state.isOffline, isTrue);

      notifier.setOffline(false);
      state = container.read(clipHistoryNotifierProvider).requireValue;
      expect(state.isOffline, isFalse);
    });

    test('offline mode does not block load or search', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'apple'),
        _textItem(hash: 'b', text: 'banana'),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipHistoryNotifierProvider.notifier);
      await _read(container);
      notifier.setOffline(true);

      // Search still works offline.
      notifier.clearSearch();
      await Future<void>.delayed(Duration.zero);
      final state = container.read(clipHistoryNotifierProvider).requireValue;
      expect(state.filteredItems.length, 2);
    });
  });

  group('ClipHistoryNotifier (#20: offline mirrors the session status)', () {
    test('offline status sets isOffline; online clears it', () async {
      final status = StreamController<ConnectionStatus>();
      addTearDown(status.close);
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(
              _FakeLocalStore([_textItem(hash: 'a', text: 'A')])),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
          connectionStatusStreamProvider.overrideWithValue(status.stream),
        ],
      );
      addTearDown(container.dispose);

      await _read(container);
      expect(
        container.read(clipHistoryNotifierProvider).requireValue.isOffline,
        isFalse,
        reason: 'no status snapshot yet — the flag stays unset',
      );

      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(clipHistoryNotifierProvider).requireValue.isOffline,
        isTrue,
      );

      status.add(const ConnectionStatus(state: ConnectionState.online));
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(clipHistoryNotifierProvider).requireValue.isOffline,
        isFalse,
      );
    });

    test('needsPairing and reconnecting count as offline', () async {
      final status = StreamController<ConnectionStatus>();
      addTearDown(status.close);
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(
              _FakeLocalStore([_textItem(hash: 'a', text: 'A')])),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
          connectionStatusStreamProvider.overrideWithValue(status.stream),
        ],
      );
      addTearDown(container.dispose);

      await _read(container);

      status.add(const ConnectionStatus(state: ConnectionState.needsPairing));
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(clipHistoryNotifierProvider).requireValue.isOffline,
        isTrue,
        reason: 'needsPairing = no authenticated channel',
      );

      status.add(const ConnectionStatus(
        state: ConnectionState.reconnecting,
        reconnectAttempt: 2,
        secondsToNextRetry: 4,
      ));
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(clipHistoryNotifierProvider).requireValue.isOffline,
        isTrue,
        reason: 'reconnecting = no authenticated channel',
      );
    });

    test('a snapshot landing while the store read is in flight is not lost',
        () async {
      final status = StreamController<ConnectionStatus>();
      addTearDown(status.close);
      final store = _GatedLocalStore([_textItem(hash: 'a', text: 'A')]);
      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          clipboardProvider.overrideWithValue(_FakeClipboard()),
          connectionStatusStreamProvider.overrideWithValue(status.stream),
        ],
      );
      addTearDown(container.dispose);

      // Start the build — getRecent now blocks on the gate.
      container.read(clipHistoryNotifierProvider.notifier);

      // Offline lands while the load is pending (setOffline no-ops on
      // AsyncLoading) — the build's fold must still surface it.
      status.add(const ConnectionStatus(state: ConnectionState.offline));
      await Future<void>.delayed(Duration.zero);

      store.release();
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(clipHistoryNotifierProvider).requireValue.isOffline,
        isTrue,
        reason: 'the in-flight snapshot must reach the loaded state',
      );
    });
  });
}
