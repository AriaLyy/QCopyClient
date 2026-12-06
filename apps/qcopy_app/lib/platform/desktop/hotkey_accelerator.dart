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

import 'package:flutter/foundation.dart' show ValueNotifier, setEquals;
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;

import 'package:qcopy_app/platform/desktop/global_hotkey.dart'
    show GlobalHotkey;

/// Global hotkey that summons the history popup on the host platform.
///
/// Canonical form accepted by `GlobalHotkey.register`. This is the DEFAULT;
/// the live value is [popupHotkeySetting].
String get popupHotkeyAccelerator => Platform.isWindows ? 'ctrl+k' : 'cmd+k';

/// IN-APP shortcut that opens the search panel (搜索剪贴板) — `ctrl+f` on
/// Windows, `cmd+f` on macOS: the universal "find" keys.
///
/// In-app on purpose (2026-12): the panel lives in the main window, and a
/// GLOBAL Ctrl+F would break Find in every other application while QCopy
/// runs. The files page keeps its own Ctrl+F (it focuses its search box
/// first), matching how a page's keys beat the shell's.
String get searchHotkeyAccelerator => Platform.isWindows ? 'ctrl+f' : 'cmd+f';

/// Platform-appropriate accelerator for opening settings (⌘, / Ctrl+,).
String get settingsHotkeyAccelerator =>
    Platform.isWindows ? 'ctrl+comma' : 'cmd+comma';

/// The accelerator actually armed right now (canonical form, e.g.
/// `cmd+shift+p`). Same process-wide-notifier pattern as
/// `minimizeToTraySetting`: startup arms it before any widget reads it, and
/// the settings page re-arms it live.
final ValueNotifier<String> popupHotkeySetting =
    ValueNotifier<String>(popupHotkeyAccelerator);

/// The in-app search accelerator in force RIGHT NOW (canonical form). Startup
/// publishes the persisted choice here (default when nothing is), the
/// settings page swaps in a new one, and both the search-field keycap chips
/// and the key listener read the same notifier — what the UI claims is what
/// the keyboard does.
final ValueNotifier<String> searchHotkeySetting =
    ValueNotifier<String>(searchHotkeyAccelerator);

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

/// Keys the shortcut chain can actually arm (see
/// `HotkeyManagerRegistrar._keyForToken`); a combo outside this vocabulary
/// would silently register as `k`.
final Set<String> kAcceleratorKeyTokens = {
  for (var c = 'a'.codeUnitAt(0); c <= 'z'.codeUnitAt(0); c++)
    String.fromCharCode(c),
  for (var d = 0; d <= 9; d++) '$d',
  ...kPunctuationKeyLabels.keys,
  'space',
};

/// Canonicalizes [raw] into a registrable accelerator, or returns null when
/// it is not one: it needs ≥1 main modifier (cmd/ctrl/alt — shift alone just
/// types) and exactly one key the registrar can arm.
///
/// Modifier order is normalized (cmd, ctrl, alt, shift) so two spellings of
/// the same combo compare equal. Pure vocabulary — which combos are RESERVED
/// is each shortcut's own call (`PopupHotkeyController.tryCanonicalize`,
/// `SearchHotkeyController.tryCanonicalize`).
String? canonicalizeAccelerator(String raw) {
  final tokens = GlobalHotkey.normalizeAccelerator(raw).split('+');
  if (tokens.length < 2) return null;
  // Accept the typed-character spelling too (`ctrl+`` == `ctrl+backquote`)
  // so a hand-edited or legacy value still canonicalizes.
  final key = kPunctuationTokensByLabel[tokens.last] ?? tokens.last;
  if (!kAcceleratorKeyTokens.contains(key)) return null;
  const order = ['cmd', 'ctrl', 'alt', 'shift'];
  final mods = tokens.sublist(0, tokens.length - 1).toSet();
  if (mods.difference(order.toSet()).isNotEmpty) return null;
  if (!mods.contains('cmd') && !mods.contains('ctrl') && !mods.contains('alt')) {
    return null; // shift+k (or a bare key) is typing, not a shortcut
  }
  return [
    for (final m in order)
      if (mods.contains(m)) m,
    key,
  ].join('+');
}

/// The registrar-vocabulary token of a pressed key, or null for keys no
/// shortcut can use (arrows, F-keys, tab, …).
///
/// ONE vocabulary for both ends of a shortcut: the settings recorder stores
/// what this returns, and the in-app key listener compares against it — so
/// a combo that recorded is, by construction, a combo that fires.
String? acceleratorKeyToken(LogicalKeyboardKey key) {
  // Space first: its keycap label is a single blank, which would otherwise
  // fall through to the (empty) punctuation lookup.
  if (key == LogicalKeyboardKey.space) return 'space';
  final label = key.keyLabel;
  if (label.length != 1) return null;
  final lower = label.toLowerCase();
  final code = lower.codeUnitAt(0);
  final isLetter = code >= 'a'.codeUnitAt(0) && code <= 'z'.codeUnitAt(0);
  final isDigit = code >= '0'.codeUnitAt(0) && code <= '9'.codeUnitAt(0);
  if (isLetter || isDigit) return lower;
  return kPunctuationTokensByLabel[label];
}

/// Whether [event] is the press of [accelerator] (canonical form): exactly
/// its modifiers held and its key going down — an extra modifier is a
/// different combo, and a key-up (or auto-repeat) never matches.
bool isAcceleratorPress(KeyEvent event, String accelerator) {
  if (event is! KeyDownEvent) return false;
  final tokens = GlobalHotkey.normalizeAccelerator(accelerator).split('+');
  final held = HardwareKeyboard.instance;
  final pressed = <String>{
    if (held.isMetaPressed) 'cmd',
    if (held.isControlPressed) 'ctrl',
    if (held.isAltPressed) 'alt',
    if (held.isShiftPressed) 'shift',
  };
  final expected = tokens.sublist(0, tokens.length - 1).toSet();
  return setEquals(pressed, expected) &&
      acceleratorKeyToken(event.logicalKey) == tokens.last;
}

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
