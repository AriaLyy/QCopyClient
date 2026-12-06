// HotkeySection — the 设置 → 快捷键 group: two rows, one recorder.
//
// The contract under test: the caps shown are ALWAYS the accelerator actually
// in force; an invalid combo never becomes applicable; a registration
// conflict keeps the dialog open with the old hotkey still in force.
//
// 2026-12 (用户: 「搜索框角标的 Ctrl K 不生效」→ 增加两个快捷键设置): the
// group holds BOTH shortcuts — the global popup hotkey and the in-app search
// shortcut. They record through the same dialog, and neither may take the
// other's combo.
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
import 'package:qcopy_app/services/search_hotkey.dart';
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

  String? search;

  @override
  Future<String?> loadSearchHotkey() async => search;

  @override
  Future<void> saveSearchHotkey(String? accelerator) async =>
      search = accelerator;
}

void main() {
  late _FakeHotkey hotkey;
  late _MemPrefs prefs;
  late PopupHotkeyController controller;
  late SearchHotkeyController search;

  setUp(() {
    hotkey = _FakeHotkey();
    prefs = _MemPrefs();
    controller = PopupHotkeyController(hotkey: hotkey, prefs: prefs);
    search = SearchHotkeyController(prefs: prefs);
  });

  tearDown(() {
    // Both notifiers are process-wide; leave the defaults for the next test.
    popupHotkeySetting.value = popupHotkeyAccelerator;
    searchHotkeySetting.value = searchHotkeyAccelerator;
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
        home: Scaffold(
          body: Center(
            child: HotkeySection(
              controller: controller,
              searchController: search,
            ),
          ),
        ),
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

  testWidgets('tapping anywhere on the row opens the recorder', (tester) async {
    await pumpSection(tester);

    // 2026-12 优化: 点击整行（标题/图标/任意空白处）都应弹出录制弹窗，
    // 而不是只认右侧的按键帽。
    await tester.tap(find.text(l10nOf(tester).settingsPopupHotkey));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hotkey_recorder')), findsOneWidget);

    await tester.tap(find.text(l10nOf(tester).settingsCancel));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hotkey_recorder')), findsNothing);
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

  // -------------------------------------------------------------------------
  // 2026-12: the second row — the in-app search shortcut (搜索).
  // -------------------------------------------------------------------------
  final Key popupCaps = const Key('hotkey_caps');
  final Key searchCaps = const Key('hotkey_caps_search');

  /// The keycap labels rendered inside a caps button.
  List<String> capsOf(WidgetTester tester, Key caps) => tester
      .widgetList<Text>(
          find.descendant(of: find.byKey(caps), matching: find.byType(Text)))
      .map((text) => text.data ?? '')
      .toList();

  /// Opens the recorder behind [caps] and presses ⌃⇧G (keys stay held until
  /// [releaseCtrlShiftG] — the same way the popup-row tests record).
  Future<void> recordCtrlShiftG(WidgetTester tester, Key caps) async {
    await tester.tap(find.byKey(caps));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hotkey_recorder')), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyG);
    await tester.pump();
  }

  Future<void> releaseCtrlShiftG(WidgetTester tester) async {
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  testWidgets('the group lists both shortcuts, each spelling its own combo',
      (tester) async {
    await pumpSection(tester);
    final l10n = l10nOf(tester);

    expect(find.text(l10n.settingsPopupHotkey), findsOneWidget);
    expect(find.text(l10n.settingsSearchHotkey), findsOneWidget);
    expect(find.byKey(popupCaps), findsOneWidget);
    expect(find.byKey(searchCaps), findsOneWidget);

    // The search row spells the SEARCH combo — never the popup one it used
    // to be confused with on the rail chip.
    expect(capsOf(tester, searchCaps),
        acceleratorKeyCaps(searchHotkeySetting.value));
    expect(capsOf(tester, popupCaps),
        acceleratorKeyCaps(popupHotkeySetting.value));
    expect(capsOf(tester, searchCaps), isNot(capsOf(tester, popupCaps)),
        reason: '⌘K summons the history strip; it never searches');
  });

  testWidgets('records ⌃⇧G for 搜索, applies it, and the OS is never touched',
      (tester) async {
    await pumpSection(tester);

    await recordCtrlShiftG(tester, searchCaps);
    await tester.tap(find.text(l10nOf(tester).settingsHotkeyApply));
    await tester.pumpAndSettle();
    await releaseCtrlShiftG(tester);

    expect(searchHotkeySetting.value, 'ctrl+shift+g');
    expect(prefs.search, 'ctrl+shift+g');
    expect(hotkey.registered, isEmpty,
        reason: 'in-app shortcut: nothing is registered with the OS');
    expect(
      popupHotkeySetting.value,
      GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator),
      reason: 'the other shortcut is untouched',
    );
    expect(find.byKey(const Key('hotkey_recorder')), findsNothing);
    // The row now spells the new combo.
    expect(capsOf(tester, searchCaps), acceleratorKeyCaps('ctrl+shift+g'));
  });

  testWidgets('搜索 cannot take the popup hotkey\'s combo — and the hint says '
      'why', (tester) async {
    popupHotkeySetting.value = 'cmd+p';
    await pumpSection(tester);

    await tester.tap(find.byKey(searchCaps));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
    await tester.pump();

    expect(find.text(l10nOf(tester).settingsHotkeyReserved), findsOneWidget);
    final apply = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(apply.onPressed, isNull, reason: 'a reserved combo cannot apply');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  });

  testWidgets('nor may the popup hotkey take the 搜索 combo', (tester) async {
    searchHotkeySetting.value = 'cmd+shift+g';
    await pumpSection(tester);

    await tester.tap(find.byKey(popupCaps));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyG);
    await tester.pump();

    expect(find.text(l10nOf(tester).settingsHotkeyReserved), findsOneWidget,
        reason: 'a global registration would swallow the keystroke before '
            'the in-app search shortcut could ever see it');
    final apply = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(apply.onPressed, isNull);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  });

  testWidgets('恢复默认 on the 搜索 row republishes the platform default',
      (tester) async {
    searchHotkeySetting.value = 'cmd+shift+g';
    await pumpSection(tester);

    await tester.tap(find.byKey(searchCaps));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nOf(tester).settingsHotkeyReset));
    await tester.pumpAndSettle();

    expect(searchHotkeySetting.value,
        GlobalHotkey.normalizeAccelerator(searchHotkeyAccelerator));
    expect(prefs.search, isNull);
    expect(find.byKey(const Key('hotkey_recorder')), findsNothing);
  });
}
