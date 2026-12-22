/// Shared list-state views (style guide §5.7): skeleton, empty, no-results,
/// error and the offline bar — one implementation for every list surface.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Skeleton placeholder rows with a shimmer pulse (static under
/// reduced-motion). The row layout mirrors a real list tile: leading box +
/// two text bars.
class QCopySkeletonList extends StatefulWidget {
  /// Creates the skeleton.
  const QCopySkeletonList({
    this.rowCount = 6,
    this.rowHeight = QCopyDesktopDimens.historyTileHeight,
    this.leadingSize = QCopyIconSize.lg,
    this.thumbnail = false,
    this.baseColor,
    super.key,
  });

  /// Number of placeholder rows.
  final int rowCount;

  /// Height of one row (match the real tile it stands in for).
  final double rowHeight;

  /// Leading box edge.
  final double leadingSize;

  /// Whether the leading box renders as a rounded thumbnail (image rows).
  final bool thumbnail;

  /// Block colour; null = the theme's `surfaceContainerHighest` (the glass
  /// surfaces pass their own wash).
  final Color? baseColor;

  @override
  State<QCopySkeletonList> createState() => _QCopySkeletonListState();
}

class _QCopySkeletonListState extends State<QCopySkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: QCopyMotion.shimmer,
      value: 1,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_disableAnimations) {
        _controller.repeat(reverse: true);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _disableAnimations => MediaQuery.disableAnimationsOf(context);

  @override
  Widget build(BuildContext context) {
    final baseColor = widget.baseColor ??
        Theme.of(context).colorScheme.surfaceContainerHighest;
    _SkeletonRow row(Color ink) => _SkeletonRow(
          baseColor: ink,
          rowHeight: widget.rowHeight,
          leadingSize: widget.leadingSize,
          thumbnail: widget.thumbnail,
        );
    final rest = row(baseColor);

    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: widget.rowCount,
      physics: const NeverScrollableScrollPhysics(),
      itemBuilder: (_, __) => _disableAnimations
          ? rest
          // The pulse rides the block COLOUR, never an Opacity widget — an
          // opacity layer per row is an offscreen pass per row per frame,
          // the wrong price for a screen that is still loading.
          : AnimatedBuilder(
              animation: _controller,
              builder: (_, __) => row(
                baseColor.withValues(
                  alpha: baseColor.a * (0.4 + _controller.value * 0.4),
                ),
              ),
            ),
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({
    required this.baseColor,
    required this.rowHeight,
    required this.leadingSize,
    required this.thumbnail,
  });

  final Color baseColor;
  final double rowHeight;
  final double leadingSize;
  final bool thumbnail;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: leadingSize,
      height: leadingSize,
      decoration: BoxDecoration(
        color: baseColor,
        borderRadius: BorderRadius.circular(
          thumbnail ? QCopyRadius.md : QCopyRadius.xs,
        ),
      ),
    );

    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        FractionallySizedBox(
          widthFactor: 0.55,
          child: Container(
            height: 12,
            decoration: BoxDecoration(
              color: baseColor,
              borderRadius: BorderRadius.circular(QCopyRadius.xs),
            ),
          ),
        ),
        const SizedBox(height: QCopySpacing.space2),
        FractionallySizedBox(
          widthFactor: 0.32,
          child: Container(
            height: 10,
            decoration: BoxDecoration(
              color: baseColor,
              borderRadius: BorderRadius.circular(QCopyRadius.xs),
            ),
          ),
        ),
      ],
    );

    return Container(
      height: rowHeight,
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space2,
      ),
      child: Row(
        children: [
          box,
          const SizedBox(width: QCopySpacing.space3),
          Expanded(child: lines),
        ],
      ),
    );
  }
}

/// Empty state: no content at all (hero glyph → title → description).
class QCopyEmptyState extends StatelessWidget {
  /// Creates the state view.
  const QCopyEmptyState({
    required this.icon,
    required this.title,
    this.description,
    super.key,
  });

  /// Hero glyph (rendered at [QCopyIconSize.xl] in tertiary tone).
  final IconData icon;

  /// Primary copy.
  final String title;

  /// Supporting copy.
  final String? description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: QCopyIconSize.xl,
                color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: QCopySpacing.space4),
            Text(title, style: theme.textTheme.titleLarge),
            if (description != null) ...[
              const SizedBox(height: QCopySpacing.space2),
              Text(
                description!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// No-results state with an optional clear/reset action.
class QCopyNoResultsState extends StatelessWidget {
  /// Creates the state view.
  const QCopyNoResultsState({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  /// Hero glyph (rendered at [QCopyIconSize.xl] in tertiary tone).
  final IconData icon;

  /// Primary copy.
  final String message;

  /// Action label (e.g. "clear filters").
  final String? actionLabel;

  /// Action callback.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: QCopyIconSize.xl,
                color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: QCopySpacing.space3),
            Text(
              message,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            if (onAction != null) ...[
              const SizedBox(height: QCopySpacing.space3),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Error state with an optional retry action.
class QCopyErrorState extends StatelessWidget {
  /// Creates the state view.
  const QCopyErrorState({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onRetry,
    super.key,
  });

  /// Hero glyph (rendered at [QCopyIconSize.xl] in danger tone).
  final IconData icon;

  /// Primary copy.
  final String message;

  /// Retry label.
  final String? actionLabel;

  /// Retry callback.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: QCopyIconSize.xl, color: theme.colorScheme.error),
            const SizedBox(height: QCopySpacing.space3),
            Text(message, style: theme.textTheme.bodyMedium),
            if (onRetry != null) ...[
              const SizedBox(height: QCopySpacing.space3),
              ElevatedButton(onPressed: onRetry, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Offline notice pinned to the bottom of a list (offline status color).
class QCopyOfflineBar extends StatelessWidget {
  /// Creates the offline bar.
  const QCopyOfflineBar(
      {required this.label, this.icon = Icons.wifi_off, super.key});

  /// Localized notice copy.
  final String label;

  /// Leading glyph.
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offlineColor =
        QCopyTheme.statusColor(ConnectionStatusColor.offline, theme.brightness);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space2,
      ),
      decoration: BoxDecoration(
        color: offlineColor.withValues(alpha: QCopyAlpha.faint),
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Icon(icon, size: QCopyIconSize.sm, color: offlineColor),
          const SizedBox(width: QCopySpacing.space2),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(color: offlineColor),
            ),
          ),
        ],
      ),
    );
  }
}
