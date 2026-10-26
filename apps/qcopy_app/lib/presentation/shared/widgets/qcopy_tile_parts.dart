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

/// Leading kind chip: a tinted square carrying the kind glyph (or, for
/// unknown file kinds, the uppercase extension).
///
/// One implementation for every list surface — the chat row's leading box and
/// the files table's name cell both use it, so the tint recipe
/// ([QCopyAlpha.faint] / [QCopyAlpha.soft] over [color]) cannot drift.
class QCopyKindChip extends StatelessWidget {
  /// Constructs the chip.
  const QCopyKindChip({
    required this.size,
    required this.icon,
    required this.color,
    this.badge = '',
    this.glyphSize = QCopyIconSize.md,
    this.radius,
    super.key,
  });

  /// Edge length of the square.
  final double size;

  /// Glyph shown when there is no [badge].
  final IconData icon;

  /// Kind colour — also the tint source for the chip background.
  final Color color;

  /// Mono extension label ('ZIP'), rendered instead of [icon] when set.
  final String badge;

  /// Glyph size inside the chip.
  final double glyphSize;

  /// Corner radius; defaults to the profile's control radius.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final isLight = theme.brightness == Brightness.light;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        // Tone-container ramp (tokens §5.1): lighter wash in light mode.
        color: color.withValues(
          alpha: isLight ? QCopyAlpha.faint : QCopyAlpha.soft,
        ),
        borderRadius: BorderRadius.circular(radius ?? style.controlRadius),
      ),
      child: badge.isNotEmpty
          ? Text(
              badge,
              style: theme.textTheme.labelSmall?.copyWith(
                fontFamily: QCopyTypography.monoFontFamily,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: color,
              ),
            )
          : Icon(icon, size: glyphSize, color: color),
    );
  }
}

/// Keyboard hint chip ('Ctrl K') parked at the trailing edge of a search
/// field — F 预览① carries it in the rail field and the files toolbar alike.
class QCopyKeyHint extends StatelessWidget {
  /// Constructs the chip.
  const QCopyKeyHint({required this.label, super.key});

  /// The shortcut label (already localized; 'Ctrl K' in both locales).
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space1),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(QCopyRadius.xs),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: 10.5,
          color: scheme.onSurfaceVariant,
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
