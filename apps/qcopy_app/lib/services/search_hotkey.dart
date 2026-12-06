/// 「搜索」shortcut controller (设置 → 快捷键, 2026-12): owns the IN-APP
/// search shortcut end to end — persistence ([WindowPreferences]) and the
/// process-wide [searchHotkeySetting] every search-field keycap chip and the
/// shell key listener read.
///
/// In-app on purpose: the panel lives in the main window and nothing is
/// registered with the OS, so no combination can be refused. ONE rule keeps
/// the two shortcuts apart: the combo must never be one the GLOBAL popup
/// hotkey owns (or the settings accelerator) — the OS swallows that keystroke
/// before the app ever sees it, so an in-app Ctrl+K would be dead on arrival.
///
/// Startup publishes the persisted choice through [arm]; the settings page
/// applies changes through [apply] / [reset].
library;

import 'package:flutter/foundation.dart' show ValueListenable;

import 'package:qcopy_app/platform/desktop/global_hotkey.dart'
    show GlobalHotkey;
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';
import 'package:qcopy_app/services/shortcut_setting.dart';
import 'package:qcopy_app/services/window_preferences.dart';

/// Owns the in-app search shortcut's persistence + publication.
class SearchHotkeyController implements ShortcutSetting {
  /// Creates the controller. The seam is injectable (tests use doubles).
  SearchHotkeyController({required WindowPreferences prefs}) : _prefs = prefs;

  final WindowPreferences _prefs;

  /// Canonicalizes [raw] into an applicable accelerator, or returns null when
  /// it is not one: it needs ≥1 main modifier (cmd/ctrl/alt — shift alone just
  /// types), exactly one key in the shared vocabulary, and must not take a
  /// combo another shortcut owns — the settings accelerator or the popup
  /// hotkey, both GLOBAL (the app never sees those keystrokes).
  static String? tryCanonicalize(String raw) {
    final canonical = canonicalizeAccelerator(raw);
    if (canonical == null) return null;
    if (canonical ==
        GlobalHotkey.normalizeAccelerator(settingsHotkeyAccelerator)) {
      return null; // reserved: ⌘, / Ctrl+, is a global hotkey
    }
    if (canonical ==
        GlobalHotkey.normalizeAccelerator(popupHotkeySetting.value)) {
      return null; // reserved: the global popup hotkey swallows this keystroke
    }
    return canonical;
  }

  @override
  String? canonicalize(String raw) => tryCanonicalize(raw);

  @override
  ValueListenable<String> get value => searchHotkeySetting;

  /// Whether [canonical] is the platform default (nothing to persist).
  static bool isDefault(String canonical) =>
      canonical == GlobalHotkey.normalizeAccelerator(searchHotkeyAccelerator);

  /// Startup path: publish whatever is persisted (falling back to the default
  /// when the stored value no longer canonicalizes — e.g. the popup hotkey
  /// was later moved onto that combo), and returns what got published.
  Future<String> arm() async {
    final stored = await _prefs.loadSearchHotkey();
    final effective = (stored == null ? null : tryCanonicalize(stored)) ??
        GlobalHotkey.normalizeAccelerator(searchHotkeyAccelerator);
    searchHotkeySetting.value = effective;
    return effective;
  }

  /// Applies [canonical] (from [tryCanonicalize]): persists it, publishes it.
  /// Never throws — nothing is registered with the OS, so nothing can be
  /// refused.
  @override
  Future<void> apply(String canonical) async {
    assert(tryCanonicalize(canonical) == canonical,
        'apply() takes a canonical accelerator from tryCanonicalize');
    try {
      await _prefs.saveSearchHotkey(isDefault(canonical) ? null : canonical);
    } on Object {
      // The choice is live; a failed write only costs it after a restart.
    }
    searchHotkeySetting.value = canonical;
  }

  /// Back to the platform default (persisted override cleared).
  @override
  Future<void> reset() =>
      apply(GlobalHotkey.normalizeAccelerator(searchHotkeyAccelerator));
}
