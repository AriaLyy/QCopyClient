/// macOS global-hotkey adapter (D-F02).
///
/// Implements the qcopy_sync [HotkeyInterface] contract and registers a
/// system-wide hotkey (⌘K summons the history popup, US-T02) so that the
/// callback fires regardless of which application is in the foreground.
///
/// Backend selection (terminal PRD §7.1): `hotkey_manager` is the mandated
/// global-hotkey package — a cross-platform Flutter plugin wrapping the
/// native Carbon EventHotKey (macOS) / Win32 RegisterHotKey (Windows) APIs.
/// Windows / mobile apps reuse the same [HotkeyInterface] with their own
/// backends.
///
/// The host-plugin access is isolated behind the injectable [HotkeyRegistrar]
/// seam so the registration, callback-dispatch and teardown logic can be
/// unit-tested without platform channels (mirrors the [BonjourMdns]
/// `BonjourBrowser` seam pattern).
library;

import 'package:flutter/services.dart' show PhysicalKeyboardKey;
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Wraps a platform error raised while registering or unregistering a global
/// hotkey. Callers treat registration failure as non-fatal (the app keeps
/// running; the user can still open the popup from the tray).
class HotkeyRegistrationException implements Exception {
  /// Human-readable description.
  final String message;

  /// Underlying OS / plugin error, kept opaque.
  final Object? cause;

  HotkeyRegistrationException(this.message, {this.cause});

  @override
  String toString() {
    final c = cause;
    return c == null
        ? 'HotkeyRegistrationException: $message'
        : 'HotkeyRegistrationException: $message (cause: $c)';
  }
}

/// Platform-channel-free hotkey backend seam.
///
/// The production implementation [HotkeyManagerRegistrar] wraps the
/// `hotkey_manager` plugin; tests inject a fake so no platform code runs.
abstract class HotkeyRegistrar {
  /// Registers [accelerator] (canonical form, e.g. `"cmd+k"`) system-wide.
  /// [onTrigger] fires on every key-down while the registration is live.
  Future<void> register(String accelerator, void Function() onTrigger);

  /// Unregisters every previously registered hotkey.
  Future<void> unregisterAll();
}

/// macOS implementation of [HotkeyInterface] backed by [HotkeyRegistrar].
///
/// Owns no platform state itself — it only translates the public
/// [HotkeyInterface] contract into registrar calls and normalizes the
/// accelerator string. The backend (default [HotkeyManagerRegistrar]) holds
/// the real OS hotkey registrations and dispatches callbacks directly.
class GlobalHotkey implements HotkeyInterface {
  final HotkeyRegistrar _registrar;

  /// [registrar] defaults to the real [HotkeyManagerRegistrar]; tests inject
  /// a fake to avoid platform channels.
  GlobalHotkey({HotkeyRegistrar? registrar})
      : _registrar = registrar ?? const HotkeyManagerRegistrar();

  @override
  Future<void> register(String accelerator, HotkeyTriggerCallback onTrigger) async {
    final normalized = normalizeAccelerator(accelerator);
    try {
      await _registrar.register(normalized, onTrigger);
    } catch (e) {
      throw HotkeyRegistrationException(
        'Failed to register global hotkey "$normalized".',
        cause: e,
      );
    }
  }

  @override
  Future<void> unregisterAll() async {
    try {
      await _registrar.unregisterAll();
    } catch (e) {
      throw HotkeyRegistrationException(
        'Failed to unregister global hotkeys.',
        cause: e,
      );
    }
  }

  /// Normalizes an accelerator string to a canonical lowercase form.
  ///
  /// * lower-cases every token,
  /// * maps the `meta` alias to `cmd` (the QCopy canonical modifier name),
  /// * trims surrounding whitespace per token,
  /// * drops empty tokens.
  ///
  /// Example: `"Meta+K"` → `"cmd+k"`, `"Cmd+Shift+K"` → `"cmd+shift+k"`.
  static String normalizeAccelerator(String accelerator) {
    final tokens = accelerator
        .split('+')
        .map((t) => t.trim().toLowerCase())
        .where((t) => t.isNotEmpty)
        .map((t) => t == 'meta' ? 'cmd' : t)
        .toList(growable: false);
    return tokens.join('+');
  }
}

/// Production [HotkeyRegistrar] backed by the `hotkey_manager` plugin.
///
/// Translates the canonical accelerator string into a [HotKey] and forwards
/// the key-down event to the supplied callback. Registration state lives in
/// the plugin; [unregisterAll] delegates to `hotKeyManager.unregisterAll()`.
class HotkeyManagerRegistrar implements HotkeyRegistrar {
  const HotkeyManagerRegistrar();

