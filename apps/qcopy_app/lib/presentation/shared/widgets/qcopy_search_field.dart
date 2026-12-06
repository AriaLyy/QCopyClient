/// The app's single search-field implementation (style guide §5.5).
///
/// One widget for every list surface (assistant / history popup / file list);
/// the [QCopyStyleProfile] in force decides the shape — a pill on mobile, a
/// 6px Fluent field on the Windows-styled surfaces, a 8px spotlight-ish field
/// under macOS. The page owns the controller and keeps the debounce in its
/// notifier.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';

/// Search input with a live clear affordance, shaped by the style profile.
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
    this.autofocus = false,
    this.showSearchShortcut = false,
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

  /// Grab keyboard focus on first frame.
  final bool autofocus;

  /// Shows the host's in-app search shortcut (`⌘` `F` / `Ctrl` `F`) in the
  /// field while it is empty (F 预览①). Off keeps the field bare — the phone
  /// band never shows it.
  final bool showSearchShortcut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final radius = BorderRadius.circular(style.searchRadius);

    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: color, width: width),
        );

    return SizedBox(
      height: style.controlHeight,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        onChanged: onChanged,
        style: theme.textTheme.bodyMedium,
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          prefixIcon: const Icon(Icons.search, size: QCopyIconSize.md),
          prefixIconColor: theme.colorScheme.onSurfaceVariant,
          suffixIcon: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isNotEmpty
                ? IconButton(
                    tooltip: clearTooltip,
                    // B5 (2026-11 user report): the clear affordance was an
                    // x (Icons.close) — visually identical to the window
                    // close button beside it. The backspace glyph keeps the
                    // "wipe the typed text" semantics without the x shape.
                    // Non-input x buttons (panel / window / viewer close)
                    // keep Icons.close on purpose.
                    icon: const Icon(
                      Icons.backspace_outlined,
                      size: QCopyIconSize.md,
                    ),
                    onPressed: () {
                      if (onClear != null) {
                        onClear!();
                        return;
                      }
                      controller.clear();
                      onChanged?.call('');
                    },
                  )
                : !showSearchShortcut
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(
                            right: QCopySpacing.space2),
                        child: QCopyKeyHint.search(),
                      ),
          ),
          // The decorator's default suffix box is 48px tall — taller than this
          // dense field — which is what used to drop the hint chip below the
          // border. Hugging the child centers it.
          suffixIconConstraints: const BoxConstraints(
            minWidth: 0,
            minHeight: 0,
          ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space3,
            vertical: QCopySpacing.space2,
          ),
          border: border(theme.dividerColor),
          enabledBorder: border(theme.dividerColor),
          focusedBorder: border(theme.colorScheme.primary, 2),
        ),
      ),
    );
  }
}
