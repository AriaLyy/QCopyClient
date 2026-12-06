// T-42: per-platform accelerator selection.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/global_hotkey.dart';
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';

void main() {
  group('popupHotkeyAccelerator (AC-T42-1)', () {
    test('Windows host selects ctrl+k, macOS selects cmd+k', () {
      final accelerator = popupHotkeyAccelerator;
      if (Platform.isWindows) {
        expect(accelerator, 'ctrl+k');
      } else if (Platform.isMacOS) {
        expect(accelerator, 'cmd+k');
      }
    });

    test('selected accelerator survives GlobalHotkey canonicalization', () {
      // 'ctrl' must NOT be rewritten by normalizeAccelerator (only meta→cmd);
      // guarantees the Windows arm never degrades into a MOD_WIN binding.
      expect(GlobalHotkey.normalizeAccelerator('ctrl+k'), 'ctrl+k');
      expect(GlobalHotkey.normalizeAccelerator('Ctrl+K'), 'ctrl+k');
      expect(GlobalHotkey.normalizeAccelerator('meta+k'), 'cmd+k');
    });
  });

  group('settingsHotkeyAccelerator (AC-T42-2)', () {
    test('Windows host selects ctrl+comma', () {
      final accelerator = settingsHotkeyAccelerator;
      if (Platform.isWindows) {
        expect(accelerator, 'ctrl+comma');
      } else if (Platform.isMacOS) {
        expect(accelerator, 'cmd+comma');
      }
    });
  });

  group('punctuation vocabulary (2026-11: 特殊字符如 `)', () {
    test('the token/label maps are exact inverses', () {
      expect(kPunctuationTokensByLabel['`'], 'backquote');
      expect(kPunctuationKeyLabels['backquote'], '`');
      expect(
        kPunctuationTokensByLabel.keys.toSet(),
        kPunctuationKeyLabels.values.toSet(),
        reason: 'every label must have exactly one token',
      );
    });

    test('keycaps render punctuation verbatim, never upper-cased', () {
      expect(acceleratorKeyCaps('ctrl+backquote'),
          Platform.isWindows ? ['Ctrl', '`'] : ['⌃', '`']);
      expect(acceleratorKeyCaps('cmd+shift+minus'),
          Platform.isWindows ? ['Win', '⇧', '-'] : ['⌘', '⇧', '-']);
      expect(acceleratorKeyCaps('alt+bracketleft'),
          Platform.isWindows ? ['Alt', '['] : ['⌥', '[']);
      // Pre-existing behaviour unchanged: comma renders as the keycap.
      expect(acceleratorKeyCaps('ctrl+comma'),
          Platform.isWindows ? ['Ctrl', ','] : ['⌃', ',']);
    });
  });

  // -------------------------------------------------------------------------
  // 2026-12 搜索快捷键 (用户: 搜索框角标的 Ctrl K 不生效) — the search panel
  // gets its own IN-APP shortcut, separate from the global popup hotkey.
  // -------------------------------------------------------------------------
  group('searchHotkeyAccelerator', () {
    test('Windows host selects ctrl+f, macOS selects cmd+f', () {
      if (Platform.isWindows) {
        expect(searchHotkeyAccelerator, 'ctrl+f');
      } else if (Platform.isMacOS) {
        expect(searchHotkeyAccelerator, 'cmd+f');
      }
    });

    test('never collides with the popup or the settings accelerator', () {
      expect(searchHotkeyAccelerator, isNot(popupHotkeyAccelerator));
      expect(searchHotkeyAccelerator, isNot(settingsHotkeyAccelerator));
    });
  });

  group('acceleratorKeyToken — the recorder and the in-app matcher share ONE '
      'vocabulary', () {
    test('letters / digits / space map to the registrar tokens', () {
      expect(acceleratorKeyToken(LogicalKeyboardKey.keyF), 'f');
      expect(acceleratorKeyToken(LogicalKeyboardKey.digit9), '9');
      expect(acceleratorKeyToken(LogicalKeyboardKey.space), 'space');
    });

    test('punctuation maps through the shared label table', () {
      expect(acceleratorKeyToken(LogicalKeyboardKey.backquote), 'backquote');
      expect(acceleratorKeyToken(LogicalKeyboardKey.comma), 'comma');
      expect(acceleratorKeyToken(LogicalKeyboardKey.bracketRight),
          'bracketright');
    });

    test('keys the registrar cannot arm have no token', () {
      expect(acceleratorKeyToken(LogicalKeyboardKey.f1), isNull);
      expect(acceleratorKeyToken(LogicalKeyboardKey.arrowLeft), isNull);
      expect(acceleratorKeyToken(LogicalKeyboardKey.escape), isNull);
      expect(acceleratorKeyToken(LogicalKeyboardKey.enter), isNull);
    });
  });

  group('isAcceleratorPress', () {
    testWidgets('matches the exact modifiers plus the key — nothing more, '
        'nothing less', (tester) async {
      KeyEvent? last;
      bool record(KeyEvent event) {
        last = event;
        return false;
      }

      HardwareKeyboard.instance.addHandler(record);
      addTearDown(() => HardwareKeyboard.instance.removeHandler(record));
      final accelerator = GlobalHotkey.normalizeAccelerator(
          searchHotkeyAccelerator); // ctrl+f / cmd+f
      final modifier = Platform.isWindows
          ? LogicalKeyboardKey.controlLeft
          : LogicalKeyboardKey.metaLeft;

      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      expect(isAcceleratorPress(last!, accelerator), isTrue);

      // An extra modifier makes it a different combo.
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      expect(isAcceleratorPress(last!, accelerator), isFalse,
          reason: 'Ctrl+Shift+F is not Ctrl+F');

      // Another key under the same modifiers is not it either.
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyG);
      expect(isAcceleratorPress(last!, accelerator), isFalse);

      // Key-up is never the trigger (the panel would toggle twice per press).
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyG);
      expect(isAcceleratorPress(last!, accelerator), isFalse,
          reason: 'a KeyUpEvent must not match');

      await tester.sendKeyUpEvent(modifier);
    });

    testWidgets('follows the LIVE setting: what was recorded is what fires',
        (tester) async {
      KeyEvent? last;
      bool record(KeyEvent event) {
        last = event;
        return false;
      }

      HardwareKeyboard.instance.addHandler(record);
      addTearDown(() => HardwareKeyboard.instance.removeHandler(record));
      addTearDown(() =>
          searchHotkeySetting.value = searchHotkeyAccelerator);
      searchHotkeySetting.value = 'ctrl+shift+g';

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyG);
      expect(isAcceleratorPress(last!, searchHotkeySetting.value), isTrue);

      // The default no longer matches once the user picked another combo.
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      expect(isAcceleratorPress(last!, searchHotkeySetting.value), isFalse);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });
  });
}
