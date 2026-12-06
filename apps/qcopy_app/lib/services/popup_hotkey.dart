/// 「修改快捷键」controller (设置 → 快捷键, 2026-10): owns the popup global
/// hotkey end to end — persistence ([WindowPreferences]), the OS registrations
/// ([HotkeyInterface]), and the process-wide [popupHotkeySetting] every
/// shortcut-hint chip reads.
///
/// One rule keeps it honest: the setting ONLY changes when the OS accepted the
/// NEW registration. A combo another app already owns leaves the old hotkey
/// armed (we re-register it) and the choice unpersisted — the UI then reports
/// the conflict instead of showing a shortcut that does nothing.
///
/// Startup arms the persisted choice through [arm]; the settings page applies
/// changes through [apply] / [reset].
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:qcopy_sync/qcopy_sync.dart' show HotkeyInterface;

import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/platform/desktop/global_hotkey.dart'
    show GlobalHotkey;
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';
import 'package:qcopy_app/services/shortcut_setting.dart';
import 'package:qcopy_app/services/window_preferences.dart';

/// Owns the popup hotkey's persistence + live registration.
class PopupHotkeyController implements ShortcutSetting {
  /// Creates the controller. Both seams are injectable (tests use doubles).
  PopupHotkeyController({
    required HotkeyInterface hotkey,
    required WindowPreferences prefs,
  })  : _hotkey = hotkey,
        _prefs = prefs;

  final HotkeyInterface _hotkey;
  final WindowPreferences _prefs;

  /// Canonicalizes [raw] into a registrable accelerator, or returns null when
  /// it is not one: it needs ≥1 main modifier (cmd/ctrl/alt — shift alone just
  /// types), exactly one key the registrar can arm, and must not take a
  /// RESERVED combo — the settings accelerator, or the in-app search shortcut
  /// (2026-12: a GLOBAL registration swallows that keystroke before the app
  /// sees it, which would silently kill the search shortcut).
  ///
  /// Modifier order is normalized (cmd, ctrl, alt, shift) so two spellings of
  /// the same combo compare equal.
  static String? tryCanonicalize(String raw) {
    final canonical = canonicalizeAccelerator(raw);
    if (canonical == null) return null;
    if (canonical ==
        GlobalHotkey.normalizeAccelerator(settingsHotkeyAccelerator)) {
      return null; // reserved: ⌘, / Ctrl+, opens settings
    }
    if (canonical ==
        GlobalHotkey.normalizeAccelerator(searchHotkeySetting.value)) {
      return null; // reserved: the in-app search shortcut owns it
    }
    return canonical;
  }

  @override
  String? canonicalize(String raw) => tryCanonicalize(raw);

  @override
  ValueListenable<String> get value => popupHotkeySetting;

  /// Whether [canonical] is the platform default (nothing to persist).
  static bool isDefault(String canonical) =>
      canonical == GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator);

  /// Startup path: arm whatever is persisted (falling back to the default when
  /// the stored value no longer canonicalizes), and returns what got armed.
  Future<String> arm() async {
    final stored = await _prefs.loadPopupHotkey();
    final effective =
        (stored == null ? null : tryCanonicalize(stored)) ??
            GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator);
    await _register(effective);
    popupHotkeySetting.value = effective;
    return effective;
  }

  /// Applies [canonical] (from [tryCanonicalize]): registers it, persists it,
  /// publishes it. On a registration conflict the PREVIOUS hotkey is re-armed
  /// and the error rethrown — the caller reports it, nothing is persisted.
  @override
  Future<void> apply(String canonical) async {
    assert(tryCanonicalize(canonical) == canonical,
        'apply() takes a canonical accelerator from tryCanonicalize');
    final previous = popupHotkeySetting.value;
    try {
      await _register(canonical);
    } on Object {
      // The OS refused the new combo (another app owns it): put the previous
      // one back so the user is not left without a hotkey, then surface it.
      try {
        await _register(previous);
      } on Object {
        // Both refused — the tray menu stays the fallback entry point.
      }
      rethrow;
    }
    try {
      await _prefs.savePopupHotkey(isDefault(canonical) ? null : canonical);
    } on Object {
      // The registration is live; a failed write only costs the choice after
      // a restart — not worth rolling the hotkey back over.
    }
    popupHotkeySetting.value = canonical;
  }

  /// Back to the platform default (persisted override cleared).
  @override
  Future<void> reset() =>
      apply(GlobalHotkey.normalizeAccelerator(popupHotkeyAccelerator));

  Future<void> _register(String popup) async {
    await _hotkey.unregisterAll();
    await _hotkey.register(popup, () {
      windowIntentBus.emit(
        const WindowIntent(WindowRoutes.history, kind: WindowKind.popup),
      );
    });
    // ⌘, / Ctrl+, rides the same registration lifetime — unregisterAll above
    // dropped it, so it must come back or Settings loses its shortcut.
    await _hotkey.register(settingsHotkeyAccelerator, () {
      windowIntentBus.emit(const WindowIntent(WindowRoutes.settings));
    });
  }
}
