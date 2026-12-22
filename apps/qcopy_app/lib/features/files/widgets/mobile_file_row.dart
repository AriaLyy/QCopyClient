/// The phone file row of the FR-3 mobile shell (kit `.mrow`) and its type
/// token (kit `.tk`).
///
///   [tk 40]  name (14.5 / 600, ellipsis)        [★] [badge]
///            meta (12px tertiary)
///
/// 64px tall, 12px gaps, a hairline between rows; the highlighted row gets
/// the 14px rounded brand wash with the 3px left bar (kit `.mrow.on`).
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart'
    show FileClipKind;
import 'package:qcopy_app/presentation/shared/widgets/glass_skeleton.dart'
    show GlassSkeletonBlock, GlassSkeletonLine;

/// The file-type token (kit `tk(kind, 40)`): a 40px rounded square tinted
/// with the kind colour at 15%, carrying the kind glyph at 55% of the box.
class MobileTypeToken extends StatelessWidget {
  /// Constructs the token.
  const MobileTypeToken({required this.kind, this.size = 40, super.key});

  /// The clip kind.
  final FileClipKind kind;

  /// Box edge (kit: 40 on phone rows, 22 / 28 / 34 elsewhere).
  final double size;

  /// The kind colour of the current theme.
  static Color colorOf(FileClipKind kind, Brightness brightness) {
    final light = brightness == Brightness.light;
    return switch (kind) {
      FileClipKind.document =>
        light ? QCopyGlassColors.kindDocLight : QCopyGlassColors.kindDocDark,
      FileClipKind.image =>
        light ? QCopyGlassColors.kindImgLight : QCopyGlassColors.kindImgDark,
      FileClipKind.archive =>
        light ? QCopyGlassColors.kindArcLight : QCopyGlassColors.kindArcDark,
      FileClipKind.other =>
        light ? QCopyGlassColors.kindOthLight : QCopyGlassColors.kindOthDark,
    };
  }

  /// The kind glyph (kit: file / image / box / file).
  static IconData iconOf(FileClipKind kind) => switch (kind) {
        FileClipKind.document => Icons.description_outlined,
        FileClipKind.image => Icons.image_outlined,
        FileClipKind.archive => Icons.inventory_2_outlined,
        FileClipKind.other => Icons.insert_drive_file_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final color = colorOf(kind, Theme.of(context).brightness);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(
          Radius.circular(QCopyGlassColors.typeTokenRadius),
        ),
        color: color.withValues(alpha: QCopyGlassColors.typeTokenFillAlpha),
      ),
      child: Center(
        child: Icon(
          iconOf(kind),
          size: (size * 0.55).roundToDouble(),
          color: color,
        ),
      ),
    );
  }
}

/// One phone file row (kit `.mrow`).
class MobileFileRow extends StatelessWidget {
  /// Constructs the row.
  const MobileFileRow({
    required this.name,
    required this.meta,
    required this.kind,
    super.key,
    this.pinned = false,
    this.badgeIcon,
    this.badgeLabel,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.semanticsLabel,
  });

  /// Primary line — the file name.
  final String name;

  /// Secondary line — 「类型 · 大小 · 时间」.
  final String meta;

  /// Drives the type token.
  final FileClipKind kind;

  /// Favourited — shows the star (kit `.fstar`).
  final bool pinned;

  /// Optional trailing badge (kit `.badge`, e.g. 下载中).
  final IconData? badgeIcon;
  final String? badgeLabel;

  /// Highlighted row (kit `.mrow.on`).
  final bool selected;

  final VoidCallback? onTap;

  /// Long-press position for the context menu.
  final void Function(Offset globalPosition)? onLongPress;

