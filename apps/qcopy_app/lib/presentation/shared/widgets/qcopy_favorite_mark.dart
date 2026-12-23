/// The one favorite mark (favorites iteration, T-15 / UI design §7): one
/// word, one icon, one color.
///
/// Replaces the per-surface push-pin icons with a single star button:
/// - unfilled star, muted color — not favorited; tapping favorites;
/// - filled star in the unified orange — favorited; tapping unfavorites;
/// - a hollow-dot badge top-right of the star — `pinSync == localOnly`:
///   the hub has no such record (NOT_FOUND), the favorite exists on this
///   device only (PRD P1-1).
///
/// Tooltip and Semantics share the same wording, so screen readers announce
/// exactly what sighted users read. Tap behavior stays with the caller via
/// [onTap] (the surfaces keep their existing action plumbing).
library;

import 'package:flutter/material.dart';

import 'package:qcopy_sync/qcopy_sync.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// The unified favorite accent (orange) — one color for every surface.
const Color kFavoriteOrange = QCopyColors.favAmber;

/// How big to draw the mark (UI design §6 size tiers).
enum FavoriteMarkSize {
  /// Inline row buttons (~20px icon).
  row,

  /// Preview panes / summary cards (~24px icon).
  panel,
}

/// The favorite star with its optional local-only badge.
class QCopyFavoriteMark extends StatelessWidget {
  /// Creates the mark.
  const QCopyFavoriteMark({
    required this.favorited,
    required this.tooltip,
    required this.localOnlyTooltip,
    this.localOnly = false,
    this.size = FavoriteMarkSize.row,
    this.onTap,
    super.key,
  });

  /// Whether the row is favorited (drives fill + color).
  final bool favorited;

  /// Tooltip / Semantics label for the current state (收藏 / 取消收藏).
  final String tooltip;

  /// Tooltip / Semantics label added when [localOnly] is set.
  final String localOnlyTooltip;

  /// Whether the favorite exists on this device only (NOT_FOUND on the hub).
  final bool localOnly;

  /// Size tier.
  final FavoriteMarkSize size;

  /// Tap handler; null disables the button (state display only).
  final VoidCallback? onTap;

  double get _iconSize => size == FavoriteMarkSize.panel ? 24 : 20;

  @override
  Widget build(BuildContext context) {
    final label = localOnly ? '$tooltip. $localOnlyTooltip' : tooltip;
    final star = Icon(
      favorited ? Icons.star : Icons.star_border,
      size: _iconSize,
      // One color everywhere: the unified orange when favorited, the muted
      // on-surface variant otherwise.
      color: favorited ? kFavoriteOrange : null,
    );

    Widget mark = star;
    if (localOnly) {
      mark = Stack(
        clipBehavior: Clip.none,
        children: [
          star,
          Positioned(
            right: -3,
            top: -3,
            child: _HollowDot(key: const ValueKey('favoriteLocalOnlyDot'), size: _iconSize / 4.5),
          ),
        ],
      );
    }

    return Tooltip(
      message: label,
      child: Semantics(
        button: onTap != null,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(_iconSize),
          child: Padding(
            padding: const EdgeInsets.all(QCopySpacing.space1),
            child: SizedBox(
              width: _iconSize,
              height: _iconSize,
              child: mark,
            ),
          ),
        ),
      ),
    );
  }
}

/// The hollow-circle badge marking a local-only favorite.
class _HollowDot extends StatelessWidget {
  const _HollowDot({required this.size, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(
          color: Theme.of(context).colorScheme.outline,
          width: 1.2,
        ),
      ),
    );
  }
}

/// Whether [item]'s favorite exists on this device only.
bool favoriteMarkIsLocalOnly(RecentItem item) =>
    item.pinSync == PinSync.localOnly;
