/// Platform-appropriate accelerator strings (T-42, D-F02 Windows arm).
///
/// The history popup summons with ⌘K on macOS and Ctrl+K on Windows
/// (UI design §3.2). Accelerators are canonical strings consumed by
/// [GlobalHotkey.register]; `ctrl` maps to MOD_CONTROL via hotkey_manager,
/// while `meta`/`cmd` must NOT be used on Windows (hotkey_manager maps them
/// to MOD_WIN, which is not the documented shortcut).
library;

import 'dart:io' show Platform;

/// Global hotkey that summons the history popup on the host platform.
///
/// Canonical form accepted by `GlobalHotkey.register`.
String get popupHotkeyAccelerator =>
    Platform.isWindows ? 'ctrl+k' : 'cmd+k';

/// Platform-appropriate accelerator for opening settings (⌘, / Ctrl+,).
String get settingsHotkeyAccelerator =>
    Platform.isWindows ? 'ctrl+comma' : 'cmd+comma';