  /// One coherent screen-reader announcement for the whole row.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final radius = BorderRadius.circular(QCopyGlassDimens.mobileRowRadius);
    final showBadge = badgeLabel != null;
    // Where the current press landed (feeds the long-press menu anchor).
    var pressPosition = Offset.zero;

    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      child: Container(
        height: QCopyGlassDimens.mobileRowHeight,
        padding: const EdgeInsets.symmetric(
          horizontal: QCopyGlassDimens.mobileRowPadH,
        ),
        decoration: BoxDecoration(
          borderRadius: radius,
          color: selected
              ? QCopyGlassColors.navOnLight.withValues(alpha: 0.12)
              : null,
          border: selected
              ? null
              : Border(
                  bottom: BorderSide(
                    color: isLight
                        ? QCopyGlassColors.hair2Light
                        : QCopyGlassColors.hair2Dark,
                  ),
                ),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          // kit `.mrow.on{box-shadow:inset 3px 0 0 var(--brand)}` — a real
          // border, not a shadow (this fork paints box shadows into the box).
          border: selected
              ? const Border(
                  left:
                      BorderSide(width: 3, color: QCopyGlassColors.navOnLight))
              : null,
        ),
        child: Listener(
          // InkWell has no long-press-with-position callback; remember where
          // the finger landed so the context menu opens there.
          onPointerDown: onLongPress == null
              ? null
              : (event) => pressPosition = event.position,
          child: Material(
            color: Colors.transparent,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              onLongPress: onLongPress == null
                  ? null
                  : () => onLongPress!(pressPosition),
              child: Row(
                children: [
                  MobileTypeToken(
                    kind: kind,
                    size: QCopyGlassDimens.mobileRowTokenSize,
                  ),
                  const SizedBox(width: QCopyGlassDimens.mobileRowGap),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium!.copyWith(
                            fontSize: QCopyGlassDimens.mobileRowNameSize,
                            height: 1.2,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall!.copyWith(
                            fontSize: QCopyGlassDimens.mobileRowMetaSize,
                            height: 1.2,
                            color: isLight
                                ? QCopyColors.fgTertiaryLight
                                : QCopyColors.fgTertiaryDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (pinned) ...[
                    const SizedBox(width: QCopyGlassDimens.mobileRowGap),
                    Icon(Icons.star, size: 14, color: QCopyGlassColors.fav),
                  ],
                  if (showBadge) ...[
                    const SizedBox(width: QCopyGlassDimens.mobileRowGap),
                    _Badge(icon: badgeIcon, label: badgeLabel!),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The trailing status pill (kit `.badge`): 22px, `--wash2` fill, 11px.
class _Badge extends StatelessWidget {
  const _Badge({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(11)),
        color:
            isLight ? QCopyGlassColors.wash2Light : QCopyGlassColors.wash2Dark,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            maxLines: 1,
            style: theme.textTheme.labelSmall!.copyWith(
              fontSize: 11,
              height: 1,
              fontWeight: FontWeight.w500,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Loading placeholder mirroring [MobileFileRow] (kit `.mrow`): the same
/// 64px row, token square and bar positions, so the real rows land on an
/// identical frame (04-UI设计 §4「骨架屏」). [index] varies the bar widths
/// for a natural rhythm.
class MobileFileRowSkeleton extends StatelessWidget {
  /// Constructs one placeholder row.
  const MobileFileRowSkeleton({super.key, this.index = 0});

  /// Position in the placeholder list.
  final int index;

  static const List<double> _nameWidths = [0.62, 0.8, 0.48, 0.71, 0.56];
  static const List<double> _metaWidths = [0.4, 0.3, 0.46, 0.34];

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    return Container(
      key: ValueKey('mobile_file_skeleton_$index'),
      height: QCopyGlassDimens.mobileRowHeight,
      padding: const EdgeInsets.symmetric(
        horizontal: QCopyGlassDimens.mobileRowPadH,
      ),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: light
                ? QCopyGlassColors.hair2Light
                : QCopyGlassColors.hair2Dark,
          ),
        ),
      ),
      child: Row(
        children: [
          const GlassSkeletonBlock(
            width: QCopyGlassDimens.mobileRowTokenSize,
            height: QCopyGlassDimens.mobileRowTokenSize,
            radius: QCopyGlassColors.typeTokenRadius,
          ),
          const SizedBox(width: QCopyGlassDimens.mobileRowGap),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GlassSkeletonLine(
                  widthFactor: _nameWidths[index % _nameWidths.length],
                  height: 12,
                  radius: 4,
                ),
                const SizedBox(height: 7),
                GlassSkeletonLine(
                  widthFactor: _metaWidths[index % _metaWidths.length],
                  height: 10,
                  radius: 4,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
