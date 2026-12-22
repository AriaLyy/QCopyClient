// ShellNavRail widget tests — capability coverage per rail band (2026-11).
//
// Background: B4 removed the assistant page's AppBar on every rail band, so
// the rail inherited search / settings / connection state. The icon rail
// (`QCopyShellMode.iconRail`, the 480–640 narrow desktop window) renders a
// 72px strip that used to collapse ALL of it away: no search entry, no
// connection dot, no sync status. These tests pin the repaired contract:
//
//   collapsed (iconRail): search icon button → same SmartDialog panel,
//                         brand-row 8px connection dot, bottom status-glyph
//                         button whose tooltip / dialog carries the
//                         syncStatusLine copy;
//   expanded (tablet / desktop): the full field with its `Ctrl K` badge and
//                         the pinned status line — pixel-identical to before;
//   neither band renders a second status dot (B3: exactly one brand-row dot,
//   exactly one status entry).
library;

import 'dart:async';
import 'dart:ui' show SemanticsFlag;

// `ConnectionState` names two different types (Flutter's async wrapper vs the
// kernel's connection lifecycle); the rail speaks the kernel one.
import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/sync_providers.dart' show syncLocalStoreProvider;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_file_categories.dart';
import 'package:qcopy_app/core/shell/shell_nav_rail.dart';
import 'package:qcopy_app/core/shell/shell_pairing_card.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/shell/shell_scrim.dart';
import 'package:qcopy_app/core/shell/shell_sync_status.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart'
    show QCopyKeyHint;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show liveConnectionStatusProvider;
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Test double — the notifier behind the search panel reads the local cache;
// the rail tests never exercise data, so an empty store is enough.
// ---------------------------------------------------------------------------

class _EmptyLocalStore implements LocalStore {
  @override
  Future<void> close() async {}

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<List<RecentItem>> getRecent(int limit) async => const [];

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<void> upsert(RecentItem record) async {}
}

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

double _railWidthFor(QCopyShellMode mode) => switch (mode) {
      QCopyShellMode.iconRail => QCopyShellDimens.railIconWidth,
      QCopyShellMode.tablet => QCopyShellDimens.railTabletWidth,
      QCopyShellMode.desktop => QCopyShellDimens.railDesktopWidth,
      QCopyShellMode.none || QCopyShellMode.mobile =>
        QCopyShellDimens.railDesktopWidth,
    };

