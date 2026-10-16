/// The app's single filter-chip implementation (style guide §5.4).
///
/// Self-drawn pill (not M3 [FilterChip]) so selection states look identical
/// across the assistant and the file list in both themes.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Single-select filter chip with selected / unselected states.
class QCopyFilterChip extends StatelessWidget {
  /// Constructs the chip.
  const QCopyFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  /// Chip label.
  final String label;

  /// Whether this chip is the active filter.
  final bool selected;

  /// Selection callback (the caller's notifier re-taps to All).
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: QCopySpacing.space2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(QCopyRadius.pill),
        child: AnimatedContainer(
          duration: QCopyMotion.fast,
          curve: QCopyMotion.easeInOut,
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space3,
            vertical: QCopySpacing.space1,
          ),
          decoration: BoxDecoration(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(QCopyRadius.pill),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.dividerColor,
            ),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: selected
                  ? theme.colorScheme.onPrimary
                  : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
