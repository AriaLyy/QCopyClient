// T-15 P1-1 / UI §6: the one favorite mark — three states, badge, tooltip,
// and Semantics. AC-T15-3 + the screen-reader half of AC-T15-6.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_favorite_mark.dart';

Widget _host(Widget mark) => MaterialApp(
      home: Scaffold(body: Center(child: mark)),
    );

void main() {
  testWidgets('unfavorited: hollow star, no badge, tooltip only', (tester) async {
    await tester.pumpWidget(_host(QCopyFavoriteMark(
      favorited: false,
      tooltip: '收藏',
      localOnlyTooltip: '仅本机收藏（中枢上没有这条记录）',
    )));

    expect(find.byIcon(Icons.star_border), findsOne);
    expect(find.byIcon(Icons.star), findsNothing);
    expect(find.byKey(const ValueKey('favoriteLocalOnlyDot')), findsNothing);
    expect(find.byType(Tooltip), findsOne);
    expect(
      tester.widget<Tooltip>(find.byType(Tooltip)).message,
      '收藏',
      reason: 'without the badge the tooltip is just the state word',
    );
  });

  testWidgets('favorited: filled star in the unified orange', (tester) async {
    await tester.pumpWidget(_host(QCopyFavoriteMark(
      favorited: true,
      tooltip: '取消收藏',
      localOnlyTooltip: '仅本机收藏（中枢上没有这条记录）',
    )));

    final icon = tester.widget<Icon>(find.byIcon(Icons.star));
    expect(icon.color, kFavoriteOrange);
    expect(find.byKey(const ValueKey('favoriteLocalOnlyDot')), findsNothing);
  });

  testWidgets('localOnly: the hollow-dot badge rides the star and both texts '
      'reach tooltip and Semantics', (tester) async {
    await tester.pumpWidget(_host(QCopyFavoriteMark(
      favorited: true,
      localOnly: true,
      tooltip: '取消收藏',
      localOnlyTooltip: '仅本机收藏（中枢上没有这条记录）',
    )));

    expect(find.byIcon(Icons.star), findsOne);
    expect(find.byKey(const ValueKey('favoriteLocalOnlyDot')), findsOne);

    // Both texts are reachable through Semantics (AS-8: screen readers
    // announce what sighted users read).
    expect(find.bySemanticsLabel(RegExp('取消收藏')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('仅本机收藏')), findsWidgets);
    expect(
      tester.widget<Tooltip>(find.byType(Tooltip)).message,
      contains('仅本机收藏'),
      reason: 'the tooltip shows the same combined wording',
    );
  });
}
