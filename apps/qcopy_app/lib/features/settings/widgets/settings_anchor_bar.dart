// Sticky anchor bar for the redesigned settings page (2026-12, 方案 B).
//
// One pill chip per settings section (icon + label). The selected chip wears
// the accentSoft/brand pair; the connection chip carries the tri-state status
// dot fed by the caller. Narrow bands (icon rail window / mobile) collapse to
// icon-only chips whose tooltips carry the full label.
//
// Token contract: every color/size comes from the token file — the chip
// height is QCopySettingsDimens.anchorChipHeight, the status dot diameter is
// QCopySettingsDimens.anchorStatusDotSize, hairline is borderSubtle,
// selection pair is accentSoft/brand.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_effects.dart'
    show GlassDropletFill;
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart'
    show GlassBar;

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
        : (isLight
            ? QCopyColors.fgSecondaryLight
            : QCopyColors.fgSecondaryDark);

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
                    width: QCopySettingsDimens.anchorStatusDotSize,
                    height: QCopySettingsDimens.anchorStatusDotSize,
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

/// The FR-3 phone anchors strip (kit `.g.manchors`): a floating glass capsule
/// over the scrolling settings page. Its segments sit flush with both ends
/// and evenly spaced in between; the selected one wears the shared droplet
/// ([GlassDropletFill], FR-8), which slides between segments. Labels only —
/// the kit strip carries no glyphs.
class MobileSettingsAnchors extends StatelessWidget {
  /// Constructs the strip.
  const MobileSettingsAnchors({
    required this.sections,
    required this.currentIndex,
    required this.onTap,
    super.key,
  });

  /// Anchor entries, in display order.
  final List<SettingsAnchorSection> sections;

  /// Index of the current section (scroll-spy or tap selection).
  final int currentIndex;

  /// Reports the tapped segment's index.
  final ValueChanged<int> onTap;

  /// Layout id of the droplet (segments use their own index).
  static const int _dropletId = -1;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return GlassBar(
      key: const Key('settings_anchor_bar'),
      radius: QCopyGlassDimens.mobileAnchorsRadius,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: QCopyGlassDimens.mobileAnchorsPadH,
        ),
        child: SizedBox(
          height: QCopyGlassDimens.mobileAnchorsHeight,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: currentIndex.toDouble()),
            duration: QCopyGlassMotion.dropletMove,
            curve: QCopyGlassMotion.droplet,
            builder: (context, position, _) => CustomMultiChildLayout(
              delegate: _AnchorsLayout(
                position: position,
                count: sections.length,
              ),
              children: [
                // First = painted underneath the segments.
                LayoutId(
                  id: _dropletId,
                  child: const GlassDropletFill(radius: 999),
                ),
                for (var i = 0; i < sections.length; i++)
                  LayoutId(
                    id: i,
                    child: Semantics(
                      button: true,
                      selected: i == currentIndex,
                      label: sections[i].label,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          splashColor: Colors.transparent,
                          highlightColor: Colors.transparent,
                          hoverColor: Colors.transparent,
                          onTap: () => onTap(i),
                          // Text-width segment (kit `.seg button`), full
                          // strip height for the touch target.
                          child: Align(
                            widthFactor: 1,
                            child: AnimatedDefaultTextStyle(
                              duration: QCopyGlassMotion.chipSelect,
                              curve: Curves.easeOut,
                              style: theme.textTheme.bodySmall!.copyWith(
                                fontSize:
                                    QCopyGlassDimens.mobileAnchorsFontSize,
                                height: 1,
                                color: i == currentIndex
                                    ? (isLight
                                        ? QCopyGlassColors.selTxLight
                                        : QCopyGlassColors.selTxDark)
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal:
                                      QCopyGlassDimens.mobileAnchorsSegPadH,
                                ),
                                child: Text(
                                  sections[i].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Kit `.manchors .seg{flex:1;justify-content:space-between}`: the segments
/// fill the strip height (touch target) with their labels centred, are flush
/// with both ends and evenly spaced in between; the droplet is the selected
/// segment's rect at the `.seg` height, interpolated while it slides.
class _AnchorsLayout extends MultiChildLayoutDelegate {
  _AnchorsLayout({required this.position, required this.count});

  /// Droplet position in segment units (animates between integers).
  final double position;

  /// Number of segments.
  final int count;

  @override
  void performLayout(Size size) {
    if (count == 0) return;
    // Each label gets an equal share at most (a long label ellipsizes
    // instead of pushing its neighbours out).
    final segBox = BoxConstraints(
      minWidth: 0,
      maxWidth: size.width / count,
      minHeight: size.height,
      maxHeight: size.height,
    );
    final rects = <Rect>[];
    var widths = 0.0;
    for (var i = 0; i < count; i++) {
      final s = layoutChild(i, segBox);
      widths += s.width;
      rects.add(Rect.fromLTWH(0, 0, s.width, size.height));
    }
    final gap =
        count > 1 ? math.max(0.0, (size.width - widths) / (count - 1)) : 0.0;
    var x = 0.0;
    for (var i = 0; i < count; i++) {
      positionChild(i, Offset(x, 0));
      rects[i] = Rect.fromLTWH(x, 0, rects[i].width, size.height);
      x += rects[i].width + gap;
    }

    final from = position.floor().clamp(0, count - 1);
    final to = (from + 1).clamp(0, count - 1);
    final t = (position - from).clamp(0.0, 1.0);
    final a = rects[from];
    final b = rects[to];
    final dropletHeight = QCopyGlassDimens.mobileAnchorsSegHeight +
        2 * QCopyGlassDimens.mobileAnchorsSegPad;
    final left = ui.lerpDouble(a.left, b.left, t)!;
    final right = ui.lerpDouble(a.right, b.right, t)!;
    layoutChild(
      MobileSettingsAnchors._dropletId,
      BoxConstraints.tight(Size(math.max(0, right - left), dropletHeight)),
    );
    positionChild(
      MobileSettingsAnchors._dropletId,
      Offset(left, (size.height - dropletHeight) / 2),
    );
  }

  @override
  bool shouldRelayout(_AnchorsLayout oldDelegate) =>
      oldDelegate.position != position || oldDelegate.count != count;
}
