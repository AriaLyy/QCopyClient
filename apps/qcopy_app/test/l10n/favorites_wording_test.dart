// T-15 AC-14 / AC-15 / P1-2: the unified favorite wording.
//
// Iterates BOTH arb files directly (the source of truth gen-l10n reads) and
// asserts the 11 former "pin" keys now speak the favorite language, that the
// empty-state hint names both long-press and right-click, and that no trace
// of 置顶 / Pin / Pinned remains in any of them. The two new keys
// (filterFavorite, favoriteLocalOnlyTooltip) exist in both locales.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const keys = [
  'sectionPinned',
  'itemPinAction',
  'itemUnpinAction',
  'emptyPinnedTitle',
  'emptyPinnedBody',
  'historyPinTooltip',
  'historyUnpinTooltip',
  'fileListPinnedSection',
  'fileListButtonPin',
  'fileListButtonUnpin',
  'a11yItemPinnedState',
];

Map<String, dynamic> load(String locale) =>
    jsonDecode(File('lib/l10n/app_$locale.arb').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  test('favorites_wording_zh_no_pin_left', () {
    final arb = load('zh');
    expect(arb['itemPinAction'], '收藏');
    expect(arb['itemUnpinAction'], '取消收藏');
    expect(arb['historyPinTooltip'], '收藏');
    expect(arb['historyUnpinTooltip'], '取消收藏');
    expect(arb['fileListButtonPin'], '收藏');
    expect(arb['fileListButtonUnpin'], '取消收藏');
    expect(arb['sectionPinned'], '已收藏 ({count})');
    expect(arb['fileListPinnedSection'], '已收藏 ({count})');
    expect(arb['a11yItemPinnedState'], '已收藏');
    expect(arb['emptyPinnedTitle'], '还没有收藏内容');
    for (final key in keys) {
      final value = arb[key] as String;
      expect(value.contains('置顶'), isFalse, reason: '$key = "$value"');
    }
  });

  test('favorites_wording_en_no_pin_left', () {
    final arb = load('en');
    expect(arb['itemPinAction'], 'Favorite');
    expect(arb['itemUnpinAction'], 'Unfavorite');
    expect(arb['historyPinTooltip'], 'Favorite');
    expect(arb['historyUnpinTooltip'], 'Unfavorite');
    expect(arb['fileListButtonPin'], 'Favorite');
    expect(arb['fileListButtonUnpin'], 'Unfavorite');
    expect(arb['sectionPinned'], 'Favorites ({count})');
    expect(arb['fileListPinnedSection'], 'Favorites ({count})');
    expect(arb['a11yItemPinnedState'], 'Favorited');
    expect(arb['emptyPinnedTitle'], 'No favorites yet');
    for (final key in keys) {
      final value = arb[key] as String;
      // No bare "Pin"/"Pinned" (Favorites/Unfavorite contain neither as a
      // standalone word; "Pinned" is gone with the old section heading).
      expect(RegExp(r'\bPinned?\b').hasMatch(value), isFalse,
          reason: '$key = "$value"');
    }
  });

  test('empty_state_hint_names_both_long_press_and_right_click', () {
    final zh = load('zh');
    final en = load('en');
    expect((zh['emptyPinnedBody'] as String).contains('长按'), isTrue);
    expect((zh['emptyPinnedBody'] as String).contains('右键'), isTrue);
    expect((en['emptyPinnedBody'] as String).contains('Long-press'), isTrue);
    expect((en['emptyPinnedBody'] as String).contains('right-click'), isTrue);
  });

  test('the_two_new_keys_exist_in_both_locales', () {
    final zh = load('zh');
    final en = load('en');
    expect(zh['filterFavorite'], '收藏');
    expect(zh['favoriteLocalOnlyTooltip'], contains('仅本机收藏'));
    expect(en['filterFavorite'], 'Favorites');
    expect(en['favoriteLocalOnlyTooltip'], contains('Local-only favorite'));
  });
}