/// Pumps the rail standalone inside a shell scope.
///
/// [statuses] replaces the kernel connection snapshot so the online / offline
/// mapping can be asserted deterministically. [topRoute] is the route the
/// rail is told sits on top (it decides the selected tab and, on /files,
/// whether the category sub-tree expands).
Future<void> _pumpRail(
  WidgetTester tester, {
  required QCopyShellMode mode,
  String topRoute = Routes.assistant,
  Stream<ConnectionStatus>? statuses,
  List<Override> overrides = const [],
}) async {
  final width = _railWidthFor(mode);
  tester.view.physicalSize = Size(width + 400, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final routeListenable = ValueNotifier<String?>(topRoute);
  addTearDown(routeListenable.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // 2026-10 (需求 2): the rail's count badges are gone — chatCount /
        // fileCount were deleted with them, so the store is the only data
        // seam these tests still need to pin.
        syncLocalStoreProvider.overrideWithValue(_EmptyLocalStore()),
        if (statuses != null)
          liveConnectionStatusProvider.overrideWith((ref) => statuses),
        ...overrides,
      ],
      child: MaterialApp(
        // Production shell theme — bare MaterialApp falls back to the Roboto
        // family, which the test runner substitutes with ~1em-wide glyphs.
        theme: QCopyTheme.desktopLightTheme,
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        // The search panel / status popup are SmartDialogs — same host the
        // app shell mounts.
        navigatorObservers: [FlutterSmartDialog.observer],
        builder: FlutterSmartDialog.init(),
        home: Scaffold(
          body: QCopyShellScope(
            mode: mode,
            child: ShellNavRail(
              mode: mode,
              routeListenable: routeListenable,
              topRouteName: () => topRoute,
              navigatorKey: GlobalKey<NavigatorState>(),
              width: width,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(ShellNavRail)))!;

void main() {
  // The rail carries metric-sensitive intrinsic widgets (the pairing card's
  // verify chip + 16-hex fingerprint). The default widget-test font draws
  // every glyph ~1em wide, which overflows any narrow band regardless of
  // production truth — load the bundled MiSans/JetBrains Mono so layout
  // checks run on the metrics the desktop shell actually ships.
  setUpAll(() async {
    Future<void> load(String family, List<String> assets) async {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }

    await load('MiSans', [
      'assets/fonts/MiSans-Regular.ttf',
      'assets/fonts/MiSans-Medium.ttf',
      'assets/fonts/MiSans-Demibold.ttf',
    ]);
    await load('JetBrains Mono', [
      'assets/fonts/JetBrainsMono-Regular.ttf',
      'assets/fonts/JetBrainsMono-Medium.ttf',
    ]);
  });

  group('collapsed icon rail keeps every capability the AppBar lost', () {
    testWidgets('search: the field degrades to a keyed icon button that '
        'carries the tooltip + Semantics contract', (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);
      final l10n = _l10n(tester);

      // Contract key is shared with the expanded field: same entry, only the
      // chrome shrinks.
      expect(find.byKey(const Key('shell_search_field')), findsOneWidget);
      expect(find.byIcon(Icons.search), findsOneWidget,
          reason: 'collapsed search is an icon button (Icons.search)');

      // No placeholder / shortcut caps — there is no room for copy in 72px.
      expect(find.text(l10n.shellSearchPlaceholder), findsNothing);
      expect(find.byType(QCopyKeyHint), findsNothing);

      // The affordance is still announced: tooltip + Semantics button.
      expect(find.byTooltip(l10n.assistantSearchTooltip), findsOneWidget,
          reason: 'a collapsed icon needs the tooltip to be discoverable');

      final handle = tester.ensureSemantics();
      final node = tester.getSemantics(
        find.bySemanticsLabel(l10n.assistantSearchTooltip),
      );
      expect(node.getSemanticsData().hasFlag(SemanticsFlag.isButton), isTrue);
      handle.dispose();
    });

    testWidgets('connection state: the brand row owns exactly one 8px dot',
        (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);

      expect(find.byKey(const Key('shell_brand_row')), findsOneWidget);
      final dot = find.byKey(const Key('shell_status_dot'));
      expect(dot, findsOneWidget,
          reason: 'B3 on the icon rail: the rail brand row owns the dot — '
              'this band has no AppBar dot either, so without it the '
              '480–640 window shows no connection state at all');
      expect(tester.getSize(dot), const Size(8, 8));
    });

    testWidgets('sync status: a status-glyph button (no second dot) keeps the '
        'line reachable', (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);
      final l10n = _l10n(tester);

      expect(find.byKey(const Key('shell_sync_status_button')), findsOneWidget,
          reason: 'the collapsed band must keep sync status reachable');
      // Same copy the expanded rail prints, carried by the tooltip.
      expect(find.byTooltip(l10n.syncStatusLine(0, 1)), findsOneWidget,
          reason: 'session seam not overridden → offline → 0 online, 1 offline');
      // No second status line / dot: the expanded row is the thing that is
      // collapsed away, replaced (not duplicated) by the glyph button.
      expect(find.byType(ShellSyncStatus), findsNothing);
      expect(find.byKey(const Key('shell_sync_status')), findsNothing);

      // The glyph is a status icon, never another dot.
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
    });

    testWidgets('the collapsed rail renders exactly ONE dot — a duplicate '
        'circle anywhere would read as a 4th status indicator',
        (tester) async {
      // QA review (2026-11 follow-up): asserting the KEY alone cannot catch a
      // second, unkeyed decorative dot. Count every 8×8 circle decoration in
      // the rendered rail instead, so "brand row 1 dot + bottom status GLYPH"
      // is enforced by shape, not by naming discipline.
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);

      final circles = <Size>[];
      for (final element in find.byType(Container).evaluate()) {
        final decoration = (element.widget as Container).decoration;
        if (decoration is! BoxDecoration ||
            decoration.shape != BoxShape.circle) {
          continue;
        }
        final renderObject = element.renderObject;
        if (renderObject is! RenderBox || !renderObject.hasSize) continue;
        circles.add(renderObject.size);
      }

      expect(circles, hasLength(1),
          reason: 'exactly one dot on the collapsed band (found '
              '${circles.length}: $circles) — the sync entry must stay an '
              'icon, never a second circle');
      expect(circles.single, const Size(8, 8),
          reason: 'the brand dot keeps the shared 8×8 size');
    });

    testWidgets('the collapsed strip still hides the expanded-only chrome',
        (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);

      expect(find.byType(ShellPairingCard), findsNothing);
      // Nav entries + settings survive (B4: the rail owns them).
      expect(find.byKey(const Key('shell_nav_chat')), findsOneWidget);
      expect(find.byKey(const Key('shell_nav_files')), findsOneWidget);
      expect(find.byKey(const Key('shell_nav_settings')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the icon rail lays out clean at the 480–640 band width',
        (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull,
          reason: 'no overflow from the added dot / search / status entries');
      // Everything stays inside the 72px strip.
      for (final key in const [
        Key('shell_search_field'),
        Key('shell_status_dot'),
        Key('shell_sync_status_button'),
      ]) {
        final rect = tester.getRect(find.byKey(key));
        expect(rect.left, greaterThanOrEqualTo(0.0), reason: '$key left edge');
        expect(rect.right, lessThanOrEqualTo(QCopyShellDimens.railIconWidth),
            reason: '$key right edge inside the 72px rail (got $rect)');
      }
    });
  });

  group('collapsed entries behave like their expanded counterparts', () {
    testWidgets('the search icon opens the SAME SmartDialog panel',
        (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);

      expect(find.byKey(const Key('assistant_search_field')), findsNothing,
          reason: 'the panel is closed at rest');
      await tester.tap(find.byKey(const Key('shell_search_field')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('assistant_search_field')), findsOneWidget,
          reason: 'collapsed search reuses _openSearchPanel — one panel for '
              'rail, AppBar and Ctrl+K');

      await tester.tap(find.byKey(const Key('assistant_search_dialog_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant_search_field')), findsNothing);
    });

    testWidgets('the status glyph shows the sync-status line in a dialog',
        (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);
      final l10n = _l10n(tester);
      final line = l10n.syncStatusLine(0, 1);

      await tester.tap(find.byKey(const Key('shell_sync_status_button')));
      await tester.pumpAndSettle();
      expect(find.text(line), findsOneWidget,
          reason: 'tap carries the exact expanded-rail copy, so a pointer '
              'without hover can still read the status');

      // Dismissal is driven by the animation ticker this test pumps, so the
      // returned future is NOT awaited (awaiting it before pumping deadlocks).
      unawaited(SmartDialog.dismiss());
      await tester.pumpAndSettle();
      expect(find.text(line), findsNothing);
    });

    testWidgets('the brand dot follows the live connection state',
        (tester) async {
      await _pumpRail(
        tester,
        mode: QCopyShellMode.iconRail,
        statuses: Stream<ConnectionStatus>.value(
          const ConnectionStatus(state: ConnectionState.online),
        ),
      );
      await tester.pump();

      final dot = tester.widget<Container>(
        find.byKey(const Key('shell_status_dot')),
      );
      final decoration = dot.decoration! as BoxDecoration;
      final expected = QCopyTheme.statusColor(
        ConnectionStatusColor.online,
        Theme.of(tester.element(find.byType(ShellNavRail))).brightness,
      );
      expect(decoration.color, expected,
          reason: 'the collapsed dot uses the same status colour mapping as '
              'the expanded brand row');

      // The bottom entry follows the same snapshot (online glyph + copy).
      expect(find.byIcon(Icons.cloud_done_outlined), findsOneWidget);
      expect(
          find.byTooltip(_l10n(tester).syncStatusLine(1, 0)), findsOneWidget);
    });
  });

  group('expanded rail is untouched (tablet / desktop)', () {
    for (final mode in const [
      QCopyShellMode.tablet,
      QCopyShellMode.desktop,
    ]) {
      testWidgets('$mode: full search field + Ctrl K badge + pinned status '
          'line, and no collapsed-only entries', (tester) async {
        await _pumpRail(tester, mode: mode);
        final l10n = _l10n(tester);

        // Search: the real field, not an icon button.
        expect(find.byKey(const Key('shell_search_field')), findsOneWidget);
        expect(find.text(l10n.shellSearchPlaceholder), findsOneWidget);
        expect(find.byType(QCopyKeyHint), findsOneWidget,
            reason: 'the ⌘K / Ctrl K caps only exist in the expanded field');
        expect(find.byTooltip(l10n.assistantSearchTooltip), findsNothing,
            reason: 'expanded field reads its own placeholder — no tooltip');

        // Connection dot stays in the brand row (B3), exactly one.
        expect(find.byKey(const Key('shell_status_dot')), findsOneWidget);

        // Sync status: the pinned line, not the collapsed glyph button.
        expect(find.byType(ShellSyncStatus), findsOneWidget);
        expect(find.byKey(const Key('shell_sync_status')), findsOneWidget);
        expect(find.byKey(const Key('shell_sync_status_button')), findsNothing);

        // Expanded-only chrome still present.
        expect(find.byType(ShellPairingCard), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  // -------------------------------------------------------------------------
  // 液态玻璃 B (2026-12, B-final 侧栏): the counts are BACK on the expanded
  // bands — the 文件 row carries the 全部内容 count and 已收藏 its own
  // (kit `.cnt`, live from the file list state). The collapsed icon dock
  // still hides them (64px has no room), and the queue badge keeps its own
  // tri-state contract (its group below).
  // -------------------------------------------------------------------------
  group('nav-row counts follow the B-final sidebar', () {
    for (final mode in const [
      QCopyShellMode.tablet,
      QCopyShellMode.desktop,
    ]) {
      testWidgets('$mode: 文件 / 已收藏 rows carry live counts', (tester) async {
        await _pumpRail(tester, mode: mode);

        final texts = tester
            .widgetList<Text>(find.descendant(
              of: find.byType(ShellNavRail),
              matching: find.byType(Text),
            ))
            .map((t) => t.data ?? '')
            .toList();
        final numbers =
            texts.where((data) => RegExp(r'^\d+$').hasMatch(data));
        // 文件 + 已收藏 = two live counts (harness store is empty → 0).
        expect(numbers.length, greaterThanOrEqualTo(2),
            reason: 'B-final sidebar: the 文件 / 已收藏 rows show counts');

        // The tab entries themselves survive with their counts.
        expect(find.byKey(const Key('shell_nav_chat')), findsOneWidget);
        expect(find.byKey(const Key('shell_nav_files')), findsOneWidget);
        expect(find.byKey(const Key('shell_nav_favorites')), findsOneWidget);
        expect(find.byKey(const Key('shell_nav_settings')), findsOneWidget);
      });
    }

    testWidgets('iconRail: counts stay hidden on the 64px dock',
        (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);

      final texts = tester
          .widgetList<Text>(find.descendant(
            of: find.byType(ShellNavRail),
            matching: find.byType(Text),
          ))
          .map((t) => t.data ?? '')
          .toList();
      expect(
        texts.where((data) => RegExp(r'^\d+$').hasMatch(data)),
        isEmpty,
        reason: 'collapsed dock: no room for counts — the badge (tri-state) '
            'is the only numeric affordance, and it is absent at 0/0',
      );
    });
  });

  // -------------------------------------------------------------------------
  // 2026-12 用户指令「将已收藏提到和文件同级别的菜单位置」: 已收藏 leaves
  // the 文件 sub-tree and becomes a rail tab of its own. The sub-tree it
  // left keeps the four content categories only.
  // -------------------------------------------------------------------------
  group('已收藏 is a top-level tab, a peer of 文件', () {
    test('the /favorites route and the favorites tab map onto each other', () {
      expect(shellTabForRoute(Routes.favorites), ShellTab.favorites);
      expect(routeForShellTab(ShellTab.favorites), Routes.favorites);
    });

    testWidgets('expanded rail: 聊天 / 文件 / 已收藏 … 设置, in that order',
        (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.desktop);

      final favorites = find.byKey(const Key('shell_nav_favorites'));
      expect(favorites, findsOneWidget);
      expect(
        find.descendant(of: favorites, matching: find.text('Favorites')),
        findsOneWidget,
        reason: 'the entry reads 已收藏 / Favorites as a tab of its own',
      );

      double top(String tab) =>
          tester.getTopLeft(find.byKey(Key('shell_nav_$tab'))).dy;
      expect(top('chat'), lessThan(top('files')));
      expect(top('files'), lessThan(top('favorites')));
      expect(top('favorites'), lessThan(top('settings')));
    });

    testWidgets('the 文件 sub-tree keeps the four content categories only',
        (tester) async {
      await _pumpRail(tester,
          mode: QCopyShellMode.desktop, topRoute: Routes.files);

      for (final category in ['all', 'image', 'text', 'file']) {
        expect(find.byKey(Key('file_nav_$category')), findsOneWidget);
      }
      expect(
        find.byKey(const Key('file_nav_favorite')),
        findsNothing,
        reason: '已收藏 moved out of the sub-tree — it is a rail tab now',
      );
    });

    testWidgets('on /favorites the tab is selected and no sub-tree expands',
        (tester) async {
      await _pumpRail(tester,
          mode: QCopyShellMode.desktop, topRoute: Routes.favorites);

      expect(_isSelected(tester, ShellTab.favorites), isTrue);
      expect(_isSelected(tester, ShellTab.files), isFalse);
      expect(find.byType(ShellFileCategories), findsNothing);
    });

    testWidgets('the 72px icon rail still shows the 已收藏 entry',
        (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.iconRail);

      expect(find.byKey(const Key('shell_nav_favorites')), findsOneWidget);
    });
  });

  // 2026-10-25: a page-level half-screen popup dims the whole window, but the
  // rail is a sibling of the Navigator — the page's scrim stops at the
  // divider, so the rail paints the matching segment over itself while a
  // popup holds the handle.
  group('the rail carries its segment of a page popup scrim', () {
    testWidgets('no handle = no segment', (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.desktop);
      expect(find.byKey(const Key('shell_rail_scrim')), findsNothing);
    });

    testWidgets('the segment covers the rail column and taps back to the page',
        (tester) async {
      var closed = 0;
      await _pumpRail(
        tester,
        mode: QCopyShellMode.desktop,
        overrides: [
          shellScrimProvider.overrideWith(
            (ref) => ShellScrim(onTap: () => closed++),
          ),
        ],
      );

      final segment = find.byKey(const Key('shell_rail_scrim'));
      expect(segment, findsOneWidget);
      final rect = tester.getRect(segment);
      expect(rect.left, 0.0);
      expect(rect.width, closeTo(QCopyShellDimens.railDesktopWidth, 1));
      expect(rect.height, 800.0, reason: 'rail 全高压暗，不留亮边');

      await tester.tap(segment, warnIfMissed: false);
      await tester.pump();
      expect(closed, 1, reason: '点 rail 那格 = 页面的关闭动作');
    });
  });

  group('queue tab + badge tri-state (2026-12 同步大小限制 / AC-12)', () {
    testWidgets('expanded rail: the queue tab sits between favorites and '
        'settings with its localized label', (tester) async {
      await _pumpRail(tester, mode: QCopyShellMode.desktop);
      final l10n = _l10n(tester);

      final queue = find.byKey(const Key('shell_nav_queue'));
      expect(queue, findsOneWidget);
      expect(find.text(l10n.shellTabQueue), findsOneWidget);

      // Order contract (arch §3.5): favorites → queue → settings.
      double dy(Key key) => tester.getRect(find.byKey(key)).center.dy;
      expect(dy(const Key('shell_nav_favorites')), lessThan(dy(const Key('shell_nav_queue'))));
      expect(dy(const Key('shell_nav_queue')), lessThan(dy(const Key('shell_nav_settings'))));
    });

    testWidgets('pending > 0 renders the amber count pill', (tester) async {
      final controller = _seededQueue(pending: 2);
      addTearDown(controller.dispose);
      await _pumpRail(tester, mode: QCopyShellMode.desktop,
          overrides: [transferQueueControllerProvider.overrideWithValue(controller)]);

      expect(find.byKey(const Key('shell_queue_badge')), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('no pending but confirmed > 0 renders the primary '
        'N-transfers badge', (tester) async {
      final controller = _seededQueue(active: 3);
      addTearDown(controller.dispose);
      await _pumpRail(tester, mode: QCopyShellMode.desktop,
          overrides: [transferQueueControllerProvider.overrideWithValue(controller)]);

      final l10n = _l10n(tester);
      expect(find.byKey(const Key('shell_queue_badge')), findsOneWidget);
      expect(find.text(l10n.queueBadgeActive(3)), findsOneWidget);
    });

    testWidgets('an empty queue renders no badge at all', (tester) async {
      final controller = _seededQueue();
      addTearDown(controller.dispose);
      await _pumpRail(tester, mode: QCopyShellMode.desktop,
          overrides: [transferQueueControllerProvider.overrideWithValue(controller)]);

      expect(find.byKey(const Key('shell_queue_badge')), findsNothing);
    });

    testWidgets('the 72px icon rail keeps the queue entry and its badge '
        '(overlay on the icon)', (tester) async {
      final controller = _seededQueue(pending: 1);
      addTearDown(controller.dispose);
      await _pumpRail(tester, mode: QCopyShellMode.iconRail,
          overrides: [transferQueueControllerProvider.overrideWithValue(controller)]);

      expect(find.byKey(const Key('shell_nav_queue')), findsOneWidget);
      expect(find.byKey(const Key('shell_queue_badge')), findsOneWidget);
      // The badge overlays the icon INSIDE the collapsed entry.
      final item = tester.getRect(find.byKey(const Key('shell_nav_queue')));
      final badge = tester.getRect(find.byKey(const Key('shell_queue_badge')));
      expect(item.contains(badge.center), isTrue);
    });

    // 2026-12-08 装机反馈「提示数字大小异常」：badge Container 带
    // alignment:center 时，落在有界约束里（expanded 是行高 36 的 Row）会
    // 撑满父约束——胶囊变成整行高的竖条。这里锁死尺寸：badge 必须是
    // 紧凑胶囊，绝不跟随行高。
    testWidgets('the badge is a compact pill — never stretched to the '
        'nav row height', (tester) async {
      final controller = _seededQueue(pending: 1);
      addTearDown(controller.dispose);
      await _pumpRail(tester, mode: QCopyShellMode.desktop,
          overrides: [transferQueueControllerProvider.overrideWithValue(controller)]);

      final badge = tester.getRect(find.byKey(const Key('shell_queue_badge')));
      expect(badge.height, lessThan(QCopyShellDimens.railNavItemHeight),
          reason: 'badge 被行高约束撑满了（alignment+有界约束的 Container '
              '会扩展到最大约束）');
      expect(badge.height, lessThanOrEqualTo(22));
      // 行内垂直居中（Row 默认交叉轴居中）。
      final row = tester.getRect(find.byKey(const Key('shell_nav_queue')));
      expect((badge.center.dy - row.center.dy).abs(), lessThan(2.0));
    });

    testWidgets('the collapsed badge is a compact dot, not an icon-sized '
        'blob', (tester) async {
      final controller = _seededQueue(pending: 1);
      addTearDown(controller.dispose);
      await _pumpRail(tester, mode: QCopyShellMode.iconRail,
          overrides: [transferQueueControllerProvider.overrideWithValue(controller)]);

      final badge = tester.getRect(find.byKey(const Key('shell_queue_badge')));
      expect(badge.height, lessThanOrEqualTo(16),
          reason: '图标态 badge 是 15px 小圆点，不许撑到图标高度');
      expect(badge.width, lessThanOrEqualTo(20));
    });
  });
}

// ---------------------------------------------------------------------------
// Queue-controller doubles for the badge states
// ---------------------------------------------------------------------------

TransferQueueController _seededQueue({int pending = 0, int active = 0}) {
  final controller = TransferQueueController(
    repository: _NoopQueueRepository(),
    sendFile: (_) async => const SendResult(status: SendStatus.queuedOffline),
  );
  for (var i = 0; i < pending; i++) {
    controller.capture(QueuedTransfer(
      id: 'p$i',
      path: 'D:/x/p$i.zip',
      name: 'p$i.zip',
      sizeBytes: 9 * 1024 * 1024,
      capturedAtMs: 1765000000000 + i,
      status: QueuedTransferStatus.pending,
    ));
  }
  for (var i = 0; i < active; i++) {
    controller.capture(QueuedTransfer(
      id: 'a$i',
      path: 'D:/x/a$i.zip',
      name: 'a$i.zip',
      sizeBytes: 9 * 1024 * 1024,
      capturedAtMs: 1765000001000 + i,
      status: QueuedTransferStatus.pending,
    ));
    // Confirm against the queuedOffline fake: the row turns confirmed with
    // the runtime queued phase — the exact「N 传」source state.
    // ignore: discarded_futures
    controller.confirm('a$i');
  }
  return controller;
}

class _NoopQueueRepository implements TransferQueueRepository {
  @override
  Future<List<QueuedTransfer>> load() async => const [];

  @override
  Future<void> save(List<QueuedTransfer> rows) async {}
}

/// Whether the rail entry for [tab] declares itself selected — the
/// accessibility `selected` flag, i.e. the same value that paints its bar.
bool _isSelected(WidgetTester tester, ShellTab tab) {
  final semantics = find.ancestor(
    of: find.byKey(Key('shell_nav_${tab.name}')),
    matching: find.byType(Semantics),
  );
  return tester.widget<Semantics>(semantics.first).properties.selected ??
      false;
}
