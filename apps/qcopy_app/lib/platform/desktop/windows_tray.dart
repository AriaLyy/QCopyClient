/// Windows NotifyIcon tray adapter via `tray_manager` (T-43 / D-F04).
///
/// Mirrors [StatusItemTray]'s state/pulse architecture with Windows
/// conventions (UI design §4.2):
///   - icons are ICO files: tray_manager's Windows backend calls
///     `LoadImage(LR_LOADFROMFILE)`, which accepts .ico/.bmp/.cur but NOT
///     PNG — a failed load yields a null HICON and an invisible tray icon;
///   - double-click re-opens the chat surface (文件助手), the app's main page;
///     the history popup keeps its own menu entry and hotkey;
///   - right mouse release pops the context menu explicitly (Windows NotifyIcon
///     shows menus on demand, unlike the macOS automatic NSMenu);
///   - left single-click is intentionally inert (reserved, matches Windows
///     tray conventions where single-click may show a flyout later).
///
/// Event-name trap: the tray_manager Windows backend forwards NotifyIcon's
/// WM_LBUTTONUP / WM_RBUTTONUP as `onTrayIconMouseDown` /
/// `onTrayIconRightMouseDown` and never emits the `…MouseUp` callbacks, so the
/// release handlers live on the Down hooks here.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' show Brightness;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/platform/desktop/tray_menu_bridge.dart';
import 'package:qcopy_app/services/tray_controller.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:tray_manager/tray_manager.dart';

/// Resolves the directory the extracted icons are written to.
typedef TrayDirResolver = Future<Directory> Function();

/// Windows implementation of [TrayInterface] backed by [trayManager].
class WindowsTray implements TrayInterface, TrayListener {
  /// Creates the tray adapter.
  ///
  /// [doubleClickWindow] bounds the two-click detection for the summon
  /// gesture; [clock] is injectable for deterministic double-click tests.
  /// [bundle] / [resolveBaseDir] are the icon-extraction seams — tray_manager's
  /// Windows backend loads icons with `LoadImage(LR_LOADFROMFILE)`, i.e. from
  /// a REAL FILE PATH, so each bundled asset is written to disk first
  /// (Flutter asset paths are packed into the exe blob and are not files).
  /// Both are injectable; production passes rootBundle + the app support dir.
  /// [systemBrightness] feeds the status-dot palette (the native menu follows
  /// the OS theme); injectable for deterministic menu tests.
  WindowsTray({
    Duration doubleClickWindow = const Duration(milliseconds: 500),
    DateTime Function()? clock,
    AssetBundle? bundle,
    TrayDirResolver? resolveBaseDir,
    Brightness Function()? systemBrightness,
  })  : _doubleClickWindow = doubleClickWindow,
        _clock = clock ?? DateTime.now,
        _bundle = bundle,
        _resolveBaseDir = resolveBaseDir,
        _systemBrightness = systemBrightness ?? defaultSystemBrightness;

  /// Base icon shown before any status overlay (non-template, 32px).
  static const String baseIconPath = 'assets/icons/win/tray_base.ico';

  /// Pre-rendered reconnect pulse frames (6 frames at ~200 ms per frame).
  static const List<String> reconnectFrames = [
    'assets/icons/win/tray_reconnecting_0.ico',
    'assets/icons/win/tray_reconnecting_1.ico',
    'assets/icons/win/tray_reconnecting_2.ico',
    'assets/icons/win/tray_reconnecting_3.ico',
    'assets/icons/win/tray_reconnecting_4.ico',
    'assets/icons/win/tray_reconnecting_5.ico',
  ];

  /// Status dot overlay icons per [TrayState].
  static const Map<TrayState, String> stateIcons = {
    TrayState.online: 'assets/icons/win/tray_online.ico',
    TrayState.reconnecting: 'assets/icons/win/tray_reconnecting_0.ico',
    TrayState.offline: 'assets/icons/win/tray_offline.ico',
    TrayState.pairing: 'assets/icons/win/tray_pairing.ico',
    TrayState.paused: 'assets/icons/win/tray_paused.ico',
  };

  final Duration _doubleClickWindow;
  final DateTime Function() _clock;
  final AssetBundle? _bundle;
  final TrayDirResolver? _resolveBaseDir;
  final Brightness Function() _systemBrightness;

  /// Bundled asset → extracted on-disk path (LoadImage needs a real file).
  final Map<String, String> _extracted = {};

  /// Icon failures logged once per asset — the pulse retries every 200 ms.
  final Set<String> _warned = {};

