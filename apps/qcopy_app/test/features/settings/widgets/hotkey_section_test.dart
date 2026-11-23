// HotkeySection — the settings row that records a new popup hotkey.
//
// The contract under test: the caps shown are ALWAYS the accelerator actually
// armed; an invalid combo never becomes applicable; a registration conflict
// keeps the dialog open with the old hotkey still in force.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/settings/widgets/hotkey_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/desktop/global_hotkey.dart'
    show GlobalHotkey, HotkeyRegistrationException;
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';
import 'package:qcopy_app/services/popup_hotkey.dart';
import 'package:qcopy_app/services/window_preferences.dart';
import 'package:qcopy_sync/qcopy_sync.dart'
    show HotkeyInterface, HotkeyTriggerCallback;

class _FakeHotkey implements HotkeyInterface {
  _FakeHotkey({this.failOn});
  final String? failOn;
  final List<String> registered = [];

  @override
  Future<void> register(
      String accelerator, HotkeyTriggerCallback onTrigger) async {
    if (accelerator == failOn) {
      throw HotkeyRegistrationException('conflict: $accelerator');
    }
    registered.add(accelerator);
  }

  @override
  Future<void> unregisterAll() async {}
}

/// Memory-backed preferences (real file IO deadlocks the FakeAsync zone).
class _MemPrefs extends WindowPreferences {
  _MemPrefs() : super(resolveBaseDir: _noIo);

  static Future<Directory> _noIo() async =>
      throw UnsupportedError('memory prefs do no IO');

  String? hotkey;

  @override
  Future<String?> loadPopupHotkey() async => hotkey;

  @override
  Future<void> savePopupHotkey(String? accelerator) async =>
      hotkey = accelerator;
}

void main() {
  late _FakeHotkey hotkey;
  late _MemPrefs prefs;
  late PopupHotkeyController controller;

  setUp(() {
    hotkey = _FakeHotkey();
    prefs = _MemPrefs();
    controller = PopupHotkeyController(hotkey: hotkey, prefs: prefs);
  });

  tearDown(() {
    // The notifier is process-wide; leave the default for the next test.
    popupHotkeySetting.value = popupHotkeyAccelerator;
  });

  Future<void> pumpSection(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Center(child: HotkeySection(controller: controller))),
      ),
    );
    await tester.pumpAndSettle();
  }

  AppLocalizations l10nOf(WidgetTester tester) => AppLocalizations.of(
        tester.element(find.byType(HotkeySection)),
      )!;

  testWidgets('shows the accelerator that is armed right now', (tester) async {
    await pumpSection(tester);

    expect(find.text(l10nOf(tester).settingsPopupHotkey), findsOneWidget);
    // Default on this host: ⌘ K / Ctrl K — one cap per keycap.
    expect(acceleratorKeyCaps(popupHotkeySetting.value).length, 2);
  });

  testWidgets('records ⌘P, applies it, and the caps follow', (tester) async {
    await pumpSection(tester);

    await tester.tap(find.byKey(const Key('hotkey_caps')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hotkey_recorder')), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
    await tester.pump();

    await tester.tap(find.text(l10nOf(tester).settingsHotkeyApply));
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);

    expect(popupHotkeySetting.value, 'cmd+p');
    expect(prefs.hotkey, 'cmd+p');
    expect(hotkey.registered, contains('cmd+p'));
    // The dialog is gone and the row now spells the new combo.
    expect(find.byKey(const Key('hotkey_recorder')), findsNothing);
    expect(find.byKey(const Key('hotkey_caps')),
        findsOneWidget);
  });

  testWidgets('records ⌘`, applies it, and the caps follow (2026-11: 特殊字符如 `)',
      (tester) async {
    await pumpSection(tester);

    await tester.tap(find.byKey(const Key('hotkey_caps')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hotkey_recorder')), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.backquote);
    await tester.pump();

    await tester.tap(find.text(l10nOf(tester).settingsHotkeyApply));
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.backquote);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);

    expect(popupHotkeySetting.value, 'cmd+backquote');
    expect(prefs.hotkey, 'cmd+backquote');
    expect(hotkey.registered, contains('cmd+backquote'));
    expect(find.byKey(const Key('hotkey_recorder')), findsNothing);
  });

  testWidgets('a modifier-less combo is reported and not applicable',
      (tester) async {
    await pumpSection(tester);

    await tester.tap(find.byKey(const Key('hotkey_caps')));
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
    await tester.pump();

    expect(find.text(l10nOf(tester).settingsHotkeyInvalid), findsOneWidget);
    final apply =
        tester.widget<FilledButton>(find.byType(FilledButton));
    expect(apply.onPressed, isNull, reason: 'invalid combos cannot apply');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });

  testWidgets('a registration conflict keeps the old hotkey in force',
      (tester) async {
    hotkey = _FakeHotkey(failOn: 'cmd+p');
    controller = PopupHotkeyController(hotkey: hotkey, prefs: prefs);
    await pumpSection(tester);

    await tester.tap(find.byKey(const Key('hotkey_caps')));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    await tester.tap(find.text(l10nOf(tester).settingsHotkeyApply));
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);

    expect(find.text(l10nOf(tester).settingsHotkeyConflict), findsOneWidget);
    expect(find.byKey(const Key('hotkey_recorder')), findsOneWidget,
        reason: 'the dialog stays open so the user can try another combo');
    expect(prefs.hotkey, isNull);
    expect(popupHotkeySetting.value,
        GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator));
  });

  testWidgets('恢复默认 re-arms the platform default', (tester) async {
    popupHotkeySetting.value = 'cmd+shift+p';
    await pumpSection(tester);

    await tester.tap(find.byKey(const Key('hotkey_caps')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nOf(tester).settingsHotkeyReset));
    await tester.pumpAndSettle();

    expect(popupHotkeySetting.value,
        GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator));
    expect(prefs.hotkey, isNull);
    expect(find.byKey(const Key('hotkey_recorder')), findsNothing);
  });
}
