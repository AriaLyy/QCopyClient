/// Shared TrayMenuItem → native tray_manager MenuItem mapping (both the
/// Windows and the macOS adapter build their menus through this bridge).
///
/// Why this exists: the tray context menu is a NATIVE menu (Win32
/// AppendMenuW / NSMenuItem title). Native menus cannot color a menu item's
/// text or glyph, and a disabled item renders system-grey — so the status
/// row ("● Connected") shipped as grey text with a grey dot.
///
/// The mapping:
///   - a semantic [TrayDotColor] resolves to a `#RRGGBB` string in
///     `MenuItem.icon`; the vendored tray_manager fork
///     (third_party/tray_manager/README-QCOPY.md) renders it natively —
///     a bitmap dot via MIIM_BITMAP on Windows, an attributed title on
///     macOS — using the OS-theme palette, not the app theme;
///   - the status row is force-enabled: native "disabled" = MF_GRAYED /
///     greyed NSMenuItem, exactly the grey bug this fixes. It stays
///     non-interactive because both adapters drop the '__status__' key on
///     click;
///   - the leading "●" glyph leaves the label so the native dot does not
///     double it. If a native side ever runs un-patched, a dotColor-less
///     label degrades to the old grey-glyph look rather than losing the
///     dot entirely.
library;

import 'dart:ui' show Brightness, Color, PlatformDispatcher;

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart' show QCopyColors;
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:tray_manager/tray_manager.dart';

/// Action key of the read-only status row ([TrayController] contract).
const String trayStatusAction = '__status__';

/// System (not app-theme) brightness — the native menu follows the OS
/// theme, which is what the dot must match. Injectable in tests.
Brightness defaultSystemBrightness() =>
    PlatformDispatcher.instance.platformBrightness;

/// Resolves a semantic dot color to the '#RRGGBB' string the native patches
/// consume. Tokens mirror QCopyColors.status* (single source of truth).
String trayDotHex(TrayDotColor color, Brightness brightness) {
  final light = brightness == Brightness.light;
  return switch (color) {
    TrayDotColor.online => _argbHex(light
        ? QCopyColors.statusOnlineLight
        : QCopyColors.statusOnlineDark),
    TrayDotColor.reconnecting => _argbHex(light
        ? QCopyColors.statusReconnectingLight
        : QCopyColors.statusReconnectingDark),
    TrayDotColor.offline => _argbHex(
        light ? QCopyColors.statusOfflineLight : QCopyColors.statusOfflineDark),
  };
}

String _argbHex(Color c) {
  String two(double v) =>
      (v * 255).round().toRadixString(16).padLeft(2, '0').toUpperCase();
  return '#${two(c.r)}${two(c.g)}${two(c.b)}';
}

/// Strips the leading "●"/"○" status glyph — the native dot replaces it.
String stripTrayDotGlyph(String label) =>
    label.replaceFirst(RegExp('^[●○]\\s*'), '');

/// Builds the native menu items for [items] under the current [brightness].
List<MenuItem> toNativeMenuItems(
  List<TrayMenuItem> items,
  Brightness Function() brightness,
) {
  final menuItems = <MenuItem>[];
  for (final item in items) {
    if (item.isSeparator) {
      menuItems.add(MenuItem.separator());
      continue;
    }
    final dotHex = item.dotColor == null
        ? null
        : trayDotHex(item.dotColor!, brightness());
    menuItems.add(MenuItem(
      key: item.action,
      label: dotHex == null ? item.label : stripTrayDotGlyph(item.label),
      disabled: item.action == trayStatusAction ? false : !item.enabled,
      icon: dotHex,
    ));
  }
  return menuItems;
}
