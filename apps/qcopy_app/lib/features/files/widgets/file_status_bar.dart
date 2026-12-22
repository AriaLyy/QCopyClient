/// The file page's bottom status bar (方案 B 「专业紧凑列表」, 2026-11).
///
/// One line under the list / grid:
///
///   `128 项 · 已选 2 项（1.4 MB）`  …………  `↑↓←→ 移动 · Enter 复制 · 双击打开`
///
/// The selection half only appears once something IS selected — a lone
/// 「已选 0 项」 would be pure noise on a page that starts unselected.
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// Bottom summary + hint line of the file page.
class FileStatusBar extends StatelessWidget {
  /// Constructs the status bar.
  const FileStatusBar({
    required this.total,
    required this.selectedCount,
    required this.selectedSizeLabel,
    super.key,
  });

  /// Rows the surface currently shows (after category / query / filter).
  final int total;

  /// How many rows are selected (0 or 1 today — the keyboard cursor is a
  /// single selection, so the count exists for the wording's sake).
  final int selectedCount;

  /// Humanized byte sum of the selection ('—' when no size is known).
  final String selectedSizeLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final summary = selectedCount > 0
        ? '${l10n.fileStatusBarTotal(total)} · '
            '${l10n.fileStatusBarSelected(selectedCount, selectedSizeLabel)}'
        : l10n.fileStatusBarTotal(total);

    // 液态玻璃 B (kit `.fstatus`): text sits directly on the sheet glass —
    // no own fill, no hairline. The page owns the height and the
    // left/right insets (24 / 524 in the vB sheet).
    return Container(
      key: const Key('file_status_bar'),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(vertical: QCopySpacing.space2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              summary,
              key: const Key('file_status_bar_summary'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: QCopySpacing.space3),
          Flexible(
            child: Text(
              l10n.fileStatusBarHint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
