// T05 · Summary-panel keyboard contract test (P0-4 / AC10–AC12).
//
// Seeded history (2 pinned + 2 recent text clips) with the panel's UI state:
//   ←/→ (and legacy ↑/↓) move the card cursor;
//   type tabs filter the flow;
//   Esc closes via the onClose callback.
// Enter/Del are store-touching flows — covered by QA on the real session.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/router/window_shell.dart'
    show panelWindowSession;
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_app/features/history/summary/summary_card.dart';
import 'package:qcopy_app/features/history/summary/summary_panel_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart'
    show searchHotkeyAccelerator, searchHotkeySetting;
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart'
    show QCopyKeyHint;
import 'package:qcopy_app/presentation/shared/widgets/qcopy_section_header.dart';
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

/// build 永不完成 —— asyncState 停在 loading，`valueOrNull` 为 null。
class _PendingHistoryNotifier extends ClipHistoryNotifier {
  @override
  Future<ClipHistoryState> build() => Completer<ClipHistoryState>().future;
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
    bool pending = false,
    Size viewport = const Size(1200, 800),
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clipHistoryNotifierProvider.overrideWith(
            pending
                ? _PendingHistoryNotifier.new
                : () => _SeededHistoryNotifier(
                      items.isEmpty ? _defaultSeed : items,
                    ),
          ),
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

  testWidgets('the panel is ONE Paste-style strip with a type band per card',
      (tester) async {
    await pumpPanel(tester);

    // 2026-10: the 置顶/今天/近期 group rows are gone — one continuous flow.
    expect(find.byType(QCopySectionHeader), findsNothing);

    // Every card shares ONE row: a stacked-group layout would put the later
    // groups at a different y.
    final tops = [
      for (final hash in ['p1', 'p2', 'r1', 'r2'])
        tester.getRect(find.byKey(Key('summary_card_$hash'))).top,
    ];
    expect(tops.every((top) => (top - tops.first).abs() < 1), isTrue,
        reason: 'one horizontal strip, not one row per group');

    // AC11: the cards take the panel body height (Paste's tall cards). Three
    // stacked rows at this viewport left each card ~150px short.
    final card = tester.getRect(find.byKey(const Key('summary_card_p1')));
    expect(card.height, greaterThan(300),
        reason: 'the strip fills the body, so a card reads like Paste');

    // The band names the clip type — the header stripe Paste cards lead with.
    expect(
      find.descendant(
        of: find.byKey(const Key('summary_card_p1')),
        matching: find.text('Text'),
      ),
      findsOneWidget,
    );
  });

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

  testWidgets('Esc 收起后再次召唤，←/→ 仍然生效 (2026-10)', (tester) async {
    // 第二次召唤是全新挂载（生产里收起时路由也被 pop）， FocusManager 里
    // 残留的焦点状态会吞掉新页面的 autofocus —— 键盘契约必须显式回到
    // 面板上，而不是依赖 autofocus。
    var closed = 0;
    await pumpPanel(tester, onClose: () => closed++);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(selectedAt(tester, 'p2'), isTrue);

    // Esc：真正的 dismiss 路径（stripVisible=false、焦点释放）。
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(closed, 1);

    // 重新召唤 = 全新挂载。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await pumpPanel(tester, onClose: () => closed++);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(selectedAt(tester, 'p1'), isTrue, reason: '重新召唤光标回到第一张');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(selectedAt(tester, 'p2'), isTrue,
        reason: '第二次召唤 ←/→ 必须仍然生效');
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

    // The card flow is the ONLY ListView in the panel (2026-10-31 lazy
    // rebuild): pinning the scrollable to summary_card_c0's ancestors no
    // longer works — c0 scrolls OUT of the lazy viewport and stops being
    // built, so the ancestor finder resolves empty mid-test. ListView is a
    // stateless shell; the state lives on its inner Scrollable.
    final scrollable = find
        .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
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

  testWidgets('Esc closes the panel through onClose (AC12)', (tester) async {
    var closed = 0;
    await pumpPanel(tester, onClose: () => closed++);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    // The dismissal waits out the 280ms slide-out before calling onClose.
    await tester.pump(const Duration(milliseconds: 300));
    expect(closed, 1);
  });

  // 2027-01-01 用户报告「按键无反应」取证出的契约洞：搜索无结果时
  // cards 为空，旧写法把 Esc 也一并吞掉 —— 条收不掉，只能点窗外让 blur
  // 收走。Esc 必须先于一切数据守卫。
  testWidgets('Esc still closes on the no-results screen', (tester) async {
    var closed = 0;
    await pumpPanel(tester, onClose: () => closed++);

    await tester.enterText(find.byType(TextField), 'zzz-no-match');
    // The notifier debounces the query by 200ms before filtering.
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(SummaryCard), findsNothing,
        reason: '前置：搜索确实过滤到零张卡');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    expect(closed, 1);
  });

