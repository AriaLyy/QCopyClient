// The delete-undo strip (2026-12 这提示不要挡住输入框).
//
// A delete used to surface as a Scaffold snackbar — which anchors to the
// scaffold's bottom edge, exactly where the composer lives (the input bar is
// a BODY row, see assistant_page.dart's layout comment), so the snackbar
// covered the input box. This bar is the replacement: an in-layout strip the
// page pins above the composer (same AnimatedSize pattern as the sending
// partition), driven by AssistantState.canUndo — layout can never overlap the
// input bar by construction.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// The transient 「已删除 · 撤销」 strip pinned above the composer.
class AssistantUndoBar extends StatelessWidget {
  /// Creates the strip; [onUndo] restores the stashed delete.
  const AssistantUndoBar({required this.onUndo, super.key});

  /// Invoked from the 撤销 action.
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Padding(
      // Horizontal inset matches the floating-snackbar gutter the strip
      // replaces; a hairline gap keeps it off the composer's top border.
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space4,
        0,
        QCopySpacing.space4,
        QCopySpacing.space1,
      ),
      child: Container(
        key: const Key('assistant_undo_bar'),
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space4),
        decoration: BoxDecoration(
          // Same inverse-surface treatment the snackbar had, so the look is
          // unchanged — only the anchor moved.
          color: theme.colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.deletedSnackbar,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onInverseSurface,
                ),
              ),
            ),
            TextButton(
              onPressed: onUndo,
              child: Text(l10n.undoAction),
            ),
          ],
        ),
      ),
    );
  }
}
