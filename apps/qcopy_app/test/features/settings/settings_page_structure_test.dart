// Settings page structure tests (T-2, settings redesign 2026-12, 方案 B).
//
// The page becomes: [warning bar] → anchor area (title row on shell bands /
// chip row) → one scrolling list of merged sections (连接 / 偏好 /
// 桌面·desktop-only / 关于) plus the Android-only widget section. The anchor
// bar taps scroll to the section head (reduce-motion → instant) and the
// scroll spy keeps the selected chip in sync while the list scrolls. Width
// bands: <480 text chips under the AppBar, 480–639 icon-only chips, ≥640
// text chips under the in-pane title row. No Platform layout forks — only
// capability forks (desktop section, Android widget section).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/features/settings/widgets/fingerprint_warning_bar.dart';
import 'package:qcopy_app/features/settings/widgets/settings_anchor_bar.dart';
import 'package:qcopy_app/features/settings/widgets/settings_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:qcopy_app/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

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

/// Sets the platform override and resets it BEFORE the body returns — the
/// binding's foundation invariant check runs before test tearDowns, so the
/// reset must live in the body's own finally.
Future<void> _withPlatform(
  TargetPlatform platform,
  Future<void> Function() body,
) async {
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

Future<ProviderContainer> _pumpStructure(
  WidgetTester tester, {
  QCopyShellMode? mode,
  required double width,
  StreamController<SessionEvent>? events,
  bool disableAnimations = false,
  double height = 900,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
    if (events != null)
      sessionEventsProvider.overrideWith((ref) => events.stream),
  ]);
  addTearDown(container.dispose);

  Widget page = const SettingsPage();
  if (disableAnimations) {
    page = MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: page,
    );
  }

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: QCopyTheme.lightTheme,
      home:
          mode == null ? page : QCopyShellScope(mode: mode, child: page),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(SettingsPage)))!;

/// The titles of the merged sections in tree (top-down) order.
List<String> _sectionTitles(WidgetTester tester) => tester
    .widgetList<SettingsSection>(find.byType(SettingsSection))
    .map((s) => s.title)
    .toList();

