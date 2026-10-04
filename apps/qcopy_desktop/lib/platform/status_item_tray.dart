/// macOS system-tray adapter (NSStatusItem) via `tray_manager` (T-19 / D-F04).
///
/// Implements [TrayInterface] for macOS. The status dot, icon overlay, and
/// reconnect pulse are driven by pre-rendered template frame assets (spec
/// §7.7 / UI §4.4: "脉冲用 4-6 帧预渲染位图轮播"). [setState] maps each
/// [TrayState] to an asset path and, for [TrayState.reconnecting], rotates the
/// pulse frames on a 1200 ms loop.
///
/// Asset note: the per-state template PNGs (assets/icons/tray_*.png) are
/// produced by the design hand-off; until then [setState] falls back to the
/// base template icon so the tray never crashes on a missing asset.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// macOS implementation of [TrayInterface] backed by [trayManager].
class StatusItemTray implements TrayInterface, TrayListener {
  /// Creates the tray adapter.
  StatusItemTray();

  /// Base template icon shown before any status overlay (spec §7.7).
  static const String baseIconPath = 'assets/icons/app_icon_template.png';

  /// Pre-rendered reconnect pulse frames (spec §4.4: 6 frames at 1200 ms).
  static const List<String> reconnectFrames = [
    'assets/icons/tray_reconnecting_0.png',
    'assets/icons/tray_reconnecting_1.png',
    'assets/icons/tray_reconnecting_2.png',
    'assets/icons/tray_reconnecting_3.png',
    'assets/icons/tray_reconnecting_4.png',
    'assets/icons/tray_reconnecting_5.png',
  ];

  /// Status dot overlay icons per [TrayState].
  static const Map<TrayState, String> stateIcons = {
    TrayState.online: 'assets/icons/tray_online.png',
    TrayState.reconnecting: 'assets/icons/tray_reconnecting_0.png',
    TrayState.offline: 'assets/icons/tray_offline.png',
    TrayState.pairing: 'assets/icons/tray_pairing.png',
    TrayState.paused: 'assets/icons/tray_paused.png',
  };

  void Function(String action)? _actionHandler;
  Timer? _pulseTimer;
  int _pulseFrame = 0;

  @override
  Future<void> init() async {
    trayManager.addListener(this);
    await _safeSetIcon(baseIconPath);
  }

  @override
  Future<void> setState(TrayState state) async {
    _stopPulse();

    if (state == TrayState.reconnecting) {
      _startPulse();
      return;
    }

    await _safeSetIcon(stateIcons[state] ?? baseIconPath);
  }

  @override
  Future<void> setTooltip(String tooltip) async {
    try {
      await trayManager.setToolTip(tooltip);
    } on PlatformException {
      // Tray not yet initialised or headless — ignore.
    }
  }

  @override
  Future<void> setMenu(List<TrayMenuItem> items) async {
    final menuItems = <MenuItem>[];
    for (final item in items) {
      if (item.isSeparator) {
        menuItems.add(MenuItem.separator());
      } else {
        menuItems.add(MenuItem(
          key: item.action,
          label: item.label,
          disabled: !item.enabled,
        ));
      }
    }
    try {
      await trayManager.setContextMenu(Menu(items: menuItems));
    } on PlatformException {
      // Headless / not initialised — ignore.
    }
  }

  @override
  void setMenuActionHandler(void Function(String action)? handler) {
    _actionHandler = handler;
  }

  @override
  Future<void> dispose() async {
    _stopPulse();
    trayManager.removeListener(this);
    try {
      await trayManager.destroy();
    } on PlatformException {
      // Already destroyed / headless — ignore.
    }
  }

  // ── TrayListener bridge ────────────────────────────────────────────────

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    final key = menuItem.key;
    if (key != null && key != '__status__') {
      _actionHandler?.call(key);
    }
  }

  // Unused TrayListener hooks — kept empty intentionally.
  @override
  void onTrayIconMouseDown() {}

  @override
  void onTrayIconMouseUp() {}

  @override
  void onTrayIconRightMouseDown() {}

  @override
  void onTrayIconRightMouseUp() {}

  // ── Internal ───────────────────────────────────────────────────────────

  void _startPulse() {
    _pulseFrame = 0;
    // ~200 ms per frame over a 1200 ms loop (spec §4.4).
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      _pulseFrame = (_pulseFrame + 1) % reconnectFrames.length;
      _safeSetIcon(reconnectFrames[_pulseFrame]);
    });
  }

  void _stopPulse() {
    _pulseTimer?.cancel();
    _pulseTimer = null;
  }

  /// Sets the tray icon, falling back to the base template when the requested
  /// asset is not bundled yet (graceful degradation during asset hand-off).
  Future<void> _safeSetIcon(String path) async {
    try {
      await trayManager.setIcon(path, isTemplate: true);
    } on PlatformException {
      await _fallbackIcon();
    } on FlutterError {
      await _fallbackIcon();
    }
  }

  Future<void> _fallbackIcon() async {
    try {
      await trayManager.setIcon(baseIconPath, isTemplate: true);
    } on Object {
      // Headless / no native tray — give up silently.
    }
  }
}
