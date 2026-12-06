// SearchHotkeyController — the IN-APP 搜索 shortcut (2026-12 用户报告「搜索框
// 角标的 Ctrl K 不生效」: the chip read the popup hotkey, which opens the
// history strip, and nothing opened the search panel).
//
// In-app only: no OS registration, so nothing can be refused — the setting is
// validation + persistence + the process-wide notifier the chips and the key
// listener read. ONE rule keeps it honest: the combo must never be one the
// GLOBAL popup hotkey owns, because the OS swallows that keystroke before the
// app ever sees it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/global_hotkey.dart'
    show GlobalHotkey;
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';
import 'package:qcopy_app/services/search_hotkey.dart';
import 'package:qcopy_app/services/window_preferences.dart';

/// Memory-backed prefs — no IO, so the test stays synchronous-friendly.
class _MemPrefs extends WindowPreferences {
  _MemPrefs() : super(resolveBaseDir: _noIo);

  static Future<Directory> _noIo() async =>
      throw UnsupportedError('memory prefs do no IO');

  String? search;

  @override
  Future<String?> loadSearchHotkey() async => search;

  @override
  Future<void> saveSearchHotkey(String? accelerator) async =>
      search = accelerator;
}

void main() {
  tearDown(() {
    // Both notifiers are process-wide; leave the defaults for the next test.
    searchHotkeySetting.value = searchHotkeyAccelerator;
    popupHotkeySetting.value = popupHotkeyAccelerator;
  });

  final String defaultAccelerator =
      GlobalHotkey.normalizeAccelerator(searchHotkeyAccelerator);

  group('tryCanonicalize', () {
    test('normalizes aliases and modifier order like the popup hotkey', () {
      expect(SearchHotkeyController.tryCanonicalize('CTRL+SHIFT+G'),
          'ctrl+shift+g');
      expect(SearchHotkeyController.tryCanonicalize('Meta+F'), 'cmd+f');
      // Typed-character spelling lands on the same token.
      expect(SearchHotkeyController.tryCanonicalize('ctrl+`'),
          'ctrl+backquote');
    });

    test('rejects what no shortcut can be', () {
      expect(SearchHotkeyController.tryCanonicalize('f'), isNull,
          reason: 'no modifier');
      expect(SearchHotkeyController.tryCanonicalize('shift+f'), isNull,
          reason: 'shift alone just types');
      expect(SearchHotkeyController.tryCanonicalize('cmd+f1'), isNull,
          reason: 'F-keys are outside the vocabulary');
      expect(SearchHotkeyController.tryCanonicalize('cmd+arrowleft'), isNull);
    });

    test('rejects the reserved settings accelerator', () {
      expect(SearchHotkeyController.tryCanonicalize(settingsHotkeyAccelerator),
          isNull,
          reason: '⌘, / Ctrl+, is a global hotkey — the app never sees it');
    });

    test('rejects the accelerator the GLOBAL popup hotkey owns', () {
      // Default Ctrl+K / ⌘K …
      expect(
        SearchHotkeyController.tryCanonicalize(popupHotkeyAccelerator),
        isNull,
        reason: 'the OS registration swallows the keystroke before the app '
            'sees it — an in-app Ctrl+K would be dead on arrival',
      );
      // … and whatever the user re-armed it to.
      popupHotkeySetting.value = 'ctrl+shift+p';
      expect(SearchHotkeyController.tryCanonicalize('ctrl+shift+p'), isNull);
    });
  });

  group('arm (startup)', () {
    test('publishes the persisted accelerator', () async {
      final controller =
          SearchHotkeyController(prefs: _MemPrefs()..search = 'ctrl+shift+g');

      final armed = await controller.arm();

      expect(armed, 'ctrl+shift+g');
      expect(searchHotkeySetting.value, 'ctrl+shift+g');
    });

    test('a stored value that no longer canonicalizes falls back to default',
        () async {
      // The popup hotkey was later moved onto this combo (or it simply is
      // outside the vocabulary): a dead shortcut must never be published.
      final controller = SearchHotkeyController(
        prefs: _MemPrefs()
          ..search = GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator),
      );

      expect(await controller.arm(), defaultAccelerator);
      expect(searchHotkeySetting.value, defaultAccelerator);
    });
  });

  group('apply / reset', () {
    test('persists and publishes; the platform default clears the override',
        () async {
      final prefs = _MemPrefs();
      final controller = SearchHotkeyController(prefs: prefs);

      await controller.apply('cmd+shift+g');
      expect(searchHotkeySetting.value, 'cmd+shift+g');
      expect(prefs.search, 'cmd+shift+g');

      await controller.apply(defaultAccelerator);
      expect(prefs.search, isNull,
          reason: 'the default is not a choice — nothing to persist');
    });

    test('reset clears the override and publishes the default', () async {
      final prefs = _MemPrefs()..search = 'cmd+shift+g';
      final controller = SearchHotkeyController(prefs: prefs);
      await controller.arm();

      await controller.reset();

      expect(prefs.search, isNull);
      expect(searchHotkeySetting.value, defaultAccelerator);
    });
  });

  test('the choice really is on disk (real WindowPreferences)', () async {
    final temp = await Directory.systemTemp.createTemp('qcopy_search_hotkey');
    addTearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });
    final prefs = WindowPreferences(resolveBaseDir: () async => temp);
    final controller = SearchHotkeyController(prefs: prefs);

    await controller.apply('cmd+shift+g');
    expect(await prefs.loadSearchHotkey(), 'cmd+shift+g');

    await controller.reset();
    expect(await prefs.loadSearchHotkey(), isNull);
  });
}
