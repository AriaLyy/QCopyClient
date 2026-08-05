/// macOS global hotkey stub (T-16 scaffold).
///
/// Placeholder injected via [hotkeyProvider]. The real implementation —
/// global ⌘K hotkey to summon the history popup (D-F02) — lands in T-21.
library;

/// Callback invoked when a registered hotkey is pressed.
typedef HotkeyHandler = void Function();

/// Stub macOS global-hotkey adapter.
///
/// TODO(T-21): implement hotkey_manager or native Carbon EventHotKey
/// integration for ⌘K (history popup) and ⌘, (settings).
class MacosHotkey {
  /// Constructs the stub.
  const MacosHotkey();

  /// Registers a global hotkey identified by [accelerator] (e.g. "cmd+k").
  ///
  /// [onPressed] fires when the key combination is pressed anywhere on the
  /// system.
  ///
  /// TODO(T-21): wrap hotkey_manager HotKeyManager.register.
  Future<void> register({
    required String accelerator,
    required HotkeyHandler onPressed,
  }) {
    throw UnimplementedError('MacosHotkey.register — implement in T-21');
  }

  /// Unregisters a previously registered hotkey.
  ///
  /// TODO(T-21): wrap hotkey_manager HotKeyManager.unregister.
  Future<void> unregister(String accelerator) {
    throw UnimplementedError('MacosHotkey.unregister — implement in T-21');
  }
}
