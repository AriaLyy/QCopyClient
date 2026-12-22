// T-4 gate tests: the liquid-glass desktop panel shell and the <900px
// narrow-window compact band (UA-2/3/4 confirmed): rail collapses to the
// 64px icon dock, the files preview pane hides on the narrow band, and the
// band switch carries no layout transition animation. The phone band mounts
// the T-3 mobile tab shell (bar hidden on focus surfaces, UA-5).
//
// The shell renders in tests without provider overrides: its derived stream
// providers degrade to AsyncError by design (app.dart note), and the prefs
// seams are hostable in-memory (the rail has no file-IO dependency).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/glass/glass_material.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/glass/glass_prefs_providers.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/mobile_tab.dart';
import 'package:qcopy_app/core/shell/mobile_tab_shell.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_nav_rail.dart';
import "package:qcopy_app/core/router/window_shell.dart" show panelWindowSession;
import 'package:qcopy_app/core/shell/shell_scaffold.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_backdrop.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surfaces.dart';

class _RouteListenable extends ChangeNotifier {
  String? _route;
  String? get route => _route;
  set route(String? value) {
    _route = value;
    notifyListeners();
  }
}

class _FakeTabStore implements MobileTabStore {
  @override
  Future<MobileTab> read() async => MobileTab.chat;

  @override
  Future<void> write(MobileTab tab) async {}
}

class _FakeGlassRepo implements GlassPrefsRepository {
  @override
  Future<GlassPreset> read() async => GlassPreset.auroraDawn;

  @override
  Future<void> write(GlassPreset preset) async {}
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required double width,
  required bool desktopHost,
  _RouteListenable? listenable,
}) async {
  // The app starts on a real route (assistant) — mirror that, or the bar
  // visibility logic reads null and hides the bar.
  final routes = listenable ?? (_RouteListenable()..route = Routes.assistant);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        isDesktopHostProvider.overrideWithValue(desktopHost),
        // In-memory prefs: the real stores are file IO, which never resumes
        // inside the FakeAsync zone of `testWidgets` (MemPrefs lesson).
        mobileTabStoreProvider.overrideWithValue(_FakeTabStore()),
        glassPrefsRepositoryProvider.overrideWithValue(_FakeGlassRepo()),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: const SizedBox.shrink(),
        builder: (context, child) => QCopyDesktopShell(
          routeListenable: routes,
          topRouteName: () => routes.route,
          navigatorKey: GlobalKey<NavigatorState>(),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    ),
  );
  // Second pump: the prefs AsyncNotifier lands after its async build —
  // give the chrome one more frame to inflate its children.
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolveShellMode — two-tier desktop bands (AS-4)', () {
    test('desktop host: 900px and up is the wide panel band', () {
      expect(resolveShellMode(900, isDesktopHost: true),
          QCopyShellMode.desktop);
      expect(resolveShellMode(1280, isDesktopHost: true),
          QCopyShellMode.desktop);
    });

    test('desktop host: below 900px collapses to the narrow dock', () {
      expect(resolveShellMode(899, isDesktopHost: true),
          QCopyShellMode.narrowDock);
      expect(resolveShellMode(640, isDesktopHost: true),
          QCopyShellMode.narrowDock);
      expect(resolveShellMode(480, isDesktopHost: true),
          QCopyShellMode.narrowDock);
    });

    test('phone host stays the mobile band at any width (tablets too)', () {
      expect(resolveShellMode(390, isDesktopHost: false),
          QCopyShellMode.none);
      expect(resolveShellMode(800, isDesktopHost: false),
          QCopyShellMode.none);
    });
  });

  group('desktop panel shell', () {
    testWidgets('wide band: aurora backdrop + glass panel + text rail',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpShell(tester, width: 1280, desktopHost: true);

      expect(find.byType(GlassBackdrop), findsOneWidget);
      final panel = tester.widget<GlassPanel>(
        find.byType(GlassPanel, skipOffstage: false).first,
      );
      expect(panel.recipe, GlassRecipe.panel);
      final clip = tester.widget<ClipRRect>(
        find
            .descendant(
              of: find.byType(GlassPanel, skipOffstage: false).first,
              matching: find.byType(ClipRRect),
            )
            .first,
      );
      // Full-bleed panel (2026-12-14 user correction): no inset margin, so
      // the panel corners are square — the window frame is the only frame.
      expect(clip.borderRadius, BorderRadius.circular(0));
      // Text rail inside the panel: 236px wide.
      final rail = tester.getRect(find.byType(ShellNavRail));
      expect(rail.width, 236);
    });

    testWidgets('narrow band: rail collapses to the 64px icon dock',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpShell(tester, width: 800, desktopHost: true);

      final rail = tester.getRect(find.byType(ShellNavRail));
      expect(rail.width, 64);
      // No layout transition wrapper across the threshold (UA-4).
      expect(find.byType(AnimatedSwitcher), findsNothing);
      expect(find.byType(AnimatedContainer), findsNothing);
    });

    testWidgets('⌘K staged: full-bleed strip — no aurora, no panel margin',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Regression guard for the strip-window invariant: while the ⌘K strip
      // owns the window, the navigator spans the FULL window edge-to-edge —
      // the rail must not sit beside it AND the glass chrome (aurora +
      // panel margin) must drop away entirely (Paste 版式; the strip IS the
      // glass). 2026-12-14 用户实测: the panel margin wrapped the strip
      // window as a foreign frame.
      await _pumpShell(tester, width: 1280, desktopHost: true);
      expect(find.byType(ShellNavRail), findsOneWidget);
      expect(find.byType(GlassBackdrop), findsOneWidget);

      panelWindowSession.stagedNotifier.value = true;
      addTearDown(() => panelWindowSession.stagedNotifier.value = false);
      await tester.pump();
      expect(find.byType(ShellNavRail), findsNothing);
      expect(find.byType(GlassBackdrop), findsNothing);
      expect(find.byType(GlassPanel), findsNothing);
    });
  });

  group('phone band mounts the mobile tab shell', () {
    testWidgets('390px phone: four-tab glass bar present', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpShell(tester, width: 390, desktopHost: false);

      expect(find.byType(MobileTabShell), findsOneWidget);
      expect(find.byType(MobileTabBar), findsOneWidget);
      expect(find.text('聊天'), findsWidgets);
      expect(find.text('已收藏'), findsOneWidget);
    });

    testWidgets('bar hides on focus surfaces (pairing guide)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final listenable = _RouteListenable()..route = Routes.assistant;
      await _pumpShell(tester,
          width: 390, desktopHost: false, listenable: listenable);
      expect(find.byType(MobileTabBar), findsOneWidget);

      listenable.route = Routes.pairingGuide;
      await tester.pump();
      expect(find.byType(MobileTabBar), findsNothing);
    });
  });

  group('files preview pane gating', () {
    test('preview shows on the wide band, hides on narrow/mobile', () {
      expect(filePreviewVisibleFor(QCopyShellMode.desktop), isTrue);
      expect(filePreviewVisibleFor(QCopyShellMode.narrowDock), isFalse);
      expect(filePreviewVisibleFor(QCopyShellMode.none), isFalse);
    });
  });
}
