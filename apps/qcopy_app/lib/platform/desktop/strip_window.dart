/// ⌘K 条召唤的第一步：**原子隐藏** (2026-10)。
///
/// 主窗可见时召唤条，Dart 侧每多一个 await 就多闪一帧主页 ——
/// 「记可见性 + 隐藏」必须是一次平台调用（macOS 走
/// `MacosStripChannel.hideAndSnapshot`，主线程同步 orderOut；Windows 走
/// runner 侧同通道的 `hideAndSnapshot`，2026-12 起）。
/// 通道缺席（测试 / headless）：退回 isVisible + hide 的两段式。
///
/// 返回隐藏前窗口是否可见（诊断用；restore 无论如何都收回到隐藏态）。
library;

import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

/// Strip-staging window seam (DIP).
class StripWindow {
  /// Creates the seam. [enabled] defaults to 「宿主有原生臂」— a runtime
  /// check, so the constructor is intentionally not const.
  StripWindow({bool? enabled})
      : enabled = enabled ?? (Platform.isMacOS || Platform.isWindows);

  /// Whether the native arm exists.
  final bool enabled;

  static const MethodChannel _channel =
      MethodChannel('com.qcopy.desktop/strip');

  /// Hides the window NOW and answers whether it was visible before.
  Future<bool> hideAndSnapshot() async {
    if (enabled) {
      try {
        // The arm answers a SNAPSHOT map ({wasVisible}), not a bare bool.
        final Object? snapshot =
            await _channel.invokeMethod<Object>('hideAndSnapshot');
        return (snapshot as Map?)?['wasVisible'] as bool? ?? false;
      } on Object {
        // Channel missing (tests / headless) — the two-call path below.
      }
    }
    final wasVisible = await windowManager.isVisible();
    if (wasVisible) await windowManager.hide();
    return wasVisible;
  }

  /// 隐藏态下摘掉最小化态 (2026-12)。
  ///
  /// 主窗被最小化后按热键召唤：条形 setBounds 落在图标态窗口上不改变其
  /// 还原位置，随后的 show() 走 SW_RESTORE 分支把窗口按**旧的主窗位置**
  /// 弹回 —— 热键召唤变成了居中的主窗口（2026-12-06 用户报告，日志
  /// hide → minimize → restore×2 → focus、无 show）。
  ///
  /// 纯 Dart 的 `restore()`（SW_RESTORE）会把窗口显出来并抢焦点，违反
  /// 召唤全程不可见主窗的防闪铁律；所以这一步必须由原生臂完成。
  /// Windows 的实证序列（Win32 探针验证过）：`SW_SHOWNOACTIVATE` + `SW_HIDE`
  /// —— 第一步还原掉图标态但不激活，第二步立刻回到隐藏；rcNormal 原样
  /// 保留，后续 getBounds 拿到真实主窗几何而不是 -32000 的图标坐标，
  /// show() 是普通 show 而不是按旧位置的 restore。顺带否决的候选：
  /// `SetWindowPlacement(showCmd=SW_HIDE)` 在隐藏+最小化态上不生效
  /// （showCmd 读回仍是 SW_SHOWMINIMIZED）。
  ///
  /// 通道缺席时静默降级（staging 自身的 try/catch 兜底）。
  Future<void> clearMinimizedWhileHidden() async {
    if (!enabled) return;
    try {
      await _channel.invokeMethod<void>('clearMinimized');
    } on Object {
      // Channel missing (tests / headless) — nothing safe to do from Dart
      // alone; staging proceeds and may surface the old-placement bug.
    }
  }
}
