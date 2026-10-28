/// ⌘K 条召唤的第一步：**原子隐藏** (2026-10)。
///
/// 主窗可见时召唤条，Dart 侧每多一个 await 就多闪一帧主页 ——
/// 「记可见性 + 隐藏」必须是一次平台调用（macOS 走
/// `MacosStripChannel.hideAndSnapshot`，主线程同步 orderOut）。
/// 非 macOS / channel 缺席：退回 isVisible + hide 的两段式（Windows 上
/// 同样存在这个闪，只是没人报过）。
///
/// 返回隐藏前窗口是否可见（诊断用；restore 无论如何都收回到隐藏态）。
library;

import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

/// Strip-staging window seam (DIP).
class StripWindow {
  /// Creates the seam. [enabled] defaults to the macOS host — a runtime
  /// check, so the constructor is intentionally not const.
  StripWindow({bool? enabled}) : enabled = enabled ?? Platform.isMacOS;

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
}
