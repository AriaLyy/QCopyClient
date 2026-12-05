// T-16: the mobile favorite filter (AC-16, P0-7).
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

RecentItem _text(String hash, String text, {int serverTs = 1_000}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: 'text:$text',
      serverTs: serverTs,
      clientTs: serverTs,
    );


/// Minimal in-memory store (LocalStore) for filter tests.
class FakeLocalStore implements LocalStore {
  FakeLocalStore([List<RecentItem>? seed]) {
    if (seed != null) items.addAll(seed);
  }

  final List<RecentItem> items = <RecentItem>[];

  @override
  Future<void> upsert(RecentItem record) async {
    items
      ..removeWhere((i) => i.dedupHash == record.dedupHash)
      ..insert(0, record);
  }

  @override
  Future<List<RecentItem>> getRecent(int limit) async {
    final sorted = [...items]
      ..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> delete(String dedupHash) async {
    items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('favorite_filter_shows_only_favorites_and_intersects_with_query',
      () async {
    final store = FakeLocalStore([
      _text('fav-hello', 'hello world', serverTs: 3)
        ..copyWith(pinned: true),
      _text('fav-other', 'other pin', serverTs: 2),
      _text('plain', 'hello plain', serverTs: 1),
    ]);
    // Seed favorites properly (the store carries pinned/pinSync per row).
    final rows = store.items.toList();
    await store.upsert(rows[0].copyWith(pinned: true, pinSync: PinSync.synced));
    await store.upsert(
        rows[1].copyWith(pinned: true, pinSync: PinSync.synced));

    final container = ProviderContainer(overrides: [
      syncLocalStoreProvider.overrideWithValue(store),
    ]);
    addTearDown(container.dispose);
    final notifier = container.read(assistantNotifierProvider.notifier);
    await container.read(assistantNotifierProvider.future);

    // Favorite filter: only the two favorites survive.
    notifier.applyFilter(AssistantFilter.favorite);
    var state = container.read(assistantNotifierProvider).requireValue;
    expect(state.visibleRecent, isEmpty,
        reason: 'AC-16: no 「最近」 group under the favorite filter');
    expect(
      state.visiblePinned.map((i) => i.dedupHash).toSet(),
      {'fav-hello', 'fav-other'},
    );

    // P0-7: the filter ANDs with the query.
    notifier.search('hello');
    await Future<void>.delayed(const Duration(milliseconds: 260));
    state = container.read(assistantNotifierProvider).requireValue;
    expect(
      state.visiblePinned.map((i) => i.dedupHash),
      ['fav-hello'],
      reason: 'AND: favorite ∩ query',
    );

    // Re-tap returns to 全部.
    notifier.applyFilter(AssistantFilter.favorite);
    state = container.read(assistantNotifierProvider).requireValue;
    expect(state.filter, AssistantFilter.all);
    expect(state.hasVisibleItems, isTrue);
  });
}
