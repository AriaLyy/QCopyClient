/// Shared building blocks for list tiles (style guide §5.2).
///
/// The three list surfaces (history popup / files / assistant) keep their own
/// row widgets but render selection, hover, two-line copy and inline actions
/// through these parts so the language stays identical.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Selection / hover decoration for a list row: brand container fill on
/// selection with a 3px leading bar, faint brand wash on hover (desktop).
BoxDecoration qcopyTileDecoration(
  ThemeData theme, {
  required bool selected,
  bool hovered = false,
  double radius = QCopyRadius.md,
}) {
  return BoxDecoration(
    color: selected
        ? theme.colorScheme.secondaryContainer
        : hovered
            ? theme.colorScheme.primary.withValues(alpha: QCopyAlpha.faint)
            : null,
    borderRadius: BorderRadius.circular(radius),
    border: selected
        ? Border(left: BorderSide(color: theme.colorScheme.primary, width: 3))
        : null,
  );
}

/// Hover/tap inline action for a list row (pin / delete / …).
class QCopyTileActionButton extends StatelessWidget {
  /// Constructs the button.
  const QCopyTileActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    super.key,
  });

  /// Action glyph (rendered at [QCopyIconSize.md]).
  final IconData icon;

  /// Localized tooltip (required — icon-only affordance).
  final String tooltip;

  /// Press callback.
  final VoidCallback onPressed;

  /// Optional glyph tint (defaults to onSurfaceVariant).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: QCopyDesktopDimens.touchTargetMin,
        height: QCopyDesktopDimens.touchTargetMin,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(QCopyRadius.xs),
          child: Icon(
            icon,
            size: QCopyIconSize.md,
            color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Two-line tile copy: primary line (title-sm, mono when carrying a
/// filename/address) + secondary metadata line.
class QCopyTileBody extends StatelessWidget {
  /// Constructs the body.
  const QCopyTileBody({
    required this.primary,
    required this.secondary,
    this.primaryMono = false,
    super.key,
  });

  /// Primary line copy (file name / preview / URI).
  final String primary;

  /// Secondary line copy (` · `-joined metadata).
  final String secondary;

  /// Renders the primary line in the monospace family at w500.
  final bool primaryMono;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          primary,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            height: 1.2,
            fontFamily:
                primaryMono ? QCopyTypography.monoFontFamily : null,
            fontWeight: primaryMono ? FontWeight.w500 : null,
          ),
        ),
        Text(
          secondary,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            height: 1.2,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
