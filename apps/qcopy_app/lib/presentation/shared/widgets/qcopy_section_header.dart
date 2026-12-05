/// Section header row for grouped list surfaces (style guide §7).
///
/// Single implementation shared by the history popup, the file list and the
/// assistant; the [QCopyStyleProfile] decides the type size and the gutter.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Caption label above a list section (pinned / recent / …).
class QCopySectionHeader extends StatelessWidget {
  /// Constructs the header.
  const QCopySectionHeader({required this.label, this.trailing, super.key});

  /// Localized section label.
  final String label;

  /// Optional small widget at the end of the row (e.g. the favorite-cap
  /// hint icon, P2-1).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final labelWidget = Text(
      label,
      style: theme.textTheme.labelSmall?.copyWith(
        fontSize: style.sectionHeaderSize,
        fontWeight: FontWeight.w600,
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        style.gutter,
        QCopySpacing.space3,
        style.gutter,
        QCopySpacing.space1,
      ),
      child: trailing == null
          ? labelWidget
          : Row(
              children: [
                Expanded(child: labelWidget),
                trailing!,
              ],
            ),
    );
  }
}
