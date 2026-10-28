/// 「选中即自动填充」seam (2026-10, Paste 版式)：the ⌘K strip remembers the
/// app that was frontmost when it was summoned, and picking a text/image clip
/// pastes the content straight back into that app — no manual ⌘V.
///
/// macOS arm only (`MacosAutoPasteChannel` on the Runner side):
///   * [saveFrontmost] runs at strip-staging time, BEFORE the window takes
///     focus — afterwards the frontmost app is QCopy itself;
///   * [activateSavedAndPaste] re-activates the saved app and posts ⌘V.
/// Posting synthetic keystrokes requires the 「辅助功能」 permission; until it
/// is granted the native side drops the events silently (the clipboard copy
/// itself is unaffected).
///
/// Other platforms: not wired yet — the seam degrades to no-ops (callers
/// treat every failure as "auto-paste unavailable", the copy still landed).
library;

import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// Auto-paste seam (DIP).
class AutoPaste {
  /// Creates the seam. [enabled] defaults to the macOS host — a runtime
  /// check, so the constructor is intentionally not const.
  AutoPaste({bool? enabled}) : enabled = enabled ?? Platform.isMacOS;

  /// Whether the native arm exists — false makes every call a no-op, so the
  /// panel flow never has to branch on platform.
  final bool enabled;

  static const MethodChannel _channel =
      MethodChannel('com.qcopy.desktop/auto_paste');

  /// Records the currently frontmost app (call at strip-staging time).
  Future<void> saveFrontmost() async {
    if (!enabled) return;
    try {
      await _channel.invokeMethod<void>('saveFrontmost');
    } on Object {
      // Channel/native unavailable — auto-paste degrades to copy-only.
    }
  }

  /// Whether Accessibility (辅助功能) trust is granted — required to post the
  /// synthetic ⌘V. [enabled] == false → true (no prompt needed off macOS).
  Future<bool> isAccessibilityTrusted() async {
    if (!enabled) return true;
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
  /// False = nothing landed (non-macOS host, undecodable bytes, dead channel);
  /// callers must then NOT paste, otherwise ⌘V delivers the label text the
  /// strip's copy step left behind.
  Future<bool> writeImage(Uint8List bytes) async {
    if (!enabled) return false;
    try {
      return await _channel.invokeMethod<bool>('writeImage', bytes) ?? false;
    } on Object {
      return false; // See [saveFrontmost].
    }
  }

  /// Re-activates the saved app and posts ⌘V (the clipboard already holds the
  /// picked clip at this point).
  Future<void> activateSavedAndPaste() async {
    if (!enabled) return;
    try {
      await _channel.invokeMethod<void>('activateSavedAndPaste');
    } on Object {
      // See [saveFrontmost] — degraded to copy-only.
    }
  }
}

/// App-wide instance (the summary panel uses it per selection).
final AutoPaste autoPaste = AutoPaste();
