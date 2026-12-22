// 2026-12-20 真机报告「搜索中，输入文字后，再隐藏输入框特别慢特别卡」—
// where the time went (device profile + the real sync db):
//
//   * [AssistantState.visibleItems] was recomputed on EVERY read, and the
//     assistant page reads it three times per build (empty-state probe, live
//     hashes, the list itself);
//   * the page rebuilds on every keyboard-inset step;
//   * one pass lowercases every clip's WHOLE payload
//     (`clipDisplayLabel(item).toLowerCase()` — unbounded for text clips):
//     ~5M characters, three times per frame, ≈ 70 ms per frame on the phone —
//     but ONLY while a query is active (an empty query short-circuits).
//
// These tests pin the two halves of the fix with a counter instead of a
// stopwatch: the visible set is resolved once per snapshot, and an item's
// search haystack is built once per item instance.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart'
    show FileMetadata, debugSearchHaystackBuilds;
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

RecentItem _text(
  String hash,
  String payload, {
  int ts = 1,
  bool pinned = false,
  String device = 'watcher-pc',
}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: payload,
      serverTs: ts,
      clientTs: ts,
      pinned: pinned,
      sourceDevice: device,
      sourceApp: 'watcher',
    );

RecentItem _file(String hash, String filename, {int ts = 1}) => RecentItem(
      dedupHash: hash,
      type: ClipItemType.fileSmall,
      payload: FileMetadata.encodeClipPayload(
        ClipType.fileSmall,
        ClipBody(filename: filename, mime: 'application/pdf', size: 9),
      ),
      serverTs: ts,
      clientTs: ts,
      sourceDevice: 'watcher-pc',
      sourceApp: 'watcher',
    );

List<RecentItem> _items() => [
      _text('a', 'fnos_t_1.11.3', ts: 5),
      _text('b', 'FN config: mixed-port 7890', ts: 4, pinned: true),
      _file('c', 'deck.pptx', ts: 3),
      _text('d', 'plain note', ts: 2, device: 'FN-Phone'),
      _text('e', 'unrelated', ts: 1),
    ];

void main() {
  setUp(() => debugSearchHaystackBuilds = 0);

  group('AssistantState.visibleItems', () {
    test('is resolved once per snapshot and shared by every reader', () {
      final state = AssistantState(items: _items(), activeQuery: 'fn');

      final first = state.visibleItems;
      expect(first.map((i) => i.dedupHash), ['a', 'b', 'd']);

      expect(identical(state.visibleItems, first), isTrue);
      expect(state.hasVisibleItems, isTrue);
      expect(
        state.visiblePinned.map((i) => i.dedupHash),
        ['b'],
      );
      expect(
        state.visibleRecent.map((i) => i.dedupHash),
        ['a', 'd'],
      );
      expect(
        identical(state.visibleItems, first),
        isTrue,
        reason:
            'the other readers ran in between — the list is the same object',
      );
    });

    test('typing reuses the haystacks: one build per item, not per query', () {
      final items = _items();

      AssistantState(items: items, activeQuery: 'f').visibleItems;
      expect(debugSearchHaystackBuilds, items.length,
          reason: 'the first non-empty query lowercases every item once');

      for (final query in ['fn', 'fno', 'fnos', 'zzz']) {
        AssistantState(items: items, activeQuery: query).visibleItems;
      }
      expect(debugSearchHaystackBuilds, items.length,
          reason:
              'later snapshots over the same items must not lowercase again');
    });

    test('a change unrelated to the query reuses the haystacks too', () {
      final items = _items();
      final base = AssistantState(items: items, activeQuery: 'fn');
      base.visibleItems;
      final built = debugSearchHaystackBuilds;

      base.copyWith(canUndo: true).visibleItems;
      base.copyWith(filter: AssistantFilter.text).visibleItems;
      base.copyWith(activeQuery: 'FN').visibleItems;

      expect(debugSearchHaystackBuilds, built);
    });

    test('an empty query never builds a haystack (nothing to lowercase)', () {
      AssistantState(items: _items()).visibleItems;
      expect(debugSearchHaystackBuilds, 0);
    });

    test('a replaced item instance gets a fresh haystack', () {
      final original = _text('a', 'alpha');
      expect(
        AssistantState(items: [original], activeQuery: 'beta').visibleItems,
        isEmpty,
      );

      // The same record lands again with new content (favorite echo, replay).
      final replaced = original.copyWith(payload: 'beta');
      final hits =
          AssistantState(items: [replaced], activeQuery: 'beta').visibleItems;

      expect(hits.map((i) => i.dedupHash), ['a'],
          reason: 'the stale haystack must not answer for new text');
      expect(debugSearchHaystackBuilds, 2);
    });
  });

  group('AssistantState matching semantics (unchanged by the caching)', () {
    test('case-insensitive over the clip text and the source device', () {
      final state = AssistantState(items: _items(), activeQuery: 'FN');
      expect(state.visibleItems.map((i) => i.dedupHash), ['a', 'b', 'd']);

      final byDevice = AssistantState(items: _items(), activeQuery: 'fn-phone');
      expect(byDevice.visibleItems.map((i) => i.dedupHash), ['d']);
    });

    test('a file clip is searched by its filename, never by its JSON', () {
      final state = AssistantState(items: _items(), activeQuery: 'deck');
      expect(state.visibleItems.map((i) => i.dedupHash), ['c']);

      final braces = AssistantState(items: _items(), activeQuery: 'storagekey');
      expect(braces.hasVisibleItems, isFalse);
    });

    test('the chips AND-stack with the query', () {
      final text = AssistantState(
          items: _items(), activeQuery: 'fn', filter: AssistantFilter.text);
      expect(text.visibleItems.map((i) => i.dedupHash), ['a', 'b', 'd']);

      final favorite = AssistantState(
          items: _items(), activeQuery: 'fn', filter: AssistantFilter.favorite);
      expect(favorite.visibleItems.map((i) => i.dedupHash), ['b']);

      final image = AssistantState(
          items: _items(), activeQuery: 'fn', filter: AssistantFilter.image);
      expect(image.hasVisibleItems, isFalse);
    });

    test('a query past the bubble cap still finds the text', () {
      // The bubble shows 1200 characters; the search never did — a match deep
      // inside a long clip is what the cap must not change.
      final long = 'x' * 500000;
      final state = AssistantState(
        items: [_text('long', '$long\nmixed-port: 7890\n$long')],
        activeQuery: 'MIXED-PORT',
      );
      expect(state.visibleItems.map((i) => i.dedupHash), ['long']);
    });
  });
}