  @override
  Future<void> register(String accelerator, void Function() onTrigger) async {
    final hotKey = _parse(accelerator);
    await hotKeyManager.register(
      hotKey,
      keyDownHandler: (_) => onTrigger(),
    );
  }

  @override
  Future<void> unregisterAll() => hotKeyManager.unregisterAll();

  /// Parses a canonical accelerator (e.g. `"cmd+shift+k"`) into a [HotKey].
  ///
  /// The final token is the key; any preceding tokens are modifiers. Unknown
  /// modifier tokens are ignored (best-effort) and an unmappable key falls
  /// back to `keyK` so registration never throws on parsing alone — the OS
  /// is the authority on whether the combination is registrable.
  static HotKey _parse(String accelerator) {
    final tokens = accelerator.split('+');
    final modifierTokens = tokens.length > 1
        ? tokens.sublist(0, tokens.length - 1)
        : const <String>[];
    final keyToken = tokens.isNotEmpty ? tokens.last : 'k';

    final modifiers = <HotKeyModifier>[];
    for (final m in modifierTokens) {
      switch (m) {
        case 'cmd':
        case 'meta':
          modifiers.add(HotKeyModifier.meta);
          break;
        case 'shift':
          modifiers.add(HotKeyModifier.shift);
          break;
        case 'alt':
        case 'option':
          modifiers.add(HotKeyModifier.alt);
          break;
        case 'ctrl':
        case 'control':
          modifiers.add(HotKeyModifier.control);
          break;
      }
    }

    return HotKey(key: _keyForToken(keyToken), modifiers: modifiers);
  }

  /// Maps a single key token to its [PhysicalKeyboardKey].
  static PhysicalKeyboardKey _keyForToken(String token) {
    if (token.length == 1) {
      final letter = token.toUpperCase();
      final code = 'Key$letter';
      final key = _letterKeys[code];
      if (key != null) return key;
    }
    switch (token) {
      case 'comma':
      case ',':
        return PhysicalKeyboardKey.comma;
      case 'period':
      case '.':
        return PhysicalKeyboardKey.period;
      case 'space':
        return PhysicalKeyboardKey.space;
      case '0':
        return PhysicalKeyboardKey.digit0;
      case '1':
        return PhysicalKeyboardKey.digit1;
      case '2':
        return PhysicalKeyboardKey.digit2;
      case '3':
        return PhysicalKeyboardKey.digit3;
      case '4':
        return PhysicalKeyboardKey.digit4;
      case '5':
        return PhysicalKeyboardKey.digit5;
      case '6':
        return PhysicalKeyboardKey.digit6;
      case '7':
        return PhysicalKeyboardKey.digit7;
      case '8':
        return PhysicalKeyboardKey.digit8;
      case '9':
        return PhysicalKeyboardKey.digit9;
      default:
        return PhysicalKeyboardKey.keyK;
    }
  }
}

/// Letter-key lookup so `_keyForToken` avoids reflecting on private Flutter
/// internals. Populated once.
const Map<String, PhysicalKeyboardKey> _letterKeys = {
  'KeyA': PhysicalKeyboardKey.keyA,
  'KeyB': PhysicalKeyboardKey.keyB,
  'KeyC': PhysicalKeyboardKey.keyC,
  'KeyD': PhysicalKeyboardKey.keyD,
  'KeyE': PhysicalKeyboardKey.keyE,
  'KeyF': PhysicalKeyboardKey.keyF,
  'KeyG': PhysicalKeyboardKey.keyG,
  'KeyH': PhysicalKeyboardKey.keyH,
  'KeyI': PhysicalKeyboardKey.keyI,
  'KeyJ': PhysicalKeyboardKey.keyJ,
  'KeyK': PhysicalKeyboardKey.keyK,
  'KeyL': PhysicalKeyboardKey.keyL,
  'KeyM': PhysicalKeyboardKey.keyM,
  'KeyN': PhysicalKeyboardKey.keyN,
  'KeyO': PhysicalKeyboardKey.keyO,
  'KeyP': PhysicalKeyboardKey.keyP,
  'KeyQ': PhysicalKeyboardKey.keyQ,
  'KeyR': PhysicalKeyboardKey.keyR,
  'KeyS': PhysicalKeyboardKey.keyS,
  'KeyT': PhysicalKeyboardKey.keyT,
  'KeyU': PhysicalKeyboardKey.keyU,
  'KeyV': PhysicalKeyboardKey.keyV,
  'KeyW': PhysicalKeyboardKey.keyW,
  'KeyX': PhysicalKeyboardKey.keyX,
  'KeyY': PhysicalKeyboardKey.keyY,
  'KeyZ': PhysicalKeyboardKey.keyZ,
};
