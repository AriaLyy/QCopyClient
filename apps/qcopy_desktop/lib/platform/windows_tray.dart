/// Windows NotifyIcon tray adapter via `tray_manager` (T-43 / D-F04).
///
/// Mirrors [StatusItemTray]'s state/pulse architecture with Windows
/// conventions (UI design §4.2):
///   - icons are ordinary (non-template) PNGs — Windows has no template
///     rendering;
///   - double-click summons the history popup (routed through the same
///     `open_popup` menu action so [TrayController] needs no platform
///     special-casing);
///   - right mouse-up pops the context menu explicitly (Windows NotifyIcon
///     shows menus on demand, unlike the macOS automatic NSMenu);
///   - left single-click is intentionally inert (reserved, matches Windows
///     tray conventions where single-click may show a flyout later).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qcopy_desktop/services/tray_controller.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:tray_manager/tray_manager.dart';

/// Windows implementation of [TrayInterface] backed by [trayManager].
class WindowsTray implements TrayInterface, TrayListener {
  /// Creates the tray adapter.
  ///
  /// [doubleClickWindow] bounds the two-click detection for the summon
  /// gesture; [clock] is injectable for deterministic double-click tests.
  WindowsTray({Duration doubleClickWindow = const Duration(milliseconds: 500), DateTime Function()? clock})
      : _doubleClickWindow = doubleClickWindow,
        _clock = clock ?? DateTime.now;

  /// Base icon shown before any status overlay (non-template, 32px).
  static const String baseIconPath = 'assets/icons/win/tray_base.png';

  /// Pre-rendered reconnect pulse frames (6 frames at ~200 ms per frame).
  static const List<String> reconnectFrames = [
    'assets/icons/win/tray_reconnecting_0.png',
    'assets/icons/win/tray_reconnecting_1.png',
    'assets/icons/win/tray_reconnecting_2.png',
    'assets/icons/win/tray_reconnecting_3.png',
    'assets/icons/win/tray_reconnecting_4.png',
    'assets/icons/win/tray_reconnecting_5.png',
  ];

  /// Status dot overlay icons per [TrayState].
  static const Map<TrayState, String> stateIcons = {
    TrayState.online: 'assets/icons/win/tray_online.png',
    TrayState.reconnecting: 'assets/icons/win/tray_reconnecting_0.png',
    TrayState.offline: 'assets/icons/win/tray_offline.png',
    TrayState.pairing: 'assets/icons/win/tray_pairing.png',
    TrayState.paused: 'assets/icons/win/tray_paused.png',
  };

  final Duration _doubleClickWindow;
  final DateTime Function() _clock;

  void Function(String action)? _actionHandler;
  Timer? _pulseTimer;
  int _pulseFrame = 0;
  DateTime? _lastLeftMouseUp;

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

  @override
  void onTrayIconMouseUp() {
    // Windows convention (UI §4.2): double-click summons the popup. The
    // plugin has no dedicated double-click event, so two left-ups inside
    // [doubleClickWindow] collapse into one `open_popup` dispatch.
    final now = _clock();
    final last = _lastLeftMouseUp;
    _lastLeftMouseUp = now;
    if (last != null && now.difference(last) <= _doubleClickWindow) {
      _lastLeftMouseUp = null;
      _actionHandler?.call(TrayMenuAction.openPopup);
    }
  }

  @override
  void onTrayIconRightMouseUp() {
    // Windows NotifyIcon menus are shown on demand (macOS pops automatically).
    trayManager.popUpContextMenu().catchError((Object _) {
      // Headless / no menu set — ignore.
    });
  }

  @override
  void onTrayIconMouseDown() {}

  @override
  void onTrayIconRightMouseDown() {}

  // ── Internal ───────────────────────────────────────────────────────────

  void _startPulse() {
    _pulseFrame = 0;
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      _pulseFrame = (_pulseFrame + 1) % reconnectFrames.length;
      _safeSetIcon(reconnectFrames[_pulseFrame]);
    });
  }

  void _stopPulse() {
    _pulseTimer?.cancel();
    _pulseTimer = null;
  }

  Future<void> _safeSetIcon(String path) async {
    try {
      await trayManager.setIcon(path, isTemplate: false);
    } on PlatformException {
      // Headless / asset missing — tray stays with its last icon.
    } on FlutterError {
      // Same class of failure in widget-less contexts — ignore.
    }
  }
}
