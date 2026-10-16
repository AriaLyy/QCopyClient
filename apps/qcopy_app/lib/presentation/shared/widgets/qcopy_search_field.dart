/// The app's single search-field implementation (style guide §5.5).
///
/// Pill-shaped, dense, with a live clear affordance. All three list surfaces
/// (assistant / history popup / files) render through this widget; the page
/// owns the controller and focus node and keeps the debounce in its notifier.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Debounced-search input with pill borders and a clear button.
class QCopySearchField extends StatelessWidget {
  /// Constructs the field.
  const QCopySearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.focusNode,
    this.onChanged,
    this.onClear,
    this.clearTooltip,
  });

  /// The page-owned text controller.
  final TextEditingController controller;

  /// Placeholder shown while empty.
  final String hintText;

  /// Optional focus node (keyboard shortcuts focus the field).
  final FocusNode? focusNode;

  /// Keystroke sink (the caller's notifier debounces).
  final ValueChanged<String>? onChanged;

  /// Clear action; defaults to [controller].clear() + [onChanged]('').
  final VoidCallback? onClear;

  /// Localized tooltip for the clear button.
  final String? clearTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextField(
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      style: theme.textTheme.bodyMedium,
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon:
            const Icon(Icons.search, size: QCopyIconSize.md),
        prefixIconColor: theme.colorScheme.onSurfaceVariant,
        suffixIcon: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => controller.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: clearTooltip,
                  icon: const Icon(Icons.close, size: QCopyIconSize.md),
                  onPressed: () {
                    if (onClear != null) {
                      onClear!();
                      return;
                    }
                    controller.clear();
                    onChanged?.call('');
                  },
                ),
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: QCopySpacing.space3,
          vertical: QCopySpacing.space2,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.pill),
          borderSide: BorderSide(color: theme.dividerColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.pill),
          borderSide: BorderSide(color: theme.dividerColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.pill),
          borderSide: BorderSide(
            color: theme.colorScheme.primary,
            width: 2,
          ),
        ),
      ),
    );
  }
}