void main() {
  testWidgets(
      'AC-T2-1/2 desktop wide band: four sections in order + 4 text chips '
      'with the connection dot and the in-pane title row', (tester) async {
    await _withPlatform(TargetPlatform.windows, () async {
      await _pumpStructure(tester, mode: QCopyShellMode.desktop, width: 1200);
      final l10n = _l10n(tester);

      // Anchor bar with four labeled chips + the tri-state dot on 连接.
      expect(find.byType(SettingsAnchorBar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('settings_anchor_bar')),
          matching: find.text(l10n.settingsSectionConnection),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('settings_anchor_bar')),
          matching: find.text(l10n.settingsSectionDesktop),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('anchor_status_dot')), findsOneWidget);

      // In-pane title row carries the page title (no AppBar on the shell).
      expect(find.byType(AppBar), findsNothing);
      expect(find.text(l10n.settingsTitle), findsOneWidget);

      // Sections render in the merged order; the desktop section is present.
      expect(_sectionTitles(tester), [
        l10n.settingsSectionConnection,
        l10n.settingsSectionPreferences,
        l10n.settingsSectionDesktop,
        l10n.settingsSectionAbout,
      ]);
    });
  });

  testWidgets('AC-T2-3 tapping the 桌面 chip scrolls its section to the top',
      (tester) async {
    await _withPlatform(TargetPlatform.windows, () async {
      await _pumpStructure(tester, mode: QCopyShellMode.desktop, width: 1200);
      final l10n = _l10n(tester);

      final chip = find.descendant(
        of: find.byKey(const Key('settings_anchor_bar')),
        matching: find.text(l10n.settingsSectionDesktop),
      );
      // The desktop section starts below the fold on a 1200×900 pane.
      final headerBefore = tester.getRect(
        find.widgetWithText(SettingsSection, l10n.settingsSectionDesktop),
      );
      expect(headerBefore.top, greaterThan(400));

      await tester.tap(chip);
      await tester.pumpAndSettle();

      final headerAfter = tester.getRect(
        find.widgetWithText(SettingsSection, l10n.settingsSectionDesktop),
      );
      expect(headerAfter.top, lessThan(200));
    });
  });

  testWidgets(
      'AC-T2-3 reduce-motion: the anchor jump is instant (no animation wait)',
      (tester) async {
    await _withPlatform(TargetPlatform.windows, () async {
      await _pumpStructure(
        tester,
        mode: QCopyShellMode.desktop,
        width: 1200,
        disableAnimations: true,
      );
      final l10n = _l10n(tester);

      // Two plain pumps with zero effective duration: an animated jump would
      // still be mid-flight and the header would sit far below the anchor.
      await tester.tap(find.descendant(
        of: find.byKey(const Key('settings_anchor_bar')),
        matching: find.text(l10n.settingsSectionDesktop),
      ));
      await tester.pump();
      await tester.pump();

      final headerAfter = tester.getRect(
        find.widgetWithText(SettingsSection, l10n.settingsSectionDesktop),
      );
      expect(headerAfter.top, lessThan(200));
    });
  });

  testWidgets('P1-1 scroll spy: scrolling back up re-selects the first chip',
      (tester) async {
    await _withPlatform(TargetPlatform.windows, () async {
      await _pumpStructure(tester, mode: QCopyShellMode.desktop, width: 1200);
      final l10n = _l10n(tester);

      await tester.tap(find.descendant(
        of: find.byKey(const Key('settings_anchor_bar')),
        matching: find.text(l10n.settingsSectionDesktop),
      ));
      await tester.pumpAndSettle();

      // Scroll the list back to the very top: the spy must follow to 连接.
      await tester.fling(
        find.byType(SettingsSection).first,
        const Offset(0, 1200),
        3000,
      );
      await tester.pumpAndSettle();

      // The selected chip surface is the FIRST chip (连接): its accentSoft
      // container is the only one wearing a non-transparent decoration.
      final surfaces = tester
          .widgetList<Container>(find.byKey(const Key('anchor_chip_surface')))
          .toList();
      final selectedIndex = surfaces.indexWhere(
        (c) =>
            (c.decoration as BoxDecoration).color != null &&
            (c.decoration as BoxDecoration).color != Colors.transparent,
      );
      expect(selectedIndex, 0);
    });
  });

  testWidgets(
      'AC-T2-4 480–639 band (iconRail): icon-only chips, no horizontal '
      'overflow', (tester) async {
    await _withPlatform(TargetPlatform.windows, () async {
      await _pumpStructure(tester, mode: QCopyShellMode.iconRail, width: 520);
      final l10n = _l10n(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(SettingsAnchorBar), findsOneWidget);
      // Labels are hidden on the narrow band…
      expect(
        find.descendant(
          of: find.byKey(const Key('settings_anchor_bar')),
          matching: find.text(l10n.settingsSectionConnection),
        ),
        findsNothing,
      );
      // …and tooltips carry them instead.
      expect(find.byType(Tooltip), findsNWidgets(4));
    });
  });

  testWidgets(
      'AC-T2-5 mobile (Android, <480): AppBar + 3 text chips + widget '
      'section, desktop section absent', (tester) async {
    await _withPlatform(TargetPlatform.android, () async {
      await _pumpStructure(tester, mode: null, width: 390);
      final l10n = _l10n(tester);

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text(l10n.settingsTitle), findsOneWidget);

      // Three chips: 连接 / 偏好 / 关于 — no desktop chip on the phone.
      final chipLabels = tester
          .widgetList<Text>(find.descendant(
            of: find.byKey(const Key('settings_anchor_bar')),
            matching: find.byType(Text),
          ))
          .map((t) => t.data)
          .toList();
      expect(chipLabels, [
        l10n.settingsSectionConnection,
        l10n.settingsSectionPreferences,
        l10n.settingsSectionAbout,
      ]);

      // Merged sections on the phone: no 桌面 section.
      expect(_sectionTitles(tester), [
        l10n.settingsSectionConnection,
        l10n.settingsSectionPreferences,
        l10n.settingsSectionAbout,
      ]);
      // The Android-only widget section still renders (its own group widget).
      expect(find.text(l10n.settingsWidgetSection), findsOneWidget);
    });
  });

  testWidgets('AC-T2-5 iOS: no widget section (Android-only capability)',
      (tester) async {
    await _withPlatform(TargetPlatform.iOS, () async {
      await _pumpStructure(tester, mode: null, width: 390);
      final l10n = _l10n(tester);

      expect(find.text(l10n.settingsWidgetSection), findsNothing);
      expect(_sectionTitles(tester), [
        l10n.settingsSectionConnection,
        l10n.settingsSectionPreferences,
        l10n.settingsSectionAbout,
      ]);
    });
  });

  testWidgets(
      'AC-T3-5 precondition (kept for T-3): a fingerprint mismatch warning '
      'stays ABOVE the anchor bar', (tester) async {
    await _withPlatform(TargetPlatform.windows, () async {
      final events = StreamController<SessionEvent>.broadcast();
      addTearDown(events.close);
      await _pumpStructure(
        tester,
        mode: QCopyShellMode.desktop,
        width: 1200,
        events: events,
      );
      final l10n = _l10n(tester);

      events.add(const SessionFingerprintMismatch());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final warningTop =
          tester.getRect(find.byType(FingerprintWarningBar)).top;
      final anchorTop =
          tester.getRect(find.byKey(const Key('settings_anchor_bar'))).top;
      expect(warningTop, lessThan(anchorTop));
    });
  });
}
