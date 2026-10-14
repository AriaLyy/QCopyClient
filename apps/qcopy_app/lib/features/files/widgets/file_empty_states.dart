// T-24 (UI §7.6.6): Empty, skeleton, error, and offline states for the file list.
//
// All states use Clay Trust design tokens (QCopyColors/QCopySpacing/etc.).
// Skeletons use a shimmer-like pulse animation.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Skeleton loading state: 6 placeholder rows with shimmer (UI §7.6.6).
class FileListSkeleton extends StatefulWidget {
  /// Creates a skeleton.
  const FileListSkeleton({super.key, this.itemCount = 6});

  /// Number of placeholder rows.
  final int itemCount;

  @override
  State<FileListSkeleton> createState() => _FileListSkeletonState();
}

class _FileListSkeletonState extends State<FileListSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final baseColor = theme.brightness == Brightness.light
        ? QCopyColors.bgSurfaceLight
        : QCopyColors.bgSurfaceDark;
    final shimmerColor = theme.brightness == Brightness.light
        ? QCopyColors.borderSubtleLight
        : QCopyColors.borderSubtleDark;

    return ListView.builder(
      itemCount: widget.itemCount,
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space4,
            vertical: QCopySpacing.space2,
          ),
          child: Row(
            children: [
              _shimmerBox(baseColor, shimmerColor, reduceMotion, 28, 28),
              const SizedBox(width: QCopySpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _shimmerBox(
                        baseColor, shimmerColor, reduceMotion, double.infinity, 14),
                    const SizedBox(height: QCopySpacing.space1),
                    _shimmerBox(
                        baseColor, shimmerColor, reduceMotion, 200, 12),
                  ],
                ),
              ),
              const SizedBox(width: QCopySpacing.space2),
              _shimmerBox(baseColor, shimmerColor, reduceMotion, 80, 20),
            ],
          ),
        );
      },
    );
  }

  Widget _shimmerBox(
    Color base,
    Color shimmer,
    bool reduceMotion,
    double width,
    double height,
  ) {
    if (reduceMotion) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: shimmer,
          borderRadius: BorderRadius.circular(QCopyRadius.xs),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final color = Color.lerp(base, shimmer, t)!;
        return Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(QCopyRadius.xs),
          ),
        );
      },
    );
  }
}

/// Empty state: no files at all (UI §7.6.6).
class FileListEmptyState extends StatelessWidget {
  /// Creates the empty state.
  const FileListEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.folder_open,
            size: 48,
            color: theme.brightness == Brightness.light
                ? QCopyColors.fgTertiaryLight
                : QCopyColors.fgTertiaryDark,
          ),
          const SizedBox(height: QCopySpacing.space4),
          Text(
            l10n.fileListEmptyTitle,
            style: TextStyle(
              fontSize: QCopyTypography.displaySm,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: QCopySpacing.space2),
          Text(
            l10n.fileListEmptyBody,
            style: TextStyle(
              fontSize: QCopyTypography.bodySm,
              color: theme.brightness == Brightness.light
                  ? QCopyColors.fgTertiaryLight
                  : QCopyColors.fgTertiaryDark,
            ),
          ),
        ],
      ),
    );
  }
}

/// No-results state: search/filter matched nothing (UI §7.6.6).
class FileListNoResults extends StatelessWidget {
  /// Creates the no-results state.
  const FileListNoResults({super.key, this.onClear});

  /// Callback for the "clear filters" button.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.search_off,
            size: 40,
            color: theme.brightness == Brightness.light
                ? QCopyColors.fgTertiaryLight
                : QCopyColors.fgTertiaryDark,
          ),
          const SizedBox(height: QCopySpacing.space3),
          Text(
            l10n.fileListNoResults,
            style: TextStyle(
              fontSize: QCopyTypography.bodyMd,
              color: theme.colorScheme.onSurface,
            ),
          ),
          if (onClear != null) ...[
            const SizedBox(height: QCopySpacing.space2),
            TextButton(
              onPressed: onClear,
              child: Text(l10n.fileListClearFilters),
            ),
          ],
        ],
      ),
    );
  }
}

/// Error state: local data read failed (UI §7.6.6).
class FileListErrorState extends StatelessWidget {
  /// Creates the error state.
  const FileListErrorState({super.key, this.onRetry});

  /// Callback for the "retry loading" button.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 40,
            color: theme.brightness == Brightness.light
                ? QCopyColors.dangerLight
                : QCopyColors.dangerDark,
          ),
          const SizedBox(height: QCopySpacing.space3),
          Text(
            l10n.fileListLoadError,
            style: TextStyle(
              fontSize: QCopyTypography.bodyMd,
              color: theme.colorScheme.onSurface,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: QCopySpacing.space3),
            ElevatedButton(
              onPressed: onRetry,
              child: Text(l10n.fileListRetryLoad),
            ),
          ],
        ],
      ),
    );
  }
}

/// Offline bottom bar (UI §7.6.6).
class FileListOfflineBar extends StatelessWidget {
  /// Creates the offline bar.
  const FileListOfflineBar({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space2,
      ),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.light
            ? QCopyColors.borderSubtleLight
            : QCopyColors.borderSubtleDark,
      ),
      child: Text(
        l10n.fileListOfflineBar,
        style: TextStyle(
          fontSize: QCopyTypography.caption,
          color: theme.brightness == Brightness.light
              ? QCopyColors.fgTertiaryLight
              : QCopyColors.fgTertiaryDark,
        ),
      ),
    );
  }
}
