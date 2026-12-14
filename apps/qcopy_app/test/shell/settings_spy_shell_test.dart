// Scroll-spy reproduction in the REAL glass shell (2026-12-14 user report:
// the anchor highlight stops following on the settings page).
//
// Host = the full QCopyDesktopShell (aurora + glass panel + navigator), the
// exact nesting the user runs. The prefs/tab stores are in-memory fakes
// (real file IO never resumes inside FakeAsync).
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/glass/glass_prefs_providers.dart';
import 'package:qcopy_app/core/shell/mobile_tab.dart';
import 'package:qcopy_app/core/shell/shell_scaffold.dart';
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/features/settings/widgets/settings_anchor_bar.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';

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

class _InMemorySecureBackend implements SecureStorageBackend {
  final Map<String, String> _values = {};

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;
}

/// Whether the anchor chip carrying [label] is currently selected: the chip
/// paints a soft-accent fill when selected, transparent when not.
bool _chipSelectedInBar(WidgetTester tester, String label) {
  // Rendered-state probe scoped to the anchor bar: the selected chip paints
  // a soft-accent fill; unselected chips are transparent. Exactly one chip
  // matches each label inside the bar.
  final chipText = find.descendant(
    of: find.byType(SettingsAnchorBar),
    matching: find.text(label),
  );
  final containers = tester.widgetList<Container>(
    find.ancestor(of: chipText, matching: find.byType(Container)),
  ).toList();
  for (final c in containers.reversed) {
    final decoration = c.decoration;
    if (decoration is BoxDecoration && decoration.color != null) {
      return decoration.color!.a > 0;
    }
  }
  throw StateError('no filled Container found for $label');
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        isDesktopHostProvider.overrideWithValue(true),
        // (already present — kept for clarity)
        mobileTabStoreProvider.overrideWithValue(_FakeTabStore()),
        glassPrefsRepositoryProvider.overrideWithValue(_FakeGlassRepo()),
        secureStorageBackendProvider
            .overrideWithValue(_InMemorySecureBackend()),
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
        home: const SettingsPage(),
        builder: (context, child) => QCopyDesktopShell(
          routeListenable: _Routes(),
          topRouteName: () => '/settings',
          navigatorKey: GlobalKey<NavigatorState>(),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 120));
}

class _Routes extends ChangeNotifier {}

Future<void> _scrollDown(WidgetTester tester, double dy) async {
  // Pick the VERTICAL scrollable inside the page (the anchor bar row has a
  // horizontal one — dragging that scrolls nothing vertically).
  final vertical = find
      .descendant(
        of: find.byType(SettingsPage),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable,
        ),
      )
      .evaluate()
      .where((element) {
        final scrollable = element.widget as Scrollable;
        return scrollable.axisDirection == AxisDirection.down;
      })
      .first;
  await tester.drag(find.byWidget(vertical.widget), Offset(0, -dy));
  // The spy throttles on REAL wall-clock time — advance it for real.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 160)),
  );
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('anchor highlight follows scrolling inside the glass shell',
      (tester) async {
    // The 桌面 section gates on defaultTargetPlatform; flutter_test defaults
    // to android — declare Windows and reset INSIDE the test body (the fork
    // invariant check runs before tearDown).
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pump(tester);

      // At rest the first section is selected.
      expect(_chipSelectedInBar(tester, '连接'), isTrue, reason: 'at rest the first section is selected');

      // Scroll deep into the page: past 偏好, into 桌面.
      for (var i = 0; i < 6; i++) {
        await _scrollDown(tester, 400);
      }
      // Prove the content really scrolled: the 桌面 section header is now on
      // screen (it starts below the fold).
      expect(
        find.text('桌面').evaluate().length,
        greaterThan(1),
        reason: 'anchor chip + section header both present after scrolling',
      );
      expect(_chipSelectedInBar(tester, '连接'), isFalse, reason: 'left the 连接 section');
    expect(_chipSelectedInBar(tester, '桌面'), isTrue, reason: 'the 桌面 section is now current');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
