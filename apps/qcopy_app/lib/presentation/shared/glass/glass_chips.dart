/// Text filter chips (kit `.chips` / `.chip`) — one of the FR-8 shared
/// selection surfaces: the selected chip wears the SAME droplet material as
/// the navigation ([GlassDropletFill]; kit `.chip.on{background:var(--sel-bg);
/// box-shadow:var(--sel-shadow)}`), so chips, the desktop nav rows and the
/// mobile tab bar read as one selection language.
///
/// The chips are 24px pills; the touch target is the whole padded cell, so
/// a page lends it the neighbouring spacing (03 §10: mobile ≥ 48px) through
/// [GlassFilterChips.topPadding] / [GlassFilterChips.bottomPadding] without
/// moving a single pixel.
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_effects.dart'
    show GlassDropletFill;
import 'package:qcopy_app/presentation/shared/widgets/qcopy_filter_menu.dart'
    show QCopyFilterOption;

/// A horizontal row of text filter chips.
class GlassFilterChips<T> extends StatelessWidget {
  /// Constructs the chip row.
  const GlassFilterChips({
    required this.options,
    required this.selected,
    required this.onSelected,
    super.key,
    this.topPadding = QCopyGlassDimens.chipRowPadV,
    this.bottomPadding = QCopyGlassDimens.chipRowPadV,
    this.keyFor,
  });

  /// The chips, in row order.
  final List<QCopyFilterOption<T>> options;

  /// The currently selected value.
  final T selected;

  /// Reports the tapped chip's value.
  final ValueChanged<T> onSelected;

  /// Space above the 24px pills (part of each chip's touch target).
  final double topPadding;

  /// Space below the 24px pills (part of each chip's touch target).
  final double bottomPadding;

  /// Optional per-chip key (widget-test hooks that predate this widget).
  final Key Function(T value)? keyFor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: topPadding, bottom: bottomPadding),
      // A long row / a large text scale never overflows: it side-scrolls.
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        clipBehavior: Clip.none,
        child: Row(
          children: [
            for (final option in options)
              Padding(
                padding: const EdgeInsets.only(right: QCopyGlassDimens.chipGap),
                child: _GlassChip(
                  key: keyFor?.call(option.value),
                  label: option.label,
                  selected: option.value == selected,
                  onTap: () => onSelected(option.value),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One chip: the tap target fills the cell, the pill is drawn inside it.
class _GlassChip extends StatelessWidget {
  const _GlassChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          // The wash lives on the pill alone; the cell around it stays clear.
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          onTap: onTap,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              key: ValueKey('glass_chip_$label'),
              height: QCopyGlassDimens.chipHeight,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  // kit `.chip{transition:background .15s,color .15s}`.
                  Positioned.fill(
                    child: AnimatedOpacity(
                      opacity: selected ? 1 : 0,
                      duration: QCopyGlassMotion.chipSelect,
                      curve: Curves.easeOut,
                      child: const GlassDropletFill(radius: 999),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: QCopyGlassDimens.chipPadH,
                    ),
                    child: AnimatedDefaultTextStyle(
                      duration: QCopyGlassMotion.chipSelect,
                      curve: Curves.easeOut,
                      style: theme.textTheme.bodySmall!.copyWith(
                        fontSize: QCopyGlassDimens.chipFontSize,
                        height: 1,
                        color: selected
                            ? (isLight
                                ? QCopyGlassColors.selTxLight
                                : QCopyGlassColors.selTxDark)
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      child: Text(label, maxLines: 1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
