/// 辅助功能授权引导 (2026-10, macOS 专属).
///
/// 「选中即自动填充」靠合成 ⌘V，而 macOS 只在「系统设置 → 隐私与安全性 →
/// 辅助功能」授权后才会投递该事件；未授权时系统静默丢弃，用户看到的只是
/// 「复制了但没填进去」。这里收口唯一的引导弹窗：
///
///   * 进入 app（启动闸门落到主面）时自动弹一次；
///   * 用户在 ⌘K 浮窗里选中 text/image 却填不进去时随时弹（[force]）。
///
/// 非 macOS：[AutoPaste.enabled] 为 false，`isAccessibilityTrusted()` 直接
/// 返回 true，引导自然不出现；channel 缺席同理（绝不在死缝上 nag）。
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/desktop/auto_paste.dart'
    show AutoPaste, autoPaste;

/// Shared 「去设置」prompt for the Accessibility permission.
class AccessibilityGuide {
  AccessibilityGuide._();

  /// 每次进程运行至多自动弹一次（用户选了「稍后」就不打扰）。
  static bool _nudged = false;

  /// Clears the once-per-run guard — process state, so tests that exercise the
  /// automatic path must reset it between cases.
  @visibleForTesting
  static void resetNagGuard() => _nudged = false;

  /// Shows the guide when Accessibility is not trusted. [force] is the
  /// selection moment — the user just hit a clip that must land — so the
  /// once-per-run guard is bypassed.
  static Future<void> prompt(
    BuildContext context, {
    AutoPaste? seam,
    bool force = false,
  }) async {
    final AutoPaste paste = seam ?? autoPaste;
    final bool trusted;
    try {
      trusted = await paste.isAccessibilityTrusted();
    } on Object {
      return;
    }
    if (trusted || !context.mounted) return;
    // 自动路径每进程只弹一次（选了「稍后」就不打扰）；选择时刻每次都弹。
    final bool automatic = !force;
    if (automatic && _nudged) return;
    if (automatic) _nudged = true;
    // 系统自己的弹窗会把本 App 预填进辅助功能列表，勾选即可，不用从头找。
    await paste.requestAccessibility();
    if (!context.mounted) return;
    final AppLocalizations l10n = AppLocalizations.of(context)!;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(l10n.panelAutoFillNeedPermissionTitle),
        content: Text(l10n.panelAutoFillNeedPermissionBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.panelAutoFillLater),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await paste.requestAccessibility();
              await paste.openAccessibilitySettings();
            },
            child: Text(l10n.panelAutoFillOpenSettings),
          ),
        ],
      ),
    );
  }
}
