// MinimizeToTraySection — the Settings switch drives both the persisted
// preference and the process-wide notifier the window listener reads.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/settings/widgets/minimize_to_tray_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/services/window_preferences.dart';

/// Memory-backed preferences (real file IO deadlocks the FakeAsync zone).
class _MemoryPrefs extends WindowPreferences {
  _MemoryPrefs() : super(resolveBaseDir: _noIo);

  static Future<Directory> _noIo() async =>
      throw UnsupportedError('memory prefs do no IO');

  bool value = true;
  int saves = 0;

  @override
  Future<bool> loadMinimizeToTray() async => value;

  @override
  Future<void> saveMinimizeToTray(bool v) async {
    saves++;
    value = v;
  }
}

void main() {
  tearDown(() {
    // Reset the process-wide switch between tests.
    minimizeToTraySetting.value = true;
  });

  /// [width] is the real desktop settings card width — the hint has to stay on
  /// one line there, not wrap into the switch.
  Future<void> pumpSection(WidgetTester tester, _MemoryPrefs prefs,
      {double width = 300, Locale? locale}) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: MinimizeToTraySection(prefs: prefs),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the hint states what ✕ does in the CURRENT switch state',
      (tester) async {
    final prefs = _MemoryPrefs()..value = false;
    await pumpSection(tester, prefs);

    final switchWidget = tester.widget<Switch>(find.byType(Switch));
    expect(switchWidget.value, isFalse);
    // Off: the row says what actually happens, not what enabling would do.
    expect(find.textContaining('✕ quits the app'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pump();

    expect(find.textContaining('✕ hides to the tray'), findsOneWidget);
    expect(find.textContaining('✕ quits the app'), findsNothing);
    // The section title lives in the card header — never repeated in the row.
    expect(find.text('Minimize to tray on close'), findsNothing);
  });

  testWidgets('the Chinese hint stays on one line at the card width',
      (tester) async {
    final prefs = _MemoryPrefs()..value = true;
    await pumpSection(tester, prefs, locale: const Locale('zh'));

    // 开启态：一行放得下，不会挤到开关下面。
    expect(tester.getSize(find.byType(Text)).height, lessThan(22));

    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(tester.getSize(find.byType(Text)).height, lessThan(22));
  });

  testWidgets('toggling the switch persists AND flips the process-wide '
      'notifier the window listener reads', (tester) async {
    final prefs = _MemoryPrefs()..value = true;
    await pumpSection(tester, prefs);

    await tester.tap(find.byType(Switch));
    await tester.pump();

    expect(prefs.saves, 1);
    expect(prefs.value, isFalse);
    expect(minimizeToTraySetting.value, isFalse);
  });
}
