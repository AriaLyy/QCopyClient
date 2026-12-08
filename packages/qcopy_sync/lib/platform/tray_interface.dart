/// Platform-agnostic system-tray contract (T-19 / D-F04 / US-T11).
///
/// qcopy_sync depends on this abstract interface (DIP); each app injects a
/// concrete platform implementation:
///   - macOS: NSStatusItem via `tray_manager` — see MacosTray.
///   - Windows: NotifyIcon (future).
///
/// The tray surface is intentionally minimal: a status-state dot, a tooltip,
/// and a context menu. All richer UX (window navigation, toast) is owned by
/// the [TrayController] (desktop service), keeping this contract pure and
/// host-framework-free.
///
/// This file is pure Dart (zero host-framework dependency).
library;

import 'package:meta/meta.dart';

/// Semantic tray status aligned with the connection state machine
/// (design spec §7.7 / UI design §4).
///
/// The five states drive the status-dot color + icon overlay:
///   - [online]       — green solid dot
///   - [reconnecting] — yellow pulsing dot
///   - [offline]      — red solid dot, icon 50% opacity
///   - [pairing]      — brand indigo dot
///   - [paused]       — slash overlay + hollow red dot
enum TrayState {
  /// Online — green solid dot.
  online,

  /// Reconnecting — yellow pulsing dot.
  reconnecting,

  /// Offline — red solid dot.
  offline,

  /// Pairing — brand indigo dot.
  pairing,

  /// Sync paused — slash overlay + hollow red dot.
  paused,
}

/// Semantic dot color for the tray context menu's status row.
///
/// Native menus (Win32 AppendMenuW / NSMenuItem title) cannot color their
/// text or a glyph, so adapters render the dot themselves (bitmap /
/// attributed title). This enum stays host-framework-free; concrete adapters
/// resolve it against their platform palette app-side (mirroring the
/// QCopyColors status* tokens):
///   - [online]       — green
///   - [reconnecting] — amber
///   - [offline]      — red (pairing and paused reuse this family)
enum TrayDotColor {
  /// Online — green.
  online,

  /// Reconnecting — amber.
  reconnecting,

  /// Offline (and pairing / paused) — red.
  offline,
}

/// A single system-tray context-menu entry (UI design §4.1).
///
/// Regular items carry a human-readable [label] and a stable [action] string
/// that the host reports back via
/// `TrayInterface.setMenuActionHandler`. Separators are rendered as dividers
/// and carry no action.
@immutable
class TrayMenuItem {
  /// Creates a regular menu item.
  const TrayMenuItem({
    required this.label,
    required this.action,
    this.enabled = true,
    this.dotColor,
  });

  /// Creates a separator (divider) menu item.
  const TrayMenuItem.separator()
      : label = '',
        action = _separatorAction,
        enabled = false,
        dotColor = null;

  /// Human-readable label shown to the user.
  final String label;

  /// Stable action identifier reported to the menu-action handler when the
  /// user selects this item.
  final String action;

  /// Whether the item is selectable. Disabled items are visually greyed.
  final bool enabled;

  /// Semantic color for the item's status dot, or null for regular items.
  ///
  /// When set, adapters render the dot in state color (replacing the "●"
  /// glyph) instead of relying on the system's disabled-grey text.
  final TrayDotColor? dotColor;

  /// Whether this entry is a separator divider.
  bool get isSeparator => action == _separatorAction;

  static const String _separatorAction = '__qcopy_separator__';
}

/// Contract for platform-injected system-tray adapters (DIP).
///
/// Lifecycle: [init] → ([setState]/[setTooltip]/[setMenu])* → [dispose].
/// The menu-action handler is registered once via [setMenuActionHandler] and
/// receives the [TrayMenuItem.action] string for every user selection.
abstract class TrayInterface {
  /// Initializes the native status item (NSStatusItem on macOS) with a
  /// default template icon.
  Future<void> init();

  /// Updates the tray status dot (and icon overlay) to reflect [state].
  Future<void> setState(TrayState state);

  /// Updates the hover tooltip to [tooltip].
  Future<void> setTooltip(String tooltip);

  /// Replaces the context menu with [items] (in order).
  Future<void> setMenu(List<TrayMenuItem> items);

  /// Registers [handler] to receive menu selections. Pass `null` to clear.
  void setMenuActionHandler(void Function(String action)? handler);

  /// Releases native resources (status item, timers, listeners).
  Future<void> dispose();
}
