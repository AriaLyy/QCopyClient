/// 超长文本的全文查看弹窗 (2026-11-28 长文本卡死报告的交互定稿).
///
/// 气泡最多展示 20 行 (域层 [capBubbleText] 截断 + maxLines 收口), 超限的
/// 条目点击打开这里: 全文按行分块、`ListView.builder` 懒构建 —— 几千行也
/// 只有可见行参与排版, 不复现「一整段 40 万字符 Text 拖死聊天页」的问题.
/// 复制入口在弹窗里 (写完整 payload, 不是截断版); 右键/长按菜单的复制不受
/// 影响.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// Opens the scrollable 全文 dialog for [text] ([title] defaults to the
/// app name). Returns when the dialog is dismissed.
Future<void> showClipTextViewer(
  BuildContext context, {
  required String text,
  String? title,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => ClipTextViewerDialog(text: text, title: title),
  );
}

/// The dialog body: lazy line list + copy button.
class ClipTextViewerDialog extends ConsumerWidget {
  /// Creates the viewer dialog.
  const ClipTextViewerDialog({super.key, required this.text, this.title});

  /// The full (untruncated) payload.
  final String text;

  /// Dialog title; null falls back to the localized 全文 label.
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final lines = text.split('\n');
    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Text(
              title ?? l10n.clipTextViewerTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            key: const Key('clip_text_viewer_copy'),
            tooltip: l10n.copiedSnackbar,
            icon: const Icon(Icons.copy_outlined),
            onPressed: () {
              ref.read(clipboardProvider).writeText(text);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(l10n.copiedSnackbar)),
              );
            },
          ),
        ],
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space2,
      ),
      // FIXED height: AlertDialog sizes its content intrinsically, and a
      // lazy viewport cannot answer intrinsic dimensions (RenderViewport
      // assert) — a fixed box sidesteps the query entirely.
      content: SizedBox(
        width: 560,
        height: MediaQuery.sizeOf(context).height * 0.65,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(QCopyRadius.md),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space3,
            vertical: QCopySpacing.space2,
          ),
          child: ListView.builder(
            key: const Key('clip_text_viewer_list'),
            itemCount: lines.length,
            itemBuilder: (context, index) => SelectableText(
              lines[index],
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: QCopyTypography.monoFontFamily,
                height: 1.35,
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.settingsCancel),
        ),
      ],
    );
  }
}
