// T-36-ext (2026-10 scheme E, 需求 8): the settings page drops its top status
// bar on the desktop / tablet shell — tab switching lives in the left rail, so
// an in-page back affordance would be a dead end. The phone band (no shell)
// keeps the AppBar untouched (AC5 zero regression).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart'
    show GlassBar;
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/features/settings/widgets/settings_anchor_bar.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';

class _InMemoryBackend implements SecureStorageBackend {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

Future<void> _pumpSettingsInShell(
  WidgetTester tester, {
  required QCopyShellMode? mode,
  required double width,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: QCopyTheme.lightTheme,
      home: mode == null
          ? const SettingsPage()
          : QCopyShellScope(mode: mode, child: const SettingsPage()),
    ),
  ));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the desktop shell drops the settings AppBar (需求 8)',
      (tester) async {
    await _pumpSettingsInShell(
      tester,
      mode: QCopyShellMode.desktop,
      width: 1200,
    );

    expect(find.byType(AppBar), findsNothing,
        reason: '需求 8: no in-page back / title bar on the desktop shell');
    // 2026-12 液态玻璃 B (B-final): the page title lives in the unified
    // window TITLE BAR (shell chrome), and the in-pane title row is gone —
    // the page renders sections directly.
    expect(find.text('Settings'), findsNothing);
    // The page body is untouched — the status card still leads it.
    // The band (merged connection section) still leads the pane.
    expect(find.byKey(const Key('connection_status_band')), findsOneWidget);
  });

  testWidgets('the tablet shell drops the settings AppBar too',
      (tester) async {
    await _pumpSettingsInShell(
      tester,
      mode: QCopyShellMode.tablet,
      width: 800,
    );

    expect(find.byType(AppBar), findsNothing);
    // The band (merged connection section) still leads the pane.
    expect(find.byKey(const Key('connection_status_band')), findsOneWidget);
  });

  testWidgets('the phone band keeps the AppBar (AC5 zero regression)',
      (tester) async {
    await _pumpSettingsInShell(tester, mode: null, width: 400);

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });

  // -------------------------------------------------------------------------
  // FR-3 (2026-12) — the mobile glass shell (the capsule owns the title; the
  // anchors become the kit's floating `.manchors` strip).
  // -------------------------------------------------------------------------

  testWidgets(
      'FR-3 mobile shell: no AppBar, the floating glass anchors strip sits at '
      'kit `.manchors` geometry and the page starts below it', (tester) async {
    await _pumpSettingsInShell(
      tester,
      mode: QCopyShellMode.mobile,
      width: 390,
    );

    expect(find.byType(AppBar), findsNothing,
        reason: 'the shell capsule carries the title');
    expect(find.text('Settings'), findsNothing,
        reason: 'no in-page title either');
    // The legacy chip row is replaced by the glass strip (same contract key).
    expect(find.byType(SettingsAnchorBar), findsNothing);
    final strip = find.byKey(const Key('settings_anchor_bar'));
    expect(strip, findsOneWidget);
    expect(find.byType(MobileSettingsAnchors), findsOneWidget);
    // The strip is glass (kit `.g.manchors`).
    expect(tester.widget(strip), isA<GlassBar>());
    // left / right 14, top 64, 50 tall (kit `.manchors`).
    expect(
      tester.getRect(strip),
      const Rect.fromLTWH(14, 64, 390 - 28, 50),
    );
    // kit `.frame.mobile .spg{padding:124px 14px 96px}`: the first section
    // head clears the strip by 10px.
    // (The band sits inside its card's 1px ring.)
    final band = tester.getRect(find.byKey(const Key('connection_status_band')));
    expect(band.left, closeTo(QCopyGlassDimens.mobileSettingsSide, 1));
    expect(band.right, closeTo(390 - QCopyGlassDimens.mobileSettingsSide, 1));
    expect(band.top, greaterThanOrEqualTo(QCopyGlassDimens.mobileSettingsTop));
    // One segment per section, flush with both ends: the label of the first
    // sits a button padding (11px) inside the strip's 8px inner edge…
    final l10n = AppLocalizations.of(tester.element(find.byType(SettingsPage)))!;
    final connection = tester.getRect(find.descendant(
      of: strip,
      matching: find.text(l10n.settingsSectionConnection),
    ));
    expect(
      connection.left,
      QCopyGlassDimens.mobileAnchorsSide +
          QCopyGlassDimens.mobileAnchorsPadH +
          QCopyGlassDimens.mobileAnchorsSegPadH,
    );
    // …and the last one the same distance from the right edge.
    final about = tester.getRect(
      find.descendant(of: strip, matching: find.text(l10n.settingsSectionAbout)),
    );
    expect(
      about.right,
      390 -
          QCopyGlassDimens.mobileAnchorsSide -
          QCopyGlassDimens.mobileAnchorsPadH -
          QCopyGlassDimens.mobileAnchorsSegPadH,
    );
  });

  testWidgets(
      'FR-3 mobile shell: a segment tap brings its section head to just below '
      'the strip and selects the segment', (tester) async {
    await _pumpSettingsInShell(
      tester,
      mode: QCopyShellMode.mobile,
      width: 390,
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(SettingsPage)))!;
    final strip = find.byKey(const Key('settings_anchor_bar'));
    // The About section's own head lives in the scrolling content (the
    // strip repeats the label above it).
    final aboutHead = find.descendant(
      of: find.byType(SingleChildScrollView),
      matching: find.text(l10n.settingsSectionAbout),
    ).first;
    expect(tester.getRect(aboutHead).top, greaterThanOrEqualTo(800),
        reason: 'precondition: About starts below the fold');

    await tester.tap(find.descendant(
      of: strip,
      matching: find.text(l10n.settingsSectionAbout),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // kit `.sg{scroll-margin-top:124px}`: never under the strip…
    final head = tester.getRect(aboutHead);
    expect(head.top,
        greaterThanOrEqualTo(QCopyGlassDimens.mobileSettingsTop - 1));
    // …and brought into view.
    expect(head.top, lessThan(800));
    final anchors =
        tester.widget<MobileSettingsAnchors>(find.byType(MobileSettingsAnchors));
    expect(anchors.currentIndex, anchors.sections.length - 1,
        reason: 'the tapped segment is the selected one');
  });
}
