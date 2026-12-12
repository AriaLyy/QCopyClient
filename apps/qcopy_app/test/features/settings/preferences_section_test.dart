// PreferencesSection / DesktopSection gating tests (T-4, settings redesign
// 2026-12).
//
// The merged 偏好 section hosts the notification / theme / language rows; the
// merged 桌面 section hosts autostart, tray, the sync-limit choice chips and
// the two shortcut rows with real key caps. Density contract (PRD AS-5):
// desktop-band rows use settingsRowHeightDesktop (44) and the segmented
// controls sit in the settingsControlHeightDesktop (28) box; the mobile band
// keeps the 56 row floor / 48dp touch target.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/desktop_section.dart';
import 'package:qcopy_app/features/settings/widgets/preferences_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';

class _FakeNotifications extends AndroidNotifications {
  _FakeNotifications({required this.status});

  NotificationPermissionStatus status;
  int requests = 0;

  @override
  Future<NotificationPermissionStatus> permissionStatus() async => status;

  @override
  Future<NotificationPermissionStatus> requestPermission() async {
    requests++;
    status = NotificationPermissionStatus.granted;
    return status;
  }
}

ProviderContainer? _containerOf;

Widget _host({
  required double width,
  Widget? child,
  _FakeNotifications? notifications,
}) {
  _containerOf ??= ProviderContainer(overrides: [
    if (notifications != null)
      mobileNotificationsProvider.overrideWithValue(notifications),
  ]);
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    theme: QCopyTheme.lightTheme,
    home: MediaQuery(
      data: MediaQueryData(size: Size(width, 800)),
      child: UncontrolledProviderScope(
        container: _containerOf!,
        child: Scaffold(
          body: SingleChildScrollView(
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
}

AppLocalizations _l10n(WidgetTester tester) => AppLocalizations.of(
      tester.element(find.byType(PreferencesSection).first),
    )!;
AppLocalizations _l10nFor(WidgetTester tester, Type section) =>
    AppLocalizations.of(tester.element(find.byType(section).first))!;

void main() {
  tearDown(() {
    _containerOf?.dispose();
    _containerOf = null;
  });

  testWidgets('preferences renders notification / theme / language rows and '
      'the theme segment writes themeModeProvider', (tester) async {
    await tester.pumpWidget(_host(
      width: 1200,
      notifications: _FakeNotifications(
          status: NotificationPermissionStatus.granted),
      child: const PreferencesSection(showNotifications: true),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final l10n = _l10n(tester);

    expect(find.text(l10n.settingsNotificationsLabel), findsOneWidget);
    expect(find.text(l10n.settingsThemeLabel), findsOneWidget);
    expect(find.text(l10n.settingsLanguageLabel), findsOneWidget);
    // "Follow system" legitimately appears in BOTH the theme and language
    // segments (en ARB uses the same string) — assert presence, not count.
    expect(find.text(l10n.settingsThemeSystem), findsWidgets);

    await tester.tap(find.text(l10n.settingsThemeDark));
    await tester.pumpAndSettle();
    expect(_containerOf!.read(themeModeProvider), ThemeMode.dark);
  });

  testWidgets('desktop section renders switches, limit chips and key caps',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.pumpWidget(_host(
        width: 1200,
        child: const DesktopSection(),
      ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final l10n = _l10nFor(tester, DesktopSection);

    // Autostart + tray switches.
    expect(find.text(l10n.settingsAutostart), findsOneWidget);
    expect(find.text(l10n.settingsMinimizeToTray), findsOneWidget);
    // autostart + tray + the sync-limit banner switch.
    expect(find.byType(Switch), findsNWidgets(3));
    // Limit chips.
    expect(find.text('5 MB'), findsOneWidget);
    expect(find.text(l10n.settingsSyncLimitCustom), findsOneWidget);
    // Key caps for the two shortcuts.
    expect(find.text('Ctrl'), findsNWidgets(2));
    expect(find.text('K'), findsOneWidget);
    expect(find.text('F'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('AC-T4-1 density: desktop-band rows use the 44 token; the '
      'compact band keeps the 56 floor', (tester) async {
    // Desktop band (≥640): every row's min height is the 44 token.
    await tester.pumpWidget(_host(
      width: 1200,
      child: const PreferencesSection(showNotifications: false),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final l10n = _l10n(tester);

    final rowFinder = find.ancestor(
      of: find.text(l10n.settingsThemeLabel),
      matching: find.byWidgetPredicate(
        (w) => w is ConstrainedBox && w.constraints.minHeight > 0,
      ),
    );
    final heights = tester
        .widgetList<ConstrainedBox>(rowFinder)
        .map((c) => c.constraints.minHeight)
        .toList();
    expect(heights, contains(QCopySettingsDimens.settingsRowHeightDesktop));

    // Compact band (<480): the 56 floor survives (48dp touch target).
    await tester.pumpWidget(_host(
      width: 390,
      child: const PreferencesSection(showNotifications: false),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final compactHeights = tester
        .widgetList<ConstrainedBox>(
          find.ancestor(
            of: find.text(l10n.settingsThemeLabel),
            matching: find.byWidgetPredicate(
              (w) => w is ConstrainedBox && w.constraints.minHeight > 0,
            ),
          ),
        )
        .map((c) => c.constraints.minHeight)
        .toList();
    expect(compactHeights, contains(QCopySettingsDimens.rowMinHeight));
    expect(compactHeights,
        everyElement(greaterThanOrEqualTo(QCopyCompactDimens.touchTargetMin)));
  });

  testWidgets('AC-T4-1 the desktop control box wraps the segmented control '
      'in the 28 token height', (tester) async {
    await tester.pumpWidget(_host(
      width: 1200,
      child: const PreferencesSection(showNotifications: false),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    final boxes = tester
        .widgetList<SizedBox>(
          find.byWidgetPredicate(
            (w) =>
                w is SizedBox &&
                w.height == QCopySettingsDimens.settingsControlHeightDesktop,
          ),
        )
        .toList();
    expect(boxes, isNotEmpty);
  });

  testWidgets('AC-T4-3 dark-band smoke: both sections render without '
      'exceptions and without bare colors crashing', (tester) async {
    await tester.pumpWidget(
      // Dark host: reuse the light harness theme but flip brightness via the
      // dark theme to exercise the isLight branches.
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        theme: QCopyTheme.darkTheme,
        home: UncontrolledProviderScope(
          container: ProviderContainer(),
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: const [
                  PreferencesSection(showNotifications: false),
                  DesktopSection(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.takeException(), isNull);
  });
}
