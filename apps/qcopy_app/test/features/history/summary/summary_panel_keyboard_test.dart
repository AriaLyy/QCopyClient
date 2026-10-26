// T05 · Summary-panel keyboard contract test (P0-4 / AC10–AC12).
//
// Seeded history (2 pinned + 2 recent text clips) with the panel's UI state:
//   ←/→ (and legacy ↑/↓) move the card cursor;
//   type tabs filter the flow;
//   Esc closes via the onClose callback.
// Enter/Del are store-touching flows — covered by QA on the real session.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_app/features/history/summary/summary_card.dart';
import 'package:qcopy_app/features/history/summary/summary_panel_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

const _now = 1759279200000; // any fixed "today" timestamp

RecentItem _text(String hash, {bool pinned = false, int ts = _now}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: 'clipboard content $hash',
      serverTs: ts,
      clientTs: ts,
      pinned: pinned,
      sourceDevice: 'terminal-a',
    );

class _SeededHistoryNotifier extends ClipHistoryNotifier {
  _SeededHistoryNotifier(this._items);
  final List<RecentItem> _items;

  @override
  Future<ClipHistoryState> build() async => ClipHistoryState(items: _items);
}

/// The default 4-card seed (2 pinned + 2 recent).
final _defaultSeed = [
  _text('p1', pinned: true, ts: _now - 1000),
  _text('p2', pinned: true, ts: _now - 2000),
  _text('r1', ts: _now - 3000),
  _text('r2', ts: _now - 4000),
];

void main() {
  Future<void> pumpPanel(
    WidgetTester tester, {
    VoidCallback? onClose,
    List<RecentItem> items = const [],
    Size viewport = const Size(1200, 800),
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clipHistoryNotifierProvider
              .overrideWith(() => _SeededHistoryNotifier(
                    items.isEmpty ? _defaultSeed : items,
                  )),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: SummaryPanelPage(onClose: onClose),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  bool selectedAt(WidgetTester tester, String hash) {
    final card = tester.widget<SummaryCard>(
      find
          .ancestor(
            of: find.byKey(Key('summary_card_$hash')),
            matching: find.byType(SummaryCard),
          )
          .first,
    );
    return card.selected;
  }

  testWidgets('←/→ moves the card cursor across the flow (AC12)',
      (tester) async {
    await pumpPanel(tester);

    // Initial cursor: first card (pinned p1).
    expect(selectedAt(tester, 'p1'), isTrue);
    expect(selectedAt(tester, 'p2'), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(selectedAt(tester, 'p2'), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(selectedAt(tester, 'r1'), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(selectedAt(tester, 'r1'), isFalse);
    expect(selectedAt(tester, 'p2'), isTrue);
  });

  testWidgets('the cursor clamps at both ends of the flow', (tester) async {
    await pumpPanel(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(selectedAt(tester, 'p1'), isTrue);

    for (var i = 0; i < 10; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    }
    await tester.pump();
    expect(selectedAt(tester, 'r2'), isTrue);
  });

  testWidgets('←/→ onto an off-screen card scrolls the flow into view (AC12)',
      (tester) async {
    // 14 cards × 216px in a 700px panel — only ~3 visible at a time.
    await pumpPanel(
      tester,
      viewport: const Size(700, 800),
      items: [
        for (var i = 0; i < 14; i++) _text('c$i', ts: _now - 1000 * (i + 1)),
      ],
    );
    await tester.pump(const Duration(milliseconds: 300));

    final scrollable = find
        .ancestor(
          of: find.byKey(const Key('summary_card_c0')),
          matching: find.byType(Scrollable),
        )
        .first;
    final before =
        tester.state<ScrollableState>(scrollable).position.pixels;

    // Walk the cursor onto the far card (out of the viewport).
    for (var i = 0; i < 13; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));

    expect(selectedAt(tester, 'c13'), isTrue,
        reason: 'keyboard events must move the cursor');
    final after = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(after, greaterThan(before),
        reason: 'the ←/→ cursor on an off-screen card must scroll the flow '
            'into view (the key factory must resolve currentContext)');
    // And the selected card really is on screen now.
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const Key('summary_card_c13'))).right,
      lessThanOrEqualTo(700),
      reason: 'the selected card must end up inside the viewport',
    );
  });

  testWidgets('type tabs filter the card flow (AC10: 全部/文本/图片/文件/收藏)',
      (tester) async {
    await pumpPanel(tester);

    // 收藏 tab: only the two pinned cards remain.
    await tester.tap(find.byKey(const Key('summary_tab_favorite')));
    await tester.pump();
    expect(find.byKey(const Key('summary_card_p1')), findsOneWidget);
    expect(find.byKey(const Key('summary_card_p2')), findsOneWidget);
    expect(find.byKey(const Key('summary_card_r1')), findsNothing);

    // 全部 tab: the whole flow returns.
    await tester.tap(find.byKey(const Key('summary_tab_all')));
    await tester.pump();
    expect(find.byKey(const Key('summary_card_r2')), findsOneWidget);
  });

  testWidgets('Esc closes the panel through onClose (AC12)', (tester) async {
    var closed = 0;
    await pumpPanel(tester, onClose: () => closed++);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(closed, 1);
  });
}
