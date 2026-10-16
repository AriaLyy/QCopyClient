/// Section header row for grouped list surfaces (style guide §7).
///
/// Single implementation shared by the history popup, the file list and the
/// assistant — caption-tone label pinned to the leading edge.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Caption label above a list section (pinned / recent / …).
class QCopySectionHeader extends StatelessWidget {
  /// Constructs the header.
  const QCopySectionHeader({required this.label, super.key});

  /// Localized section label.
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space4,
        QCopySpacing.space3,
        QCopySpacing.space4,
        QCopySpacing.space1,
      ),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}
