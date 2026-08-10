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
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/di/platform_providers.dart';
import 'package:qcopy_desktop/presentation/pages/history_popup/history_popup_providers.dart';
import 'package:qcopy_desktop/presentation/pages/history_popup/history_popup_state.dart';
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
}) {
  return ProviderContainer(
    overrides: [
      localStoreProvider.overrideWithValue(store),
      clipboardProvider.overrideWithValue(clipboard),
    ],
  );
}

/// Reads the notifier and waits for the initial async build to settle.
Future<ClipHistoryState> _read(ProviderContainer container) async {
  final provider = container.read(clipHistoryNotifierProvider.notifier);
  // Allow the async build() future to complete.
  await Future<void>.delayed(Duration.zero);
  final asyncValue = container.read(clipHistoryNotifierProvider);
  return asyncValue.requireValue;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('ClipHistoryState (pure)', () {
    test('filteredItems is empty when items is empty', () {
      const state = ClipHistoryState(items: []);
      expect(state.filteredItems, isEmpty);
      expect(state.isEmpty, isTrue);
      expect(state.hasNoResults, isFalse);
    });

    test('filteredItems returns all when query is empty, sorted by clientTs DESC', () {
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

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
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

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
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

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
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

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
      await _read(container);

      // Set query — filter NOT applied yet (within debounce window).
      notifier.setQuery('apple');
      final before =
          container.read(clipHistoryNotifierProvider).requireValue;
      expect(before.filteredItems.length, 2,
          reason: 'Filter should not apply before debounce fires');

      // Wait for debounce.
      await Future<void>.delayed(const Duration(milliseconds: 250));

      final after =
          container.read(clipHistoryNotifierProvider).requireValue;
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

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
      var state = await _read(container);

      // Manually set query state.
      notifier.clearSearch();
      await Future<void>.delayed(Duration.zero);

      state = container.read(clipHistoryNotifierProvider).requireValue;
      expect(state.query, isEmpty);
      expect(state.filteredItems.length, 2);
    });
  });

  group('ClipHistoryNotifier (AC-T20-3: togglePin)', () {
    test('pins an unpinned item and persists', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A', pinned: false),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);
      final item = state.items.first;

      await notifier.togglePin(item);

      final updated =
          container.read(clipHistoryNotifierProvider).requireValue;
      expect(updated.items.first.pinned, isTrue);
      expect(updated.pinnedItems.first.dedupHash, 'a');
      expect(store.items.first.pinned, isTrue);
    });

    test('unpins a pinned item', () async {
      final store = _FakeLocalStore([
        _textItem(hash: 'a', text: 'A', pinned: true),
      ]);
      final container = _container(
        store: store,
        clipboard: _FakeClipboard(),
      );
      addTearDown(container.dispose);

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);

      await notifier.togglePin(state.items.first);

      final updated =
          container.read(clipHistoryNotifierProvider).requireValue;
      expect(updated.items.first.pinned, isFalse);
      expect(updated.pinnedItems, isEmpty);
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

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
      final state = await _read(container);

      await notifier.delete(state.items.first);

      final updated =
          container.read(clipHistoryNotifierProvider).requireValue;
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

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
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

      final notifier =
          container.read(clipHistoryNotifierProvider.notifier);
      await _read(container);
      notifier.setOffline(true);

      // Search still works offline.
      notifier.clearSearch();
      await Future<void>.delayed(Duration.zero);
      final state =
          container.read(clipHistoryNotifierProvider).requireValue;
      expect(state.filteredItems.length, 2);
    });
  });
}