  void Function(String action)? _actionHandler;
  Timer? _pulseTimer;
  int _pulseFrame = 0;
  DateTime? _lastLeftRelease;

  @override
  Future<void> init() async {
    trayManager.addListener(this);
    await _applyIcon(baseIconPath);
  }

  @override
  Future<void> setState(TrayState state) async {
    _stopPulse();

    if (state == TrayState.reconnecting) {
      _startPulse();
      return;
    }

    await _applyIcon(stateIcons[state] ?? baseIconPath);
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
    // Mapping details (dot color → icon hex, status row un-greyed, glyph
    // strip) live in the shared bridge — see tray_menu_bridge.dart.
    try {
      await trayManager
          .setContextMenu(Menu(items: toNativeMenuItems(items, _systemBrightness)));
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

  // Never emitted by the Windows backend (see the library doc) — kept as
  // no-ops because the class `implements` TrayListener.
  @override
  void onTrayIconMouseUp() {}

  @override
  void onTrayIconRightMouseUp() {}

  @override
  void onTrayIconMouseDown() {
    // Windows convention: double-click brings the window back — on the chat
    // surface, which is the app's main page (the history popup keeps its own
    // tray menu entry and the global hotkey).
    //
    // The tray_manager Windows backend maps NotifyIcon's WM_LBUTTONUP to the
    // *MouseDown* event and never emits `onTrayIconMouseUp`, so this is the
    // release hook — listening on Up is what left the summon dead.
    // The plugin has no dedicated double-click event, so two releases inside
    // [doubleClickWindow] collapse into one dispatch.
    final now = _clock();
    final last = _lastLeftRelease;
    _lastLeftRelease = now;
    if (last != null && now.difference(last) <= _doubleClickWindow) {
      _lastLeftRelease = null;
      _actionHandler?.call(TrayMenuAction.openAssistant);
    }
  }

  @override
  void onTrayIconRightMouseDown() {
    // Same mapping: WM_RBUTTONUP arrives as RightMouseDown. Windows
    // NotifyIcon menus are shown on demand (macOS pops automatically).
    trayManager.popUpContextMenu().catchError((Object _) {
      // Headless / no menu set — ignore.
    });
  }

  // ── Internal ───────────────────────────────────────────────────────────

  void _startPulse() {
    _pulseFrame = 0;
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      _pulseFrame = (_pulseFrame + 1) % reconnectFrames.length;
      _applyIcon(reconnectFrames[_pulseFrame]);
    });
  }

  void _stopPulse() {
    _pulseTimer?.cancel();
    _pulseTimer = null;
  }

  /// Extracts the bundled asset (once) and hands the DISK path to
  /// tray_manager. Failures are swallowed but noted — an unloaded icon is
  /// exactly the "tray icon is missing" bug, so it must be observable.
  Future<void> _applyIcon(String assetPath) async {
    try {
      final path = await _extractedPath(assetPath);
      if (path == null) {
        if (_warned.add(assetPath)) {
          logPipeline('tray.win', 'icon not extractable: $assetPath');
        }
        return;
      }
      await trayManager.setIcon(path, isTemplate: false);
    } on PlatformException catch (e) {
      if (_warned.add(assetPath)) {
        logPipeline('tray.win', 'setIcon failed for $assetPath: ${e.message}');
      }
    } on FlutterError catch (e) {
      // Missing asset / no binding — same class of invisible-icon failure.
      if (_warned.add(assetPath)) {
        logPipeline('tray.win', 'icon unavailable: $assetPath ($e)');
      }
    }
  }

  /// Bundled asset → on-disk ICO under the app support dir (cached).
  ///
  /// Exposed for the extraction test — [init] and the pulse call this.
  @visibleForTesting
  Future<String?> extractIcon(String assetPath) => _extractedPath(assetPath);

  /// Bundled asset → on-disk ICO under the app support dir (cached).
  Future<String?> _extractedPath(String assetPath) async {
    final cached = _extracted[assetPath];
    if (cached != null) return cached;
    final resolver = _resolveBaseDir;
    if (resolver == null) return null;
    final Directory base;
    try {
      base = await resolver();
    } catch (e) {
      if (_warned.add('base')) logPipeline('tray.win', 'no tray dir: $e');
      return null;
    }
    final data = await (_bundle ?? rootBundle).load(assetPath);
    final dir = Directory('${base.path}/tray');
    if (!await dir.exists()) await dir.create(recursive: true);
    final name = assetPath.split('/').last;
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    logPipeline('tray.win', 'extracted ${data.lengthInBytes}B → ${file.path}');
    return _extracted[assetPath] = file.path;
  }
}
