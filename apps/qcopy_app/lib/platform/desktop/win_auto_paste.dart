/// Windows arm of 「选中即自动填充」(2026-11 user report: 点击历史条目后文本
/// 没有贴进输入框) — Win32 FFI over user32, no runner native code (the
/// [WinPasteboardBackend] pattern).
///
/// [WinAutoPaste.saveFrontmost] captures `GetForegroundWindow()` at
/// strip-staging time; [WinAutoPaste.activateSavedAndPaste] re-activates that
/// window and posts a synthetic Ctrl+V through `SendInput`.
///
/// `SetForegroundWindow` is permission-gated (only the foreground process —
/// or one it blessed — may take focus), so a synthetic Alt tap, the
/// documented workaround, unlocks the switch: the OS then treats this
/// process as user-activated. A short grace after the switch lets the
/// target's focus land before the paste keystrokes fire, or the Ctrl+V goes
/// to whatever still holds focus (QCopy itself included).
///
/// The Win32 surface is injected ([WinAutoPasteOps]) so tests record the key
/// sequence instead of synthesizing real keystrokes into the host session.
library;

import 'dart:ffi';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;

/// The user32 surface the arm needs — a record of plain function seams.
typedef WinAutoPasteOps = ({
  /// `GetForegroundWindow()` — the HWND that currently holds focus (0 = none).
  int Function() frontmost,

  /// `SetForegroundWindow(hwnd)` — nonzero when the switch was granted.
  int Function(int hwnd) focus,

  /// One synthetic keystroke: [vk] down or up.
  void Function(int vk, {required bool up}) press,

  /// Wait (test clock injects zero here).
  Future<void> Function(Duration) delay,
});

/// Real ops over user32 — [SendInput]-backed keystrokes.
WinAutoPasteOps winAutoPasteOpsDefault = (
  frontmost: GetForegroundWindow,
  focus: SetForegroundWindow,
  press: _sendKey,
  delay: Future<void>.delayed,
);

void _sendKey(int vk, {required bool up}) {
  final input = calloc<INPUT>();
  try {
    input.ref.type = INPUT_TYPE.INPUT_KEYBOARD;
    input.ref.ki.wVk = vk;
    input.ref.ki.dwFlags =
        up ? KEYBD_EVENT_FLAGS.KEYEVENTF_KEYUP : 0;
    final sent = SendInput(1, input, sizeOf<INPUT>());
    if (sent != 1) {
      // 0 = the OS dropped the event; the classic cause is UIPI — the
      // target runs elevated and this process does not.
      logPipeline('autopaste.win',
          'SendInput dropped (vk=$vk up=$up) — elevated target?');
    }
  } finally {
    calloc.free(input);
  }
}

/// Windows 「选中即自动填充」engine: remember → re-activate → Ctrl+V.
class WinAutoPaste {
  /// Creates the engine. [ops] defaults to the real user32 surface;
  /// [switchGrace] bounds the focus-switch settle before the paste fires.
  WinAutoPaste({
    WinAutoPasteOps? ops,
    Duration switchGrace = const Duration(milliseconds: 60),
  })  : _ops = ops ?? winAutoPasteOpsDefault,
        _switchGrace = switchGrace;

  static const int _vKeyV = 0x56;

  final WinAutoPasteOps _ops;
  final Duration _switchGrace;

  /// The HWND captured at strip-staging time; null until then.
  int? _savedHwnd;

  /// Records the currently frontmost window (call at strip-staging time).
  Future<void> saveFrontmost() async {
    final hwnd = _ops.frontmost();
    if (hwnd != 0) {
      _savedHwnd = hwnd;
      logPipeline('autopaste.win', 'front remembered: hwnd=$hwnd');
    }
  }

  /// Re-activates the saved window and posts Ctrl+V.
  ///
  /// No saved window, or a refused focus switch, means NO keystrokes —
  /// pasting into whatever happens to hold focus would type into the wrong
  /// app (2026-11 report was exactly text landing nowhere useful).
  Future<void> activateSavedAndPaste() async {
    final hwnd = _savedHwnd;
    _savedHwnd = null;
    if (hwnd == null) {
      logPipeline('autopaste.win',
          'paste skipped — no remembered window (summon site missing?)');
      return;
    }
    // Alt tap around the focus switch: the synthetic Alt makes the OS treat
    // this process as user-activated, which is what SetForegroundWindow
    // demands of a background process.
    _ops.press(VIRTUAL_KEY.VK_MENU, up: false);
    final focused = _ops.focus(hwnd);
    _ops.press(VIRTUAL_KEY.VK_MENU, up: true);
    if (focused == 0) {
      logPipeline('autopaste.win',
          'paste skipped — focus switch to hwnd=$hwnd refused');
      return;
    }
    await _ops.delay(_switchGrace);
    _ops.press(VIRTUAL_KEY.VK_CONTROL, up: false);
    _ops.press(_vKeyV, up: false);
    _ops.press(_vKeyV, up: true);
    _ops.press(VIRTUAL_KEY.VK_CONTROL, up: true);
    logPipeline('autopaste.win', 'pasted into hwnd=$hwnd');
  }
}

/// The process-wide Windows arm (2026-11 bug: 召唤与粘贴各持一个实例).
///
/// The summon site (window_shell's staging) and the paste site (the summary
/// panel's app-wide instance) are two DIFFERENT [AutoPaste] objects; the
/// macOS arm never noticed because the Runner channel holds the state
/// natively, but a Dart-side field would strand the remembered HWND on the
/// instance that never pastes. Every production [AutoPaste] resolves to
/// THIS arm on Windows — the same singleton pattern `minimizeToTraySetting`
/// and `popupHotkeySetting` already use.
final WinAutoPaste winAutoPasteArm = WinAutoPaste();
