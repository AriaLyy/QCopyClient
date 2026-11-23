// WinAutoPaste —— 「选中即自动填充」Windows 臂：记住前台 → 切回 → Ctrl+V
// 的时序与失败分支。FFI ops 用伪件记录，测试绝不合成真实按键。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/auto_paste.dart';
import 'package:qcopy_app/platform/desktop/win_auto_paste.dart';

/// 手写记录 ops（record typedef 无法被 implement/extend）。
class _OpsLog {
  final log = <String>[];
  int frontmostResult = 0;
  int focusResult = 1;
}

WinAutoPasteOps _recording(_OpsLog rec) => (
      frontmost: () {
        rec.log.add('front:${rec.frontmostResult}');
        return rec.frontmostResult;
      },
      focus: (hwnd) {
        rec.log.add('focus:$hwnd');
        return rec.focusResult;
      },
      press: (vk, {required bool up}) => rec.log.add('$vk:${up ? 'up' : 'down'}'),
      delay: (_) async => rec.log.add('grace'),
    );

// VK codes the arm uses (match win32's VIRTUAL_KEY values).
const _vkControl = 17;
const _vkMenu = 18;
const _vkV = 0x56;

void main() {
  late _OpsLog rec;
  late WinAutoPaste arm;

  setUp(() {
    rec = _OpsLog();
    arm = WinAutoPaste(ops: _recording(rec), switchGrace: Duration.zero);
  });

  test('happy path: Alt tap unlocks the switch, grace, then Ctrl+V',
      () async {
    rec.frontmostResult = 42;
    await arm.saveFrontmost();
    await arm.activateSavedAndPaste();

    expect(rec.log, [
      'front:42',
      '$_vkMenu:down', 'focus:42', '$_vkMenu:up', // Alt 围绕焦点切换
      'grace',
      '$_vkControl:down', '$_vkV:down', '$_vkV:up', '$_vkControl:up',
    ]);
  });

  test('a refused focus switch never pastes (no text into the wrong app)',
      () async {
    rec.frontmostResult = 42;
    rec.focusResult = 0; // SetForegroundWindow denied
    await arm.saveFrontmost();
    await arm.activateSavedAndPaste();

    expect(rec.log, [
      'front:42',
      '$_vkMenu:down', 'focus:42', '$_vkMenu:up',
      // 没有 grace，没有 Ctrl+V。
    ]);
  });

  test('no saved window → no keystrokes at all', () async {
    await arm.activateSavedAndPaste();
    expect(rec.log, isEmpty);
  });

  test('a zero HWND (no foreground window) is not saved', () async {
    rec.frontmostResult = 0;
    await arm.saveFrontmost();
    await arm.activateSavedAndPaste();
    expect(rec.log, ['front:0']);
  });

  test('the saved window is consumed once — a second paste is inert',
      () async {
    rec.frontmostResult = 42;
    await arm.saveFrontmost();
    await arm.activateSavedAndPaste();
    final firstRound = rec.log.length;
    await arm.activateSavedAndPaste();
    expect(rec.log.length, firstRound, reason: 'second call does nothing');
  });

  // Regression (2026-11 bug: 点击历史条目仍不粘贴): the summon site
  // (window_shell's private AutoPaste) and the paste site (the panel's
  // app-wide instance) are TWO AutoPaste objects — the remembered window
  // must cross them or the paste arm finds nothing and silently no-ops.
  test('two AutoPaste instances share one arm — summon saves, panel pastes',
      () async {
    rec.frontmostResult = 42;
    final summonSide = AutoPaste(enabled: true, winArm: arm);
    final pasteSide = AutoPaste(enabled: true, winArm: arm);

    await summonSide.saveFrontmost();
    await pasteSide.activateSavedAndPaste();

    expect(rec.log, [
      'front:42',
      '$_vkMenu:down', 'focus:42', '$_vkMenu:up',
      'grace',
      '$_vkControl:down', '$_vkV:down', '$_vkV:up', '$_vkControl:up',
    ]);
  });
}
