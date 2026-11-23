/// Platform-appropriate accelerator strings (T-42, D-F02 Windows arm).
///
/// The history popup summons with ⌘K on macOS and Ctrl+K on Windows
/// (UI design §3.2). Accelerators are canonical strings consumed by
/// [GlobalHotkey.register]; `ctrl` maps to MOD_CONTROL via hotkey_manager,
/// while `meta`/`cmd` must NOT be used on Windows (hotkey_manager maps them
/// to MOD_WIN, which is not the documented shortcut).
///
/// The popup accelerator is user-configurable (设置 → 快捷键, 2026-10): the
/// effective value lives in [popupHotkeySetting] — startup swaps in the
/// persisted choice, the settings page swaps in a new one, and every surface
/// that SHOWS the shortcut (the ⌘K hint chips) reads the same notifier, so
/// what the UI claims is always what the OS has armed.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueNotifier;

/// Global hotkey that summons the history popup on the host platform.
///
/// Canonical form accepted by `GlobalHotkey.register`. This is the DEFAULT;
/// the live value is [popupHotkeySetting].
String get popupHotkeyAccelerator => Platform.isWindows ? 'ctrl+k' : 'cmd+k';

/// Platform-appropriate accelerator for opening settings (⌘, / Ctrl+,).
String get settingsHotkeyAccelerator =>
    Platform.isWindows ? 'ctrl+comma' : 'cmd+comma';

/// The accelerator actually armed right now (canonical form, e.g.
/// `cmd+shift+p`). Same process-wide-notifier pattern as
/// `minimizeToTraySetting`: startup arms it before any widget reads it, and
/// the settings page re-arms it live.
final ValueNotifier<String> popupHotkeySetting =
    ValueNotifier<String>(popupHotkeyAccelerator);

/// Punctuation key tokens the hotkey chain can arm (2026-11 user report:
/// 快捷键不支持 `` ` `` 这类特殊字符). ONE shared vocabulary: the settings
/// recorder matches the typed keycap label against the reverse map, the
/// canonicalizer accepts these tokens, the registrar maps each to its
/// [PhysicalKeyboardKey], and the display cap renders the label verbatim.
/// Tokens are ALL-LOWERCASE on purpose — [GlobalHotkey.normalizeAccelerator]
/// lower-cases every token, so a camelCase token would never match back.
///
/// Labels are the US-ANSI keycaps (the same layout assumption `,` / `.`
/// already carry). Space is not punctuation — it keeps its own token path.
const Map<String, String> kPunctuationKeyLabels = {
  'comma': ',',
  'period': '.',
  'slash': '/',
  'semicolon': ';',
  'quote': "'",
  'backquote': '`',
  'minus': '-',
  'equal': '=',
  'bracketleft': '[',
  'bracketright': ']',
  'backslash': '\\',
};

/// Reverse of [kPunctuationKeyLabels] — keycap label → registrar token.
final Map<String, String> kPunctuationTokensByLabel = {
  for (final entry in kPunctuationKeyLabels.entries) entry.value: entry.key,
};

/// One display cap per key, reading order — `cmd+shift+p` → `⌘ ⇧ P` on
/// macOS, `ctrl+shift+p` → `Ctrl ⇧ P` elsewhere. Key names are not
/// translatable; only the modifier glyph follows the host.
List<String> acceleratorKeyCaps(String accelerator) {
  final caps = <String>[];
  for (final token in accelerator.split('+')) {
    final punctuation = kPunctuationKeyLabels[token];
    final cap = switch (token) {
      'cmd' => Platform.isWindows ? 'Win' : '⌘',
      'ctrl' => Platform.isWindows ? 'Ctrl' : '⌃',
      'alt' => Platform.isWindows ? 'Alt' : '⌥',
      'shift' => '⇧',
      'space' => 'Space',
      _ => punctuation ?? (token.length == 1 ? token.toUpperCase() : token),
    };
    caps.add(cap);
  }
  return caps;
}

/// The whole accelerator as one string — what a tooltip or a screen reader
/// announces.
String acceleratorLabel(String accelerator) =>
    acceleratorKeyCaps(accelerator).join(Platform.isWindows ? ' ' : '');
