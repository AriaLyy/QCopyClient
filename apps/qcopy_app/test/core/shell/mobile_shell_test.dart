// MobileShell — FR-3 phone glass shell gate tests (液态玻璃 B).
//
// The harness mirrors PRODUCTION wiring: the shell wraps the Navigator
// inside MaterialApp.builder. Every provider the shell touches is replaced
// by a synchronous double — under `flutter test`'s fake async a real file
// read or a live queue repository never completes and the suite hangs.
//
// Covers:
//   * chrome (kit `.mnav` / `.tabbar` / `.tbsearch`) on the tab routes;
//   * the iOS large-title capsule (kit `.mtitle`): hidden on a list page at
//     rest, revealed past 44px of scroll, always on chat / settings;
//   * tab taps = a flat route swap + AC-2 persistence, the droplet follows;
//   * settings keeps the chrome with no droplet; immersive routes drop it;
//   * AC-2 startup steer from the persisted tab;
//   * edge-to-edge: the chrome rides on the system insets;
//   * the hub pill's sheet is the route into Settings (the kit top row has
//     no settings glyph);
//   * the tri-state queue badge;
//   * the composer on the mobile shell (kit `.composer.mob`).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart'
    show isDesktopHostProvider;
import 'package:qcopy_app/core/glass/glass_prefs_repository.dart'
    show GlassPrefsRepository;
import 'package:qcopy_app/core/glass/glass_preset.dart' show GlassPreset;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/startup_gate.dart'
    show StartupGate, needsPairingProvider;
import 'package:qcopy_app/core/shell/mobile_shell.dart';
import 'package:qcopy_app/core/shell/mobile_tab_store.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/data/glass/glass_providers.dart'
    show glassPrefsRepositoryProvider;
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_input_bar.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_placeholders.dart'
    show MobileChatSkeleton;
import 'package:qcopy_app/features/assistant/widgets/assistant_search_dialog.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_app/presentation/shared/glass/aurora_background.dart'
    show AuroraBackground;
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart'
    show GlassBar, GlassOverlay;
import 'package:qcopy_app/presentation/shared/widgets/glass_skeleton.dart'
    show GlassSkeletonBlock;
import 'package:qcopy_sync/qcopy_sync.dart' as sync
    show ConnectionStatus, ConnectionState;

// ---------------------------------------------------------------------------
// Doubles
// ---------------------------------------------------------------------------

/// In-memory tab store (no I/O).
class _SyncTabStore extends MobileTabStore {
  _SyncTabStore(this.index)
      : super(resolveBaseDir: () async => throw StateError('no I/O in tests'));

  int index;
  final List<int> writes = [];

  @override
  Future<int> read() async => index;

  @override
  Future<void> write(int value) async {
    index = value;
    writes.add(value);
  }
}

/// Queue repository double seeding the persisted rows.
class _SeedRepo implements TransferQueueRepository {
  _SeedRepo(this.rows);

  final List<QueuedTransfer> rows;

  @override
  Future<List<QueuedTransfer>> load() async => rows;

  @override
  Future<void> save(List<QueuedTransfer> rows) async {}
}

QueuedTransfer _transfer(String id, QueuedTransferStatus status) =>
    QueuedTransfer(
      id: id,
      path: 'D:/x/$id.zip',
      name: '$id.zip',
      sizeBytes: 9 * 1024 * 1024,
      capturedAtMs: 1765000000000,
      status: status,
    );

/// Route-stack source for the shell: each probe page reports its route name
/// once mounted.
class _Tracker extends ChangeNotifier {
  String? _top;

  String? get top => _top;

  void set(String? name) {
    _top = name;
    notifyListeners();
  }
}

/// A blank page reporting its route to the tracker after its first frame.
class _Probe extends StatefulWidget {
  const _Probe(this.name, this.tracker, {this.scrollable = false});

  final String name;
  final _Tracker tracker;
  final bool scrollable;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.tracker.set(widget.name);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: widget.scrollable
          ? ListView.builder(
              key: Key('probe_list_${widget.name}'),
              itemCount: 60,
              itemBuilder: (_, i) => SizedBox(
                height: 40,
                child: Text('${widget.name} row $i'),
              ),
            )
          : Center(child: Text('PAGE:${widget.name}')),
    );
  }
}

