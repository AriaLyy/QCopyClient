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
}
