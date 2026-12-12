// Sticky anchor bar for the redesigned settings page (2026-12, 方案 B).
//
// One pill chip per settings section (icon + label). The selected chip wears
// the accentSoft/brand pair; the connection chip carries the tri-state status
// dot fed by the caller. Narrow bands (icon rail window / mobile) collapse to
// icon-only chips whose tooltips carry the full label.
//
// Token contract: every color/size comes from the token file — the chip
// height is QCopySettingsDimens.anchorChipHeight, hairline is borderSubtle,
// selection pair is accentSoft/brand. The 7px status dot matches the rail
// brand-row dot and is promoted to a token by the style-guide sync (T-5).

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Status dot diameter — mirrors the rail brand-row dot (7px). Promoted to a
/// named token by the style-guide sync (T-5).
const double kAnchorStatusDotSize = 7;

/// One anchor entry: label, glyph, optional narrow-band tooltip text and the
/// optional tri-state status dot color (connection chip only).
class SettingsAnchorSection {
  /// Constructs the descriptor.
  const SettingsAnchorSection({
    required this.label,
    required this.icon,
    this.tooltip,
    this.statusColor,
  });

  /// Section label (also the tooltip text on the icon-only band).
  final String label;

  /// Section glyph.
  final IconData icon;

  /// Explicit tooltip text; defaults to [label] when omitted.
  final String? tooltip;

  /// Status dot color; null renders no dot.
  final Color? statusColor;
}

/// The sticky anchor bar: horizontal row of section chips above the scrolling
/// settings list.
class SettingsAnchorBar extends StatelessWidget {
  /// Constructs the bar.
  const SettingsAnchorBar({
    required this.sections,
    required this.currentIndex,
    required this.onTap,
    this.iconOnly = false,
    super.key,
  });

  /// Anchor entries, in display order.
  final List<SettingsAnchorSection> sections;

  /// Index of the current section (scroll-spy or tap selection).
  final int currentIndex;

  /// Reports the tapped chip's index.
  final ValueChanged<int> onTap;

  /// Icon-only narrow-band mode: labels hide, tooltips carry the full text.
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;

    return Container(
      key: const Key('settings_anchor_bar'),
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isLight
                ? QCopyColors.borderSubtleLight
                : QCopyColors.borderSubtleDark,
          ),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: QCopySpacing.space4,
          vertical: QCopySpacing.space2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) const SizedBox(width: QCopySpacing.space1 + 2),
              SettingsAnchorChip(
                section: sections[i],
                selected: i == currentIndex,
                onTap: () => onTap(i),
                iconOnly: iconOnly,
                constraints: BoxConstraints(
                  minHeight: QCopySettingsDimens.anchorChipHeight,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One anchor pill chip: icon + label (+ optional status dot), wrapped in
/// button/selected semantics for the reader.
class SettingsAnchorChip extends StatelessWidget {
  /// Constructs the chip.
  const SettingsAnchorChip({
    required this.section,
    required this.selected,
    required this.onTap,
    this.iconOnly = false,
    this.constraints,
    super.key,
  });

  /// Anchor entry this chip renders.
  final SettingsAnchorSection section;

  /// Whether this chip is the current section.
  final bool selected;

  /// Tap callback (index resolved by the bar).
  final VoidCallback onTap;

  /// Icon-only narrow-band rendering.
  final bool iconOnly;

  /// Height contract from the bar (min height = anchorChipHeight).
  final BoxConstraints? constraints;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final accent = isLight ? QCopyColors.brandLight : QCopyColors.brandDark;
    final softAccent =
        isLight ? QCopyColors.accentSoftLight : QCopyColors.accentSoftDark;
    final contentColor = selected
        ? accent
        : (isLight ? QCopyColors.fgSecondaryLight : QCopyColors.fgSecondaryDark);

    final label = Text(
      section.label,
      style: theme.textTheme.bodySmall?.copyWith(
        fontWeight: FontWeight.w600,
        color: contentColor,
      ),
    );

    final chip = ConstrainedBox(
      constraints: constraints ?? const BoxConstraints(),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(QCopyRadius.pill),
          child: Container(
            key: const Key('anchor_chip_surface'),
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space3,
              vertical: QCopySpacing.space1,
            ),
            decoration: BoxDecoration(
              color: selected ? softAccent : Colors.transparent,
              borderRadius: BorderRadius.circular(QCopyRadius.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  section.icon,
                  size: QCopyIconSize.sm,
                  color: contentColor,
                ),
                if (!iconOnly) ...[
                  const SizedBox(width: QCopySpacing.space2),
                  label,
                ],
                if (section.statusColor != null) ...[
                  const SizedBox(width: QCopySpacing.space2),
                  Container(
                    key: const Key('anchor_status_dot'),
                    width: kAnchorStatusDotSize,
                    height: kAnchorStatusDotSize,
                    decoration: BoxDecoration(
                      color: section.statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      child: iconOnly
          ? Tooltip(
              message: section.tooltip ?? section.label,
              child: chip,
            )
          : chip,
    );
  }
}
