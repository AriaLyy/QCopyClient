/// The app's single banner implementation (style guide §5.6).
///
/// A tinted message row — always pairs an icon and text, never colour alone.
/// Used by the pairing-guide steps, the settings warning bars and the
/// missed-files notice. Corner radius follows the [QCopyStyleProfile].
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Toned banner: container fill + soft border + leading glyph + copy.
class QCopyBanner extends StatelessWidget {
  /// Constructs the banner.
  const QCopyBanner({
    super.key,
    required this.tone,
    required this.icon,
    required this.message,
    this.detail,
    this.action,
  });

  /// Accent tone (drives fill, border and glyph colour).
  final QCopyTone tone;

  /// Leading glyph (required — tone is never carried by colour alone).
  final IconData icon;

  /// Primary message.
  final String message;

  /// Optional secondary line.
  final String? detail;

  /// Optional trailing action (button / link).
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final color = qcopyToneColor(tone, theme.brightness);
    final surface = qcopyToneContainer(tone, theme.brightness);

    return Container(
      padding: const EdgeInsets.all(QCopySpacing.space3),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(style.rowRadius),
        border: Border.all(color: color.withValues(alpha: QCopyAlpha.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: QCopyIconSize.md, color: color),
          const SizedBox(width: QCopySpacing.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: QCopySpacing.space1),
                  Text(
                    detail!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: tone == QCopyTone.danger
                          ? color
                          : theme.textTheme.labelSmall?.color,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: QCopySpacing.space2),
            action!,
          ],
        ],
      ),
    );
  }
}
