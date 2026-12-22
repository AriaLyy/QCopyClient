/// The unified self-drawn title bar (统一标题栏, B-final).
///
/// 48px tall, whole bar is a drag region (整条拖拽区 — the round window
/// buttons at the right end are the only non-drag zone, Win32 behaviour).
/// Per the 2026-12-14 correction, the bar carries ONLY the page title + the
/// window buttons — no filters, no search (search lives in the sidebar).
library;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_window_buttons.dart';

/// The title bar. [focus] swaps to the focus-page layout (no bar content —
/// the sheet shows only the Win32 trio overlay, rendered by the shell).
class GlassTitleBar extends StatelessWidget {
  /// Constructs the title bar.
  const GlassTitleBar({
    required this.title,
    super.key,
    this.showButtons = true,
  });

  /// Page title (聊天 / 文件 / 已收藏 / 传输队列 / 设置).
  final String title;

  /// Whether the round window buttons render (false while the ⌘K strip owns
  /// the window — that path hides the bar entirely).
  final bool showButtons;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = QCopyGlassDimens.titlebarHeight;
    return SizedBox(
      height: height,
      child: Material(
        color: QCopyGlassColors.titlebarFill,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              // 整条拖拽区: everything left of the buttons starts the drag.
              child: DragToMoveArea(
                child: Row(
                  children: [
                    const SizedBox(width: 20),
                    Padding(
                      key: const Key('glass_titlebar_title'),
                      padding: const EdgeInsets.only(right: QCopySpacing.space3),
                      child: Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.01,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (showButtons)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Center(
                  child: GlassTitleWindowButtons(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The 1px bottom hairline of the title bar (B-final: rgba(255,255,255,.07)).
class GlassTitleBarHairline extends StatelessWidget {
  /// Constructs the hairline.
  const GlassTitleBarHairline({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      color: QCopyGlassColors.titlebarHairline,
    );
  }
}
