// T-42: per-platform accelerator selection.
import 'dart:io';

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
}
