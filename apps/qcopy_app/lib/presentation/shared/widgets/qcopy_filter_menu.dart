/// The app's single filter control (style guide §5.4).
///
/// Replaces the two shapes that used to coexist — a self-drawn chip row on the
/// file list and a bespoke dropdown in the assistant. One anchor button, one
/// flyout with a leading checkmark on the active option, sized by the
/// [QCopyStyleProfile] in force (32px items under Fluent, 24px under macOS,
/// 48px touch rows on mobile).
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// One option in a [QCopyFilterMenu].
class QCopyFilterOption<T> {
  /// Constructs an option.
  const QCopyFilterOption(
      {required this.value, required this.label, this.icon});

  /// Value reported back through [QCopyFilterMenu.onSelected].
  final T value;

  /// Visible label.
  final String label;

  /// Optional leading glyph.
  final IconData? icon;
}

/// Anchor + flyout single-select filter.
class QCopyFilterMenu<T> extends StatelessWidget {
  /// Constructs the menu.
  const QCopyFilterMenu({
    required this.options,
    required this.selected,
    required this.onSelected,
    required this.tooltip,
    super.key,
    this.icon = Icons.filter_list,
    this.showLabel = true,
  });

  /// The options listed in the flyout, in order.
  final List<QCopyFilterOption<T>> options;

  /// The active option (also the anchor's label when [showLabel]).
  final T selected;

  /// Reports the picked option.
  final ValueChanged<T> onSelected;

  /// Accessibility + tooltip label for the anchor.
  final String tooltip;

  /// Anchor glyph.
  final IconData icon;

  /// Render the active label next to the glyph.
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final match = options.where((o) => o.value == selected);
    final active = match.isEmpty ? options.first : match.first;
    final isFiltered = active.value != options.first.value;
    final accent = theme.colorScheme.primary;

    return PopupMenuButton<QCopyFilterOption<T>>(
      tooltip: tooltip,
      position: PopupMenuPosition.under,
      color: theme.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(style.menuRadius),
        side: BorderSide(color: theme.dividerColor),
      ),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 180),
      initialValue: active,
      onSelected: (option) => onSelected(option.value),
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem<QCopyFilterOption<T>>(
            value: option,
            height: style.menuItemHeight,
            padding:
                const EdgeInsets.symmetric(horizontal: QCopySpacing.space3),
            child: _MenuRow(option: option, checked: option.value == selected),
          ),
      ],
      child: Semantics(
        button: true,
        selected: isFiltered,
        label: tooltip,
        excludeSemantics: true,
        child: Container(
          height: style.controlHeight,
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space3),
          decoration: BoxDecoration(
            color: isFiltered
                ? accent.withValues(alpha: style.rowSelectedAlpha)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(style.controlRadius),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: QCopyIconSize.sm,
                  color:
                      isFiltered ? accent : theme.colorScheme.onSurfaceVariant),
              if (showLabel) ...[
                const SizedBox(width: QCopySpacing.space2),
                Text(
                  active.label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isFiltered ? accent : theme.colorScheme.onSurface,
                    fontWeight: isFiltered ? FontWeight.w600 : null,
                  ),
                ),
                const SizedBox(width: QCopySpacing.space1),
                Icon(Icons.expand_more,
                    size: QCopyIconSize.sm,
                    color: theme.colorScheme.onSurfaceVariant),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({required this.option, required this.checked});

  final QCopyFilterOption<T> option;
  final bool checked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: checked,
      label: option.label,
      excludeSemantics: true,
      child: Row(
        children: [
          SizedBox(
            width: QCopyIconSize.md,
            child: checked
                ? Icon(Icons.check,
                    size: QCopyIconSize.sm, color: theme.colorScheme.primary)
                : null,
          ),
          const SizedBox(width: QCopySpacing.space2),
          if (option.icon != null) ...[
            Icon(option.icon,
                size: QCopyIconSize.sm,
                color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: QCopySpacing.space2),
          ],
          Expanded(
            child: Text(
              option.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: checked ? FontWeight.w600 : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