const Key _pill = Key('mobile_hub_pill');
const Key _topSearch = Key('mobile_top_search');
const Key _settings = Key('mobile_settings_button');
const Key _fab = Key('mobile_search_fab');
const Key _capsuleTitle = Key('mobile_capsule_title');

/// The test app's localizations (for the stock sheet title).
AppLocalizations _l10nOf(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byKey(_pill)))!;

Finder _tab(int index) => find.byKey(ValueKey('mobile_tab_$index'));

/// The capsule title's TARGET opacity (the `AnimatedOpacity` widget value).
double _titleOpacity(WidgetTester tester) =>
    tester.widget<AnimatedOpacity>(find.byKey(_capsuleTitle)).opacity;

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('MobileTabStore', () {
    test('defaults to chat and roundtrips the tab index', () async {
      final temp = await Directory.systemTemp.createTemp('qcopy_mobile_tab');
      try {
        final store = MobileTabStore(resolveBaseDir: () async => temp);
        expect(await store.read(), 0, reason: 'unset file degrades to chat');
        await store.write(2);
        expect(await store.read(), 2, reason: 'AC-2 roundtrip');
        await store.write(9);
        expect(await store.read(), 3, reason: 'out-of-range clamps');
      } finally {
        await temp.delete(recursive: true);
      }
    });
  });

  group('mobileTabRoute', () {
    // The transition builder is driven by a test-owned controller — exactly
    // how the route drives it (an AnimatedBuilder per tick) — so the
    // contract under test (150ms, fade, ≤ 8px travel, reduced motion) is
    // independent of Navigator ticker timing.
    const page = SizedBox(key: Key('page'), width: 40, height: 40);

    Future<AnimationController> mount(
      WidgetTester tester, {
      bool reducedMotion = false,
    }) async {
      final route = mobileTabRoute(
        settings: const RouteSettings(name: '/probe'),
        builder: (_) => page,
      );
      final controller = AnimationController(
        vsync: tester,
        duration: route.transitionDuration,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reducedMotion),
            child: child!,
          ),
          home: Builder(
            builder: (context) => AnimatedBuilder(
              animation: controller,
              builder: (context, _) => route.buildTransitions(
                context,
                controller,
                kAlwaysDismissedAnimation,
                page,
              ),
            ),
          ),
        ),
      );
      return controller;
    }

    double opacityOf(WidgetTester tester) => tester
        .widget<Opacity>(
          find.ancestor(
              of: find.byKey(const Key('page')),
              matching: find.byType(Opacity)),
        )
        .opacity;

    double riseOf(WidgetTester tester) => tester
        .widget<Transform>(
          find.ancestor(
              of: find.byKey(const Key('page')),
              matching: find.byType(Transform)),
        )
        .transform
        .getTranslation()
        .y;

    testWidgets('is a 150ms ease-out fade with at most 8px of travel',
        (tester) async {
      final controller = await mount(tester);
      expect(controller.duration, const Duration(milliseconds: 150));
      expect(kMobileTabFadeDuration, const Duration(milliseconds: 150));

      controller.value = 0;
      await tester.pump();
      expect(opacityOf(tester), 0, reason: 'transparent on entry');
      expect(riseOf(tester), 8, reason: 'rises from 8px below');

      controller.value = 0.5;
      await tester.pump();
      expect(opacityOf(tester), inExclusiveRange(0, 1));
      expect(riseOf(tester), inExclusiveRange(0, 8));

      controller.value = 1;
      await tester.pump();
      expect(opacityOf(tester), 1);
      expect(riseOf(tester), 0);
    });

    testWidgets('reduced motion: the page lands with no fade at all (03 §9.3)',
        (tester) async {
      final controller = await mount(tester, reducedMotion: true);
      controller.value = 0;
      await tester.pump();

      expect(find.byKey(const Key('page')), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
      expect(find.byType(Transform), findsNothing);
    });
  });

  group('MobileShell', () {
    late _Tracker tracker;
    late _SyncTabStore store;
    late GlobalKey<NavigatorState> navKey;
    late TransferQueueController controller;

    QueuedTransfer row(String id, QueuedTransferStatus status) =>
        _transfer(id, status);

    Future<void> pumpApp(
      WidgetTester tester, {
      List<QueuedTransfer> queueRows = const [],
      SendResult sendResult =
          const SendResult(status: SendStatus.sent, serverTs: 1),
      EdgeInsets padding = EdgeInsets.zero,
      double keyboard = 0,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = FakeViewPadding(
        top: padding.top,
        bottom: padding.bottom,
        left: padding.left,
        right: padding.right,
      );
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      addTearDown(tester.view.reset);

      controller = TransferQueueController(
        repository: _SeedRepo(queueRows),
        sendFile: (_) async => sendResult,
      );
      addTearDown(controller.dispose);
      await controller.restore();

      tracker = _Tracker();
      addTearDown(tracker.dispose);
      navKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mobileTabStoreProvider.overrideWithValue(store),
            liveConnectionStatusProvider.overrideWith(
              (ref) => Stream<sync.ConnectionStatus>.value(
                const sync.ConnectionStatus(state: sync.ConnectionState.online),
              ),
            ),
            connectionDetailProvider.overrideWithValue(
              const ConnectionDetail(
                hubAddress: 'hub:9443',
                deviceId: 'dev-1',
                queuedCount: 0,
              ),
            ),
            connectionRetryProvider.overrideWithValue(() {}),
            transferQueueControllerProvider.overrideWithValue(controller),
          ],
          child: MaterialApp(
            navigatorKey: navKey,
            theme: QCopyTheme.lightTheme,
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: (settings) => MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => _Probe(
                settings.name!,
                tracker,
                scrollable: settings.name == Routes.files,
              ),
            ),
            // Production wiring: the shell wraps the Navigator.
            builder: (context, child) => QCopyShellScope(
              mode: QCopyShellMode.mobile,
              child: MobileShell(
                routeListenable: tracker,
                topRouteName: () => tracker.top,
                navigatorKey: navKey,
                child: child!,
              ),
            ),
            home: _Probe(Routes.assistant, tracker),
          ),
        ),
      );
      // Two frames: the probe reports its route after the first one, the
      // chrome mounts on the second.
      await tester.pump();
      await tester.pump();
    }

    setUp(() => store = _SyncTabStore(0));

    testWidgets('a tab route mounts the kit chrome and chat reveals its title',
        (tester) async {
      await pumpApp(tester);

      expect(tracker.top, Routes.assistant);
      expect(find.byKey(_pill), findsOneWidget);
      // ONE search entry: the bottom-right circle. The top row carries no
      // search button (2026-12-19 用户指令「没必要搞这么多搜索按钮」).
      expect(find.byKey(_topSearch), findsNothing);
      expect(find.byIcon(Icons.search), findsOneWidget);
      expect(find.byKey(_fab), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        expect(_tab(i), findsOneWidget);
      }
      // Hub pill: connection dot + the ONLINE label.
      expect(find.text('Connected'), findsOneWidget);
      // Chat is pinned to the newest message = "scrolled": title visible.
      expect(_titleOpacity(tester), 1);
      expect(find.text('Chat'), findsWidgets);
    });

    testWidgets('a list page hides the capsule title until scrolled 44px',
        (tester) async {
      await pumpApp(tester);

      await tester.tap(_tab(1));
      await tester.pump();
      await tester.pump(kMobileTabFadeDuration);
      await tester.pump();

      expect(tracker.top, Routes.files);
      // At rest: hidden (the page shows its own large title instead).
      expect(_titleOpacity(tester), 0);
      // 30px is below the kit threshold, 44px is the reveal line.
      await tester.drag(
          find.byKey(const Key('probe_list_/files')), const Offset(0, -30));
      await tester.pump();
      expect(_titleOpacity(tester), 0, reason: '30px < 44px');
      await tester.drag(
          find.byKey(const Key('probe_list_/files')), const Offset(0, -30));
      await tester.pump();
      expect(_titleOpacity(tester), 1, reason: '60px > 44px');
    });

    testWidgets(
        'a tab switch starts unrevealed and the title follows the route',
        (tester) async {
      await pumpApp(tester);

      await tester.tap(_tab(1));
      await tester.pump();
      await tester.pump(kMobileTabFadeDuration);
      await tester.drag(
          find.byKey(const Key('probe_list_/files')), const Offset(0, -200));
      await tester.pump();
      expect(_titleOpacity(tester), 1);

      // Queue (a non-scrolling probe): fresh route, title hidden again.
      await tester.tap(_tab(3));
      await tester.pump();
      await tester.pump(kMobileTabFadeDuration);
      expect(tracker.top, Routes.transferQueue);
      expect(_titleOpacity(tester), 0);
    });

    testWidgets(
        'tab taps swap the flat stack, persist the tab and move the droplet',
        (tester) async {
      await pumpApp(tester);

      final before = tester.getTopLeft(find.byKey(const Key('glass_droplet')));
      await tester.tap(_tab(2));
      // Frame 1 mounts the route; its name reaches the shell through a
      // post-frame callback; the droplet's implicit animation starts on the
      // frame after and needs its own 250ms to land.
      await tester.pump();
      await tester.pump();
      await tester.pump(QCopyGlassMotion.dropletMove);
      await tester.pump(QCopyGlassMotion.dropletMove);
      await tester.pump();

      expect(tracker.top, Routes.favorites);
      expect(navKey.currentState!.canPop(), isFalse,
          reason: 'nothing accumulates above the root');
      expect(store.writes, [2], reason: 'AC-2 persists the picked tab');
      final after = tester.getTopLeft(find.byKey(const Key('glass_droplet')));
      expect(after.dx, greaterThan(before.dx), reason: 'droplet follows');
      // Exactly two cells to the right (the buttons are the cell centres).
      final cell =
          tester.getTopLeft(_tab(1)).dx - tester.getTopLeft(_tab(0)).dx;
      expect(after.dx - before.dx, closeTo(2 * cell, 0.01));
    });

    testWidgets('settings keeps the chrome: title shown, no droplet',
        (tester) async {
      await pumpApp(tester);

      unawaited(navKey.currentState!.pushNamed(Routes.settings));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tracker.top, Routes.settings);
      expect(find.byKey(_pill), findsOneWidget);
      // The search circle lives on the chat tab only (2026-12-22 用户决定
      // 「只在聊天页显示圆钮」): a pushed route is no tab at all.
      expect(find.byKey(_fab), findsNothing);
      for (var i = 0; i < 4; i++) {
        expect(_tab(i), findsOneWidget);
      }
      expect(_titleOpacity(tester), 1, reason: 'settings has no large title');
      expect(find.text('Settings'), findsOneWidget);
      expect(find.byKey(const Key('glass_droplet')), findsNothing,
          reason: 'no tab is selected on a pushed route');

      // A tab tap from settings lands back on the flat tab root.
      await tester.tap(_tab(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tracker.top, Routes.assistant);
      expect(navKey.currentState!.canPop(), isFalse);
      expect(find.byKey(const Key('glass_droplet')), findsOneWidget);
    });

    testWidgets('immersive routes drop the chrome entirely', (tester) async {
      await pumpApp(tester);

      unawaited(navKey.currentState!.pushNamed(Routes.pairingGuide));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tracker.top, Routes.pairingGuide);
      expect(find.byKey(_pill), findsNothing);
      expect(find.byKey(_fab), findsNothing);
      expect(_tab(0), findsNothing);
    });

    testWidgets(
        'the search circle lives on the chat tab only (2026-12-22 用户决定'
        ': 只在聊天页显示圆钮)', (tester) async {
      await pumpApp(tester);

      expect(find.byKey(_fab), findsOneWidget);

      // On any other tab the circle only filters the (unmounted) chat
      // stream — a button with no visible effect has no place there.
      await tester.tap(_tab(1)); // files
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tracker.top, Routes.files);
      expect(find.byKey(_fab), findsNothing);

      await tester.tap(_tab(0)); // chat
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tracker.top, Routes.assistant);
      expect(find.byKey(_fab), findsOneWidget);

      // The circle is the entry to the dedicated search page (2026-12-22
      // 用户决定「移动端增加专门的搜索页面处理搜索」).
      await tester.tap(find.byKey(_fab));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tracker.top, Routes.assistantSearch);
    });

    testWidgets('AC-2: the persisted tab steers the startup landing, once',
        (tester) async {
      store = _SyncTabStore(1);
      await pumpApp(tester);
      await tester.pump();
      await tester.pump(kMobileTabFadeDuration);

      expect(tracker.top, Routes.files,
          reason: 'a restart lands back on the stored tab');

      // The steer happens once: picking chat afterwards stays on chat.
      await tester.tap(_tab(0));
      await tester.pump();
      await tester.pump(kMobileTabFadeDuration);
      await tester.pump();
      expect(tracker.top, Routes.assistant);
    });

    testWidgets('AC-2: a tab the user picked first wins over the store',
        (tester) async {
      store = _SyncTabStore(3);
      // The store answers only after the user already picked files.
      await pumpApp(tester);
      store.index = 1;
      await tester.tap(_tab(1));
      await tester.pump();
      await tester.pump(kMobileTabFadeDuration);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tracker.top, Routes.files);
    });

    testWidgets('the chrome rides on the system insets (edge-to-edge)',
        (tester) async {
      await pumpApp(
        tester,
        padding: const EdgeInsets.only(top: 24, bottom: 34),
      );

      // Top row: status bar 24 + kit top 14; the 38px pill is centred in
      // the 44px row (+3), flush with the 18px inset.
      expect(tester.getRect(find.byKey(_pill)).top, 24 + 14 + 3);
      expect(tester.getRect(find.byKey(_pill)).left, 18);
      expect(
        tester.getRect(find.byKey(_pill)).height,
        QCopyGlassDimens.mobileHubPillHeight,
      );
      // The capsule title is centred on the screen (kit `.mtitle{left:50%}`)
      // inside the 44px row: its middle sits 22px below the row's top.
      final title = tester.getCenter(find.byKey(_capsuleTitle));
      expect(title, const Offset(195, 24 + 14 + 22));
      expect(find.byKey(_topSearch), findsNothing);
      // Settings icon circle: flush with the right inset, in the top row.
      expect(
        tester.getRect(find.byKey(_settings)),
        const Rect.fromLTWH(390 - 18 - 44, 24 + 14, 44, 44),
      );
      // Search FAB: nav inset 34 + kit bottom 12, right 12, 58×58.
      expect(
        tester.getRect(find.byKey(_fab)),
        const Rect.fromLTWH(390 - 12 - 58, 844 - 34 - 12 - 58, 58, 58),
      );
      // Tab buttons: 50px, sitting on the bar (12 above the FAB bottom).
      final tabRect = tester.getRect(_tab(0));
      expect(tabRect.size, const Size(50, 50));
      expect(tabRect.bottom, 844 - 34 - 12 - 4);
      // Left inset 12 + 7px track padding + centred in the first cell.
      final cell = (390 - 72 - 12 - 14) / 4;
      expect(tabRect.left, closeTo(12 + 7 + (cell - 50) / 2, 0.01));
      // The page subtree does NOT see the padding again (it was stripped).
      final pageContext = tester.element(find.text('PAGE:${Routes.assistant}'));
      expect(MediaQuery.paddingOf(pageContext), EdgeInsets.zero);
    });

    testWidgets(
        'settings is the icon button at the top right (2026-12-20 用户指令)',
        (tester) async {
      await pumpApp(tester);

      // One icon button, 44px, flush with the right inset of the top row.
      expect(find.byKey(_settings), findsOneWidget);
      expect(
        tester.getRect(find.byKey(_settings)),
        const Rect.fromLTWH(390 - 18 - 44, 14, 44, 44),
      );
      expect(
        find.descendant(
          of: find.byKey(_settings),
          matching: find.byIcon(Icons.settings_outlined),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(_settings));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tracker.top, Routes.settings);
      // The chrome stays; the button hides on the settings route itself
      // (pushing it again would stack a second copy).
      expect(find.byKey(_pill), findsOneWidget);
      expect(find.byKey(_settings), findsNothing);
      // The search circle lives on the chat tab only (2026-12-22 用户决定):
      // a pushed route is no tab at all.
      expect(find.byKey(_fab), findsNothing);

      // A tab tap from settings lands back on the flat tab root.
      await tester.tap(_tab(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tracker.top, Routes.assistant);
      expect(find.byKey(_settings), findsOneWidget);
    });

    testWidgets('the hub pill opens the stock status sheet — no Settings entry',
        (tester) async {
      await pumpApp(tester);

      await tester.tap(find.byKey(_pill));
      // Bottom-sheet entrance.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // The sheet opens over the chat route; Settings is NOT one of its
      // actions any more (it moved to the top-right icon button).
      expect(tracker.top, Routes.assistant);
      expect(find.text(_l10nOf(tester).drawerTitle), findsOneWidget);
      expect(find.text('Settings'), findsNothing);
    });

    testWidgets('the queue badge counts the rows that wait on the user',
        (tester) async {
      await pumpApp(
        tester,
        queueRows: [
          row('p1', QueuedTransferStatus.pending),
          row('p2', QueuedTransferStatus.pending),
          row('f1', QueuedTransferStatus.failed),
        ],
      );
      expect(
        find.byKey(const Key('mobile_queue_badge')),
        findsOneWidget,
      );
      // Same tri-state as the desktop rail: pending decisions win the badge.
      expect(find.text('2'), findsOneWidget, reason: 'two pending decisions');
    });

    testWidgets('only in-flight rows → the active badge; nothing → none',
        (tester) async {
      // A confirmed row resubmits on restore (A-6); parked offline it stays
      // in flight instead of completing and leaving the queue.
      await pumpApp(
        tester,
        queueRows: [row('a1', QueuedTransferStatus.confirmed)],
        sendResult: const SendResult(
          status: SendStatus.queuedOffline,
          code: 'OFFLINE',
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('mobile_queue_badge')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('mobile_queue_badge')),
          matching: find.byType(Text),
        ),
        findsOneWidget,
      );

      await pumpApp(tester);
      expect(find.byKey(const Key('mobile_queue_badge')), findsNothing);
    });
  });

  group('AssistantInputBar on the mobile shell (kit `.composer.mob`)', () {
    Future<void> pumpComposer(
      WidgetTester tester, {
      required QCopyShellMode mode,
      double keyboard = 0,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveConnectionStatusProvider.overrideWith(
              (ref) => Stream<sync.ConnectionStatus>.value(
                const sync.ConnectionStatus(state: sync.ConnectionState.online),
              ),
            ),
          ],
          child: MaterialApp(
            theme: QCopyTheme.lightTheme,
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => QCopyShellScope(
              mode: mode,
              child: child!,
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: AssistantInputBar(
                  onSend: (_) {},
                  onSendImages: (_) {},
                  onSendFiles: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('glass capsule 52 high, bottom 86, no status dot, phone hint',
        (tester) async {
      await pumpComposer(tester, mode: QCopyShellMode.mobile);

      final bar = tester.getRect(find.byType(GlassBar));
      expect(bar.height, QCopyGlassDimens.mobileComposerHeight);
      expect(bar.left, QCopyGlassDimens.mobileComposerInset);
      expect(bar.right, 390 - QCopyGlassDimens.mobileComposerInset);
      expect(bar.bottom, 844 - QCopyGlassDimens.mobileComposerBottom,
          reason: 'kit `.composer.mob{bottom:86px}`');
      // The plus round button keeps the 1px hair ring of kit `.ibtn.round`
      // (drawn by the Container around the contract-keyed Material).
      final ring = tester.widget<Container>(
        find
            .ancestor(
              of: find.byKey(const Key('assistant_upload_file_button')),
              matching: find.byType(Container),
            )
            .first,
      );
      expect((ring.decoration as BoxDecoration).border, isNotNull);
      // No `.cstat` on the phone composer, no legacy send glyph either.
      expect(find.byIcon(Icons.send), findsNothing);
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
      expect(find.byKey(const Key('assistant_upload_button')), findsOneWidget);
      // Keyboard-oriented placeholder (no "Enter uploads").
      final field = tester.widget<TextField>(
        find.byKey(const Key('assistant_input_field')),
      );
      expect(field.decoration!.hintText, 'Type to send…');
    });

    testWidgets('with the keyboard up the capsule hugs it', (tester) async {
      await pumpComposer(tester, mode: QCopyShellMode.mobile, keyboard: 300);

      final bar = tester.getRect(find.byType(GlassBar));
      expect(bar.bottom, 844 - 300 - 8);
    });

    testWidgets(
        'REGRESSION: a keyboard opening AFTER the first build carries the '
        'capsule up with it — and back down when it closes', (tester) async {
      // 2026-12-19 手机截图: `View.of(context)` never notifies for an inset
      // change, so the bar kept its pre-keyboard 86px spacing while the page
      // had already shrunk — 116dp of empty aurora between the two.
      await pumpComposer(tester, mode: QCopyShellMode.mobile);
      expect(tester.getRect(find.byType(GlassBar)).bottom, 844 - 86);

      // The user taps the field: the IME comes up (the Scaffold resizes the
      // body exactly like production).
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      expect(
        tester.getRect(find.byType(GlassBar)).bottom,
        844 - 300 - 8,
        reason: 'the capsule rides up with the keyboard',
      );

      // …and goes away again.
      tester.view.viewInsets = const FakeViewPadding(bottom: 0);
      await tester.pump();
      expect(tester.getRect(find.byType(GlassBar)).bottom, 844 - 86);
    });

    testWidgets('the shell-none phone band keeps the legacy composer',
        (tester) async {
      await pumpComposer(tester, mode: QCopyShellMode.none);

      expect(find.byKey(const Key('assistant_upload_button')), findsNothing);
      expect(find.byIcon(Icons.send), findsOneWidget);
    });
  });

  group('Search panel on the phone host (kit `.g.sp.mob`)', () {
    // The dialog is built directly (not through SmartDialog.show): what is
    // under test is its own skin, and it renders above the shell where
    // QCopyShellScope is invisible — so the band is resolved from the host
    // kind + width, which the overrides pin to "phone".
    Future<void> pumpDialog(
      WidgetTester tester, {
      bool phoneHost = true,
      EdgeInsets padding = EdgeInsets.zero,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = FakeViewPadding(top: padding.top);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isDesktopHostProvider.overrideWithValue(!phoneHost),
            liveConnectionStatusProvider.overrideWith(
              (ref) => Stream<sync.ConnectionStatus>.value(
                const sync.ConnectionStatus(state: sync.ConnectionState.online),
              ),
            ),
          ],
          child: MaterialApp(
            theme: QCopyTheme.lightTheme,
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: AssistantSearchDialog(onChanged: (_) {}),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('is the floating glass panel: top 70, 14px sides, a 52px row',
        (tester) async {
      await pumpDialog(tester);

      final panel =
          tester.getRect(find.byKey(const Key('assistant_search_panel')));
      expect(panel, const Rect.fromLTWH(14, 70, 390 - 28, 52));
      expect(find.byType(GlassOverlay), findsOneWidget);
      // The contract keys survive on the new skin.
      expect(find.byKey(const Key('assistant_search_field')), findsOneWidget);
      expect(find.byKey(const Key('assistant_search_dialog_close')),
          findsOneWidget);
      // kit `.sp-field{font-size:15px}` on the borderless field.
      final field = tester.widget<TextField>(
        find.byKey(const Key('assistant_search_field')),
      );
      expect(field.style!.fontSize, QCopyGlassDimens.searchPanelFieldFontSize);
      expect(field.decoration!.border, InputBorder.none);
      expect(field.autofocus, isTrue);
    });

    testWidgets('rides on the status-bar inset (edge-to-edge)', (tester) async {
      await pumpDialog(tester, padding: const EdgeInsets.only(top: 24));

      final panel =
          tester.getRect(find.byKey(const Key('assistant_search_panel')));
      expect(panel.top, 24 + QCopyGlassDimens.mobileSearchPanelTop);
    });

    testWidgets('a desktop host keeps the legacy full-width Material bar',
        (tester) async {
      await pumpDialog(tester, phoneHost: false);

      expect(find.byKey(const Key('assistant_search_panel')), findsNothing);
      expect(find.byType(GlassOverlay), findsNothing);
      expect(find.byKey(const Key('assistant_search_field')), findsOneWidget);
    });
  });

  group('Loading skeletons on the phone host (2026-12-19)', () {
    Finder _bubble(double widthFactor) => find.byWidgetPredicate(
          (w) => w is FractionallySizedBox && w.widthFactor == widthFactor,
        );

    testWidgets('chat skeleton: bubbles alternate sides like the transcript',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: MobileChatSkeleton()),
        ),
      );

      expect(find.byKey(const Key('mobile_chat_skeleton')), findsOneWidget);
      // 0.62 = the first (incoming) bubble, 0.38 = the second (outgoing).
      // The pattern repeats to fill the height, so each factor occurs more
      // than once — the position assertions read the FIRST occurrences.
      expect(_bubble(0.62), findsWidgets);
      expect(_bubble(0.38), findsWidgets);
      // Incoming hugs the left page inset, outgoing the right one.
      expect(
        tester.getRect(_bubble(0.62).first).left,
        closeTo(QCopyGlassDimens.mobileChatSide, 0.5),
      );
      expect(
        tester.getRect(_bubble(0.38).first).right,
        closeTo(390 - QCopyGlassDimens.mobileChatSide, 0.5),
      );
      // One meta bar under every bubble; the pattern repeats until the
      // zone is full (2026-12-20 用户反馈: the fixed 7-bubble column only
      // reached ~3/4 of the height).
      final metaBars = tester
          .widgetList<GlassSkeletonBlock>(find.byType(GlassSkeletonBlock))
          .where((b) => b.width == 56)
          .toList();
      expect(metaBars.length, greaterThan(7));
      // The column reaches the BOTTOM of the zone: the last meta bar ends at
      // the body's bottom edge (spaceBetween spreads the sub-bubble rest).
      // find.byType().last = the last block in traversal order = the last
      // bubble's meta bar (the const meta bars canonicalize to one widget,
      // so a byWidget finder would match all of them). It ends 8px above the
      // bottom edge — the last bubble's own trailing gap — so the COLUMN
      // spans the full zone.
      final lastMeta = tester.getRect(find.byType(GlassSkeletonBlock).last);
      expect(lastMeta.bottom, closeTo(844 - 8, 1));
    });

    testWidgets(
        'boot view: the chat skeleton over the glass background — '
        'no text card', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // The pairing check never resolves → the gate stays on its boot view.
      final never = Completer<bool>();
      addTearDown(() => never.complete(false));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isDesktopHostProvider.overrideWithValue(false),
            needsPairingProvider.overrideWith((ref) => never.future),
            glassPrefsRepositoryProvider.overrideWithValue(_SolidPrefs()),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StartupGate(),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('boot_skeleton')), findsOneWidget);
      expect(find.byType(MobileChatSkeleton), findsOneWidget);
      expect(find.byType(AuroraBackground), findsOneWidget);
      // The skeleton sits in the transcript zone (below the top chrome).
      expect(
        tester.getRect(find.byType(MobileChatSkeleton)).top,
        QCopyGlassDimens.mobileContentTop,
      );
    });

    testWidgets('boot view: every other band keeps the text placeholder',
        (tester) async {
      final never = Completer<bool>();
      addTearDown(() => never.complete(false));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // Desktop host at the default 800×600 test surface → iconRail.
            needsPairingProvider.overrideWith((ref) => never.future),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StartupGate(),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('boot_skeleton')), findsNothing);
      expect(find.byType(MobileChatSkeleton), findsNothing);
      // The legacy text card: app title over the "checking" line.
      expect(find.text('QCopy'), findsOneWidget);
    });
  });
}

/// Glass prefs double: the solid preset (no aurora image to rasterise).
class _SolidPrefs implements GlassPrefsRepository {
  @override
  Future<GlassPreset> read() async => GlassPreset.solid;

  @override
  Future<void> write(GlassPreset preset) async {}
}
