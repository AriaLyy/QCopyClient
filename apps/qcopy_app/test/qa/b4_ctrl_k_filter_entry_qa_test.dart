// QA independent probe — B4 follow-up (2026-11): with the type-filter
// dropdown removed from the shell band (desktop / tablet chat pane), type
// filtering must still be REACHABLE. The product answer is the Ctrl+K
// summary panel's type tabs (全部 / 文本 / 图片 / 文件 / 收藏 / 新建片段).
//
// This probe validates that entry on its own — it never touches the
// assistant page, so it cannot be satisfied by an assistant-page artefact:
//
//   ① the `Routes.history` surface (`HistoryPopupPage`) renders the summary
//      panel with all six type tabs while the shell is in desktop / tablet
//      mode (the bands that lost the dropdown);
//   ② the tabs are a WORKING filter, not decoration: 文件 narrows the card
//      flow to file clips, 文本 to text clips, 全部 restores everything;
//   ③ 收藏 narrows to pinned clips and 新建片段 shows its empty placeholder;
//   ④ the panel itself needs no AppBar / no assistant filter anchor, so the
//      shell band keeps its chrome-free chat pane.
//
// Scope note: the OS-level hotkey (ctrl+k / ⌘k) is registered through
// `hotkey_manager` and dispatched as a window intent, which a widget test
// cannot press. This probe therefore asserts the surface the hotkey
// dispatches to (`Routes.history` → `HistoryPopupPage`) plus the accelerator
// constant's key, and documents the OS hop as out of scope.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/desktop_providers.dart'
    show kHistoryHotkeyAccelerator;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/features/history/popup/history_popup_page.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Seeded history (the panel reads the clip-history notifier, not the
// assistant stream — deliberately a different source of truth)
// ---------------------------------------------------------------------------

final int _now = DateTime.now().millisecondsSinceEpoch;

RecentItem _item(
  String hash,
  ClipItemType type,
  String payload, {
  bool pinned = false,
  int ageMs = 0,
}) =>
    RecentItem(
      dedupHash: hash,
      type: type,
      payload: payload,
      serverTs: _now - ageMs,
      clientTs: _now - ageMs,
      pinned: pinned,
      sourceDevice: 'win-pc',
      sourceApp: 'watcher',
    );

final _seed = <RecentItem>[
  _item('t1', ClipItemType.text, 'quarterly report', ageMs: 1000),
  _item('f1', ClipItemType.fileLarge, 'report.zip', ageMs: 2000),
  _item('i1', ClipItemType.image, 'screenshot.png', ageMs: 3000),
  _item('p1', ClipItemType.text, 'pinned note', pinned: true, ageMs: 4000),
];

class _SeededHistoryNotifier extends ClipHistoryNotifier {
  _SeededHistoryNotifier(this._items);

  final List<RecentItem> _items;

  @override
  Future<ClipHistoryState> build() async => ClipHistoryState(items: _items);
}

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

Future<void> _pumpPanel(
  WidgetTester tester, {
  QCopyShellMode shellMode = QCopyShellMode.desktop,
  double width = 1200,
  double height = 800,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        clipHistoryNotifierProvider
            .overrideWith(() => _SeededHistoryNotifier(_seed)),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        // The real `Routes.history` surface (what the Ctrl+K intent routes
        // to), mounted under the shell band whose chat pane lost the filter.
        home: QCopyShellScope(
          mode: shellMode,
          child: const HistoryPopupPage(),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// True when the card for [hash] is mounted in the flow.
bool _hasCard(WidgetTester tester, String hash) =>
    find.byKey(Key('summary_card_$hash')).evaluate().isNotEmpty;

void main() {
  // =========================================================================
  // ① The shell-band filter entry exists
  // =========================================================================

  group('B4-QA CK ① Ctrl+K panel is the shell band\'s type-filter entry', () {
    testWidgets('desktop shell band: the Routes.history surface renders the '
        'summary panel with all six type tabs', (tester) async {
      await _pumpPanel(tester);

      expect(find.byKey(const Key('summary_panel')), findsOneWidget,
          reason: 'the Ctrl+K surface must mount on the shell band');

      final l10n = AppLocalizations.of(
        tester.element(find.byType(HistoryPopupPage)),
      )!;

      // Every tab the requirement names, by contract key + visible label.
      for (final entry in <String, String>{
        'all': l10n.filterAll,
        'text': l10n.filterText,
        'image': l10n.filterImage,
        'file': l10n.filterFile,
        'favorite': l10n.panelTabFavorite,
        'snippet': l10n.panelTabNewSnippet,
      }.entries) {
        final tab = find.byKey(Key('summary_tab_${entry.key}'));
        expect(tab, findsOneWidget, reason: '缺 ${entry.key} tab');
        expect(
          find.descendant(of: tab, matching: find.text(entry.value)),
          findsOneWidget,
          reason: '${entry.key} tab must be labelled "${entry.value}"',
        );
      }

      // The panel is a bottom sheet-like surface, not chat chrome: no AppBar
      // and — crucially — no resurrected assistant filter anchor.
      expect(find.byType(AppBar), findsNothing);
      expect(find.byKey(const Key('assistant_filter_toggle')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tablet shell band: the same filter entry is available',
        (tester) async {
      await _pumpPanel(
        tester,
        shellMode: QCopyShellMode.tablet,
        width: 900,
      );

      for (final name in const [
        'all',
        'text',
        'image',
        'file',
        'favorite',
        'snippet',
      ]) {
        expect(find.byKey(Key('summary_tab_$name')), findsOneWidget,
            reason: 'tablet: tab $name missing');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Ctrl+K accelerator still targets the K key', (tester) async {
      // ctrl+k (Windows) / ⌘k (macOS) — host-dependent prefix, fixed key.
      expect(kHistoryHotkeyAccelerator.toLowerCase(), endsWith('+k'));
    });
  });

  // =========================================================================
  // ② The tabs actually narrow the flow (a working filter, not decoration)
  // =========================================================================

  group('B4-QA CK ② type tabs really filter', () {
    testWidgets('文件 → file clip only; 文本 → text clips only; 全部 restores '
        'everything', (tester) async {
      await _pumpPanel(tester);

      // Baseline: every seeded clip is on the flow.
      for (final hash in const ['t1', 'f1', 'i1', 'p1']) {
        expect(_hasCard(tester, hash), isTrue, reason: '$hash under 全部');
      }

      await tester.tap(find.byKey(const Key('summary_tab_file')));
      await tester.pump();
      expect(_hasCard(tester, 'f1'), isTrue, reason: '文件 tab keeps the file');
      expect(_hasCard(tester, 't1'), isFalse, reason: '文件 tab drops text');
      expect(_hasCard(tester, 'i1'), isFalse, reason: '文件 tab drops images');

      await tester.tap(find.byKey(const Key('summary_tab_text')));
      await tester.pump();
      expect(_hasCard(tester, 't1'), isTrue);
      expect(_hasCard(tester, 'p1'), isTrue, reason: 'pinned text is text too');
      expect(_hasCard(tester, 'f1'), isFalse);

      await tester.tap(find.byKey(const Key('summary_tab_image')));
      await tester.pump();
      expect(_hasCard(tester, 'i1'), isTrue);
      expect(_hasCard(tester, 't1'), isFalse);

      await tester.tap(find.byKey(const Key('summary_tab_all')));
      await tester.pump();
      for (final hash in const ['t1', 'f1', 'i1', 'p1']) {
        expect(_hasCard(tester, hash), isTrue, reason: '$hash restored by 全部');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('收藏 → pinned clips; 新建片段 → its placeholder',
        (tester) async {
      await _pumpPanel(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(HistoryPopupPage)),
      )!;

      await tester.tap(find.byKey(const Key('summary_tab_favorite')));
      await tester.pump();
      expect(_hasCard(tester, 'p1'), isTrue);
      expect(_hasCard(tester, 't1'), isFalse);

      await tester.tap(find.byKey(const Key('summary_tab_snippet')));
      await tester.pump();
      expect(find.text(l10n.panelSnippetEmptyTitle), findsOneWidget,
          reason: '新建片段 is an honest empty state, not a fake card');
      expect(tester.takeException(), isNull);
    });
  });
}