  testWidgets('Esc still closes while the history is loading', (tester) async {
    var closed = 0;
    await pumpPanel(tester, onClose: () => closed++, pending: true);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    expect(closed, 1, reason: 'loading 态 valueOrNull 为 null，Esc 不该被吞');
  });

  // 2027-01-01 用户要求：条内按配置的搜索快捷键（默认 Ctrl+F）焦点进
  // 搜索框 —— 与主窗 ShellScaffold 的 SearchShortcut 同一契约；主窗那层
  // 对非 rail 路由有意忽略，条内自己接。
  testWidgets('the configured search shortcut focuses the search field',
      (tester) async {
    await pumpPanel(tester);

    final field =
        tester.widget<TextField>(find.byType(TextField)).focusNode;
    expect(FocusManager.instance.primaryFocus, isNot(field),
        reason: '前置：初始焦点在面板节点上');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(FocusManager.instance.primaryFocus, field,
        reason: 'Ctrl+F 后光标进搜索框，直接打字过滤');
  });

  testWidgets('the shortcut follows 设置 → 快捷键 → 搜索剪贴板, not a hardcoded key',
      (tester) async {
    searchHotkeySetting.value = 'ctrl+g';
    addTearDown(() => searchHotkeySetting.value = searchHotkeyAccelerator);
    await pumpPanel(tester);

    final field =
        tester.widget<TextField>(find.byType(TextField)).focusNode;

    // 旧默认键不再触发。
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNot(field),
        reason: '设置改成 ctrl+g 后 Ctrl+F 不再进搜索框');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, field);
  });

  testWidgets('the search field shows the live shortcut keycap chip',
      (tester) async {
    await pumpPanel(tester);
    expect(find.byType(QCopyKeyHint), findsOneWidget);
    // 默认非 macOS 键帽。
    expect(find.text('Ctrl'), findsOneWidget);
    expect(find.text('F'), findsOneWidget);
  });

  testWidgets('Esc 滑出途中重新召唤时，旧收起定时器不再关掉新条', (tester) async {
    const stripChannel = MethodChannel('com.qcopy.desktop/strip');
    const wmChannel = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(stripChannel, (call) async {
      if (call.method == 'prepareStrip') {
        return <String, Object>{
          'wasVisible': true,
          'x': 0.0, 'y': 720.0, 'width': 1920.0, 'height': 320.0,
          'savedX': 10.0, 'savedY': 10.0,
          'savedWidth': 1280.0, 'savedHeight': 800.0,
        };
      }
      return true;
    });
    messenger.setMockMethodCallHandler(wmChannel, (call) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(stripChannel, null);
      messenger.setMockMethodCallHandler(wmChannel, null);
      panelWindowSession.stripVisible.value = false;
    });

    var closed = 0;
    await pumpPanel(tester, onClose: () => closed++);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 280ms 滑出未走完，用户重新按热键召唤：generation 被推进。
    expect(await panelWindowSession.prepareBottomStrip(), isTrue);
    await tester.pump(const Duration(milliseconds: 300));

    expect(closed, 0,
        reason: '中途已被重新召唤，旧的 Esc 滑出定时器不得再触发 onClose 藏掉新条');
    await panelWindowSession.restore();
  });
}
