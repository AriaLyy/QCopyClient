/// 「选中即自动填充」seam (2026-10, Paste 版式)：the ⌘K strip remembers the
/// app that was frontmost when it was summoned, and picking a text/image clip
/// pastes the content straight back into that app — no manual ⌘V.
///
/// macOS arm (`MacosAutoPasteChannel` on the Runner side):
///   * [saveFrontmost] runs at strip-staging time, BEFORE the window takes
///     focus — afterwards the frontmost app is QCopy itself;
///   * [activateSavedAndPaste] re-activates the saved app and posts ⌘V.
/// Posting synthetic keystrokes requires the 「辅助功能」 permission; until it
/// is granted the native side drops the events silently (the clipboard copy
/// itself is unaffected).
///
/// Windows arm (2026-11, 点击历史条目自动粘贴): [WinAutoPaste] over user32
/// FFI — same two-step contract, no runner native code, and no trust prompt
/// ([isAccessibilityTrusted] stays true).
///
/// Other platforms: not wired yet — the seam degrades to no-ops (callers
/// treat every failure as "auto-paste unavailable", the copy still landed).
library;

import 'dart:io' show Platform;
import 'dart:isolate' show Isolate;

import 'package:flutter/services.dart';

import 'package:qcopy_app/platform/desktop/pasteboard_backend.dart';
import 'package:qcopy_app/platform/desktop/win_auto_paste.dart';
import 'package:qcopy_app/platform/desktop/win_pasteboard_backend.dart';

/// Auto-paste seam (DIP).
class AutoPaste {
  /// Creates the seam. [enabled] defaults to the hosts with a native arm
  /// (macOS Runner channel, Windows FFI) — a runtime check, so the
  /// constructor is intentionally not const. [winArm] is injectable for
  /// tests; production lazily arms it on Windows hosts only.
  /// [winClipboardArm] likewise injects the image-write backend (issue
  /// #202); production resolves [WinPasteboardBackend] on Windows hosts.
  AutoPaste({
    bool? enabled,
    WinAutoPaste? winArm,
    PasteboardBackend? winClipboardArm,
  })  : enabled = enabled ?? (Platform.isMacOS || Platform.isWindows),
        // The process-wide arm, NOT a fresh instance: the summon site and
        // the paste site are different AutoPaste objects (window_shell's
        // own + the app-wide global) and the remembered HWND must cross
        // them — the macOS channel holds it natively, Windows holds it in
        // the shared [winAutoPasteArm].
        _winArm = winArm ?? (Platform.isWindows ? winAutoPasteArm : null),
        _winClipboardArm = winClipboardArm ??
            (Platform.isWindows ? const WinPasteboardBackend() : null);

  /// Whether the native arm exists — false makes every call a no-op, so the
  /// panel flow never has to branch on platform.
  final bool enabled;

  final WinAutoPaste? _winArm;

  final PasteboardBackend? _winClipboardArm;

  static const MethodChannel _channel =
      MethodChannel('com.qcopy.desktop/auto_paste');

  /// Records the currently frontmost app (call at strip-staging time).
  Future<void> saveFrontmost() async {
    if (!enabled) return;
    final win = _winArm;
    if (win != null) return win.saveFrontmost();
    try {
      await _channel.invokeMethod<void>('saveFrontmost');
    } on Object {
      // Channel/native unavailable — auto-paste degrades to copy-only.
    }
  }

  /// Whether Accessibility (辅助功能) trust is granted — required to post the
  /// synthetic ⌘V. [enabled] == false → true (no prompt needed off macOS);
  /// the Windows FFI arm needs no trust grant at all.
  Future<bool> isAccessibilityTrusted() async {
    if (!enabled || _winArm != null) return true;
    try {
      return await _channel.invokeMethod<bool>('isAccessibilityTrusted') ??
          true;
    } on Object {
      return true; // Channel unavailable — never nag on a dead seam.
    }
  }

  /// Asks the system to show its own prompt, which pre-adds the app to the
  /// 辅助功能 list.
  Future<void> requestAccessibility() async {
    if (!enabled) return;
    try {
      await _channel.invokeMethod<void>('requestAccessibility');
    } on Object {
      // See [saveFrontmost].
    }
  }

  /// Opens System Settings directly at 隐私与安全性 → 辅助功能.
  Future<void> openAccessibilitySettings() async {
    if (!enabled) return;
    try {
      await _channel.invokeMethod<void>('openAccessibilitySettings');
    } on Object {
      // See [saveFrontmost].
    }
  }

  /// Puts image bytes on the system pasteboard — the missing half of
  /// 「选中即自动填充」 for pictures (2026-10): the kernel
  /// [ClipboardInterface] only speaks text, so an image clip's payload has to
  /// reach `NSPasteboard` through this arm before the synthetic ⌘V runs.
  ///
  /// False = nothing landed (host without an image arm, undecodable bytes,
  /// dead channel); callers must then NOT paste, otherwise ⌘V delivers the
  /// label text the strip's copy step left behind.
  ///
  /// Windows resolves through the [WinPasteboardBackend] FFI arm (issue
  /// #202: the macOS channel below throws MissingPluginException on this
  /// host, which made every image selection a silent no-op); other hosts
  /// keep the Runner channel (macOS).
  Future<bool> writeImage(Uint8List bytes) async {
    if (!enabled) return false;
    final winClipboard = _winClipboardArm;
    if (winClipboard != null) {
      // Decode / re-encode / per-pixel DIB conversion + the FFI writes run
      // OFF the UI isolate: a multi-MB screenshot would otherwise freeze
      // the composer for seconds (评审 4898).
      return Isolate.run(() => winClipboard.writeImage(bytes));
    }
    try {
      return await _channel.invokeMethod<bool>('writeImage', bytes) ?? false;
    } on Object {
      return false; // See [saveFrontmost].
    }
  }

  /// Re-activates the saved app and posts ⌘V / Ctrl+V (the clipboard already
  /// holds the picked clip at this point).
  Future<void> activateSavedAndPaste() async {
    if (!enabled) return;
    final win = _winArm;
    if (win != null) return win.activateSavedAndPaste();
    try {
      await _channel.invokeMethod<void>('activateSavedAndPaste');
    } on Object {
      // See [saveFrontmost] — degraded to copy-only.
    }
  }
}

/// App-wide instance (the summary panel uses it per selection).
final AutoPaste autoPaste = AutoPaste();
