// T-36 (UI design §6): shared settings section container.
//
// One settings group = one card: a section header (title-md, §7.1) above a
// rounded surface (radius lg, §5) holding the group's rows. Every section of
// the settings page composes this widget so the six groups stay visually
// identical (design-token only, no hardcoded values).
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// A titled settings section card (UI design §6).
class SettingsSection extends StatelessWidget {
  /// Constructs the section.
  const SettingsSection({super.key, required this.title, required this.child});

  /// Section header (e.g. 中枢 / 指纹与信任 / 通知 / 外观主题 / 语言 / 关于).
  final String title;

  /// The section body (rows, inputs, chips).
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: QCopySpacing.space2,
            bottom: QCopySpacing.space2,
          ),
          child: Text(title, style: theme.textTheme.titleMedium),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(QCopySpacing.space4),
          decoration: BoxDecoration(
            color: theme.brightness == Brightness.light
                ? QCopyColors.bgSurfaceLight
                : QCopyColors.bgSurfaceDark,
            borderRadius: BorderRadius.circular(QCopyRadius.lg),
            border: Border.all(
              color: theme.brightness == Brightness.light
                  ? QCopyColors.borderSubtleLight
                  : QCopyColors.borderSubtleDark,
            ),
          ),
          child: child,
        ),
      ],
    );
  }
}
