/// Shared building blocks for list tiles (style guide §5.2).
///
/// The list surfaces (assistant / history popup / file list) keep their own row
/// widgets but render selection, hover, two-line copy and inline actions
/// through these parts. The corner radius, wash alphas and the leading
/// selection indicator all come from the [QCopyStyleProfile] in force, so one
/// implementation serves the Fluent and the macOS look instead of two.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Selection / hover decoration for a list row.
///
/// Fluent marks the selected row with a 3px leading indicator; macOS uses a
/// fuller accent wash and no bar — the difference is data ([QCopyStyleProfile]),
/// not a second widget.
BoxDecoration qcopyTileDecoration(
  BuildContext context, {
  required bool selected,
  bool hovered = false,
}) {
  final theme = Theme.of(context);
  final style = QCopyStyleProfile.of(context);
  final accent = theme.colorScheme.primary;

  final Color? fill;
  if (selected) {
    fill = accent.withValues(alpha: style.rowSelectedAlpha);
  } else if (hovered && style.hasHover) {
    fill = accent.withValues(alpha: style.rowHoverAlpha);
  } else {
    fill = null;
  }

  final indicator = style.selectionIndicatorWidth;
  return BoxDecoration(
    color: fill,
    borderRadius: BorderRadius.circular(style.rowRadius),
    border: selected && indicator > 0
        ? Border(
            left: BorderSide(color: accent, width: indicator),
          )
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
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: style.controlHeight <= 32
            ? QCopyDesktopDimens.touchTargetMin
            : QCopyCompactDimens.touchTargetMin,
        height: style.controlHeight <= 32
            ? QCopyDesktopDimens.touchTargetMin
            : QCopyCompactDimens.touchTargetMin,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(style.controlRadius),
          child: Icon(
            icon,
            size: QCopyIconSize.md,
            color: color ?? theme.colorScheme.onSurfaceVariant,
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
            fontFamily: primaryMono ? QCopyTypography.monoFontFamily : null,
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
