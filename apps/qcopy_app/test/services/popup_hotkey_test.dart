// PopupHotkeyController — 「修改快捷键」的核心：校验、注册、回滚、持久化。
//
// 注册失敗时旷新不落、旧要救回（另一个应用占用组合是最常见的失败），
// 只有 OS 接受了新组合，设置才算数。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/global_hotkey.dart'
    show GlobalHotkey, HotkeyRegistrationException;
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';
import 'package:qcopy_app/services/popup_hotkey.dart';
import 'package:qcopy_app/services/window_preferences.dart';
import 'package:qcopy_sync/qcopy_sync.dart'
    show HotkeyInterface, HotkeyTriggerCallback;

class _FakeHotkey implements HotkeyInterface {
  _FakeHotkey({this.failOn});

  /// The accelerator whose registration throws (simulates an OS conflict).
  final String? failOn;

  final List<String> registered = [];
  int unregisterAllCalls = 0;

  @override
  Future<void> register(
      String accelerator, HotkeyTriggerCallback onTrigger) async {
    if (accelerator == failOn) {
      throw HotkeyRegistrationException('conflict: $accelerator');
    }
    registered.add(accelerator);
  }

  @override
  Future<void> unregisterAll() async => unregisterAllCalls++;
}

/// Memory-backed prefs — no IO, so the test stays synchronous-friendly.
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
  tearDown(() {
    popupHotkeySetting.value = popupHotkeyAccelerator;
    searchHotkeySetting.value = searchHotkeyAccelerator;
  });

  group('tryCanonicalize', () {
    test('normalizes aliases and modifier order', () {
      expect(PopupHotkeyController.tryCanonicalize('Meta+Shift+P'),
          'cmd+shift+p');
      expect(PopupHotkeyController.tryCanonicalize('CTRL+ALT+1'),
          'ctrl+alt+1');
    });

    test('rejects what the registrar cannot arm', () {
      expect(PopupHotkeyController.tryCanonicalize('k'), isNull,
          reason: 'no modifier');
      expect(PopupHotkeyController.tryCanonicalize('shift+k'), isNull,
          reason: 'shift alone just types');
      expect(PopupHotkeyController.tryCanonicalize('cmd+f1'), isNull,
          reason: 'F-keys are outside the registrar vocabulary');
      expect(PopupHotkeyController.tryCanonicalize('cmd+arrowleft'), isNull);
    });

    test('rejects the reserved settings accelerator', () {
      expect(
        PopupHotkeyController.tryCanonicalize(settingsHotkeyAccelerator),
        isNull,
        reason: '⌘, / Ctrl+, opens settings and must stay reserved',
      );
    });

    test('rejects the accelerator the in-app search shortcut owns (2026-12)',
        () {
      // A GLOBAL registration swallows the keystroke before the app sees it:
      // taking Ctrl+F here would silently kill the in-app search shortcut.
      expect(
        PopupHotkeyController.tryCanonicalize(searchHotkeyAccelerator),
        isNull,
        reason: 'the default search combo stays the search combo',
      );
      searchHotkeySetting.value = 'ctrl+j';
      expect(PopupHotkeyController.tryCanonicalize('ctrl+j'), isNull,
          reason: 'a customized search combo is just as reserved');
    });

    test('accepts the full key vocabulary', () {
      expect(PopupHotkeyController.tryCanonicalize('cmd+space'), 'cmd+space');
      expect(PopupHotkeyController.tryCanonicalize('ctrl+j'), 'ctrl+j');
      expect(PopupHotkeyController.tryCanonicalize('alt+9'), 'alt+9');
      // The settings shortcut is reserved on EVERY host (ctrl+comma on
      // Windows, cmd+comma elsewhere) — the popup may never take it.
      expect(
        PopupHotkeyController.tryCanonicalize(
            GlobalHotkey.normalizeAccelerator(settingsHotkeyAccelerator)),
        isNull,
      );
    });

    test('accepts the punctuation vocabulary (2026-11: 特殊字符如 `)', () {
      // Token spelling — what the recorder emits.
      expect(PopupHotkeyController.tryCanonicalize('ctrl+backquote'),
          'ctrl+backquote');
      expect(PopupHotkeyController.tryCanonicalize('cmd+shift+minus'),
          'cmd+shift+minus');
      expect(PopupHotkeyController.tryCanonicalize('alt+bracketleft'),
          'alt+bracketleft');
      expect(PopupHotkeyController.tryCanonicalize('ctrl+alt+backslash'),
          'ctrl+alt+backslash');
      expect(
          PopupHotkeyController.tryCanonicalize('alt+semicolon'), 'alt+semicolon');
      expect(PopupHotkeyController.tryCanonicalize('ctrl+quote'), 'ctrl+quote');
      expect(PopupHotkeyController.tryCanonicalize('alt+slash'), 'alt+slash');
      expect(PopupHotkeyController.tryCanonicalize('ctrl+equal'), 'ctrl+equal');
      // Typed-character spelling canonicalizes onto the same token.
      expect(PopupHotkeyController.tryCanonicalize('ctrl+`'), 'ctrl+backquote');
    });
  });

  group('arm (startup)', () {
    test('arms the persisted accelerator and brings settings along', () async {
      final hotkey = _FakeHotkey();
      final prefs = _MemPrefs()..hotkey = 'cmd+shift+p';
      final controller =
          PopupHotkeyController(hotkey: hotkey, prefs: prefs);

      final armed = await controller.arm();

      expect(armed, 'cmd+shift+p');
      expect(popupHotkeySetting.value, 'cmd+shift+p');
      expect(hotkey.registered,
          ['cmd+shift+p', GlobalHotkey.normalizeAccelerator(settingsHotkeyAccelerator)]);
    });

    test('a stored value that no longer canonicalizes falls back to default',
        () async {
      final hotkey = _FakeHotkey();
      final prefs = _MemPrefs()..hotkey = 'cmd+f13';
      final controller =
          PopupHotkeyController(hotkey: hotkey, prefs: prefs);

      expect(await controller.arm(),
          GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator));
      expect(hotkey.registered.first,
          GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator));
    });
  });

  group('apply / reset', () {
    test('registers, persists and publishes the new accelerator', () async {
      final hotkey = _FakeHotkey();
      final prefs = _MemPrefs();
      final controller =
          PopupHotkeyController(hotkey: hotkey, prefs: prefs);

      await controller.apply('cmd+shift+p');

      expect(popupHotkeySetting.value, 'cmd+shift+p');
      expect(prefs.hotkey, 'cmd+shift+p');
      expect(hotkey.unregisterAllCalls, 1,
          reason: 'the old registration must go before the new one lands');
      expect(hotkey.registered,
          ['cmd+shift+p', GlobalHotkey.normalizeAccelerator(settingsHotkeyAccelerator)]);
    });

    test('a registration conflict re-arms the previous hotkey and persists '
        'nothing', () async {
      final hotkey = _FakeHotkey(failOn: 'cmd+shift+p');
      final prefs = _MemPrefs();
      final controller =
          PopupHotkeyController(hotkey: hotkey, prefs: prefs);
      await controller.arm(); // default armed
      final registrationsBefore = hotkey.registered.length;

      await expectLater(
        controller.apply('cmd+shift+p'),
        throwsA(isA<HotkeyRegistrationException>()),
      );

      expect(prefs.hotkey, isNull, reason: 'a refused combo is not a choice');
      expect(popupHotkeySetting.value,
          GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator),
          reason: 'the setting only changes when the OS accepted it');
      // Rollback: default + settings hotkey re-registered after the refusal.
      expect(
        hotkey.registered.skip(registrationsBefore).toList(),
        contains(
            GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator)),
      );
    });

    test('reset clears the override and arms the default', () async {
      final hotkey = _FakeHotkey();
      final prefs = _MemPrefs()..hotkey = 'cmd+shift+p';
      final controller =
          PopupHotkeyController(hotkey: hotkey, prefs: prefs);
      await controller.arm();

      await controller.reset();

      expect(prefs.hotkey, isNull);
      expect(popupHotkeySetting.value,
          GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator));
    });
  });

  test('the choice really is on disk (real WindowPreferences)', () async {
    final temp = await Directory.systemTemp.createTemp('qcopy_hotkey_test');
    addTearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });
    final prefs = WindowPreferences(resolveBaseDir: () async => temp);
    final controller =
        PopupHotkeyController(hotkey: _FakeHotkey(), prefs: prefs);

    await controller.apply('cmd+shift+p');
    expect(await prefs.loadPopupHotkey(), 'cmd+shift+p');

    await controller.reset();
    expect(await prefs.loadPopupHotkey(), isNull);
  });
}
