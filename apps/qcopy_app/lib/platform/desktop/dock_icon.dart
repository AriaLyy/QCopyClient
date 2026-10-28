/// Dock 图标可见性 (2026-10, macOS 专属)：常驻 App 在所有窗口都隐藏时
/// （⌘K 条收起、✕ 收进托盘）以 `.accessory` 运行 —— Dock 与 cmd-tab 里不再
/// 出现 QCopy，菜单栏托盘是唯一入口；真正唤起窗口（托盘打开 聊天/文件/
/// 设置）前先切回 `.regular`。
///
/// 非 macOS / channel 缺席：no-op（Windows 的任务栏行为是另一套，不走这里）。
/// AppDelegate 的 reopen/activate 路径在原生侧自行恢复 `.regular`。
library;

import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// Dock-icon visibility seam (DIP).
class DockIcon {
  /// Creates the seam. [enabled] defaults to the macOS host — a runtime
  /// check, so the constructor is intentionally not const.
  DockIcon({bool? enabled}) : enabled = enabled ?? Platform.isMacOS;

  /// Whether the native arm exists — false makes every call a no-op.
  final bool enabled;

  static const MethodChannel _channel =
      MethodChannel('com.qcopy.desktop/dock');

  /// Shows or hides the Dock icon. Call BEFORE revealing a window so
  /// activation lands on a `.regular` app.
  Future<void> setVisible(bool visible) async {
    if (!enabled) return;
    try {
      await _channel
          .invokeMethod<void>('setVisible', <String, bool>{'visible': visible});
    } on Object {
      // Channel/native unavailable — the Dock icon just stays as-is.
    }
  }
}

/// App-wide instance.
final DockIcon dockIcon = DockIcon();
