// T-20: Visual state widgets for the history popup (UI design §3.3).
//
// Contains: skeleton (loading), empty state, no-results, error, and the
// offline bar. All strings sourced from AppLocalizations; all visual values
// from QCopyTokens.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';

/// Skeleton placeholder shown while items load (UI design §3.3).
///
/// Renders 4 shimmer list-item placeholders. The shimmer animation is a
/// simple opacity pulse (1000 ms loop) that degrades to a static box when
/// [MediaQuery.disableAnimations] is true.
class HistorySkeleton extends StatefulWidget {
  /// Creates the skeleton.
  const HistorySkeleton({super.key});

  @override
  State<HistorySkeleton> createState() => _HistorySkeletonState();
}

class _HistorySkeletonState extends State<HistorySkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    // Defer animation start to after first frame so we can check
    // disableAnimations from context.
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

  bool get _disableAnimations =>
      MediaQuery.disableAnimationsOf(context);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseColor = theme.colorScheme.surfaceContainerHighest;

    final placeholder = _SkeletonRow(
      baseColor: baseColor,
      animation: _controller,
      animate: !_disableAnimations,
    );

    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: 4,
      physics: const NeverScrollableScrollPhysics(),
      itemBuilder: (_, __) => placeholder,
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({
    required this.baseColor,
    required this.animation,
    required this.animate,
  });

  final Color baseColor;
  final Animation<double> animation;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final box = Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: BorderRadius.circular(QCopyRadius.xs),
        ),
      ),
    );

    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 220,
          height: 12,
          decoration: BoxDecoration(
            color: baseColor,
            borderRadius: BorderRadius.circular(QCopyRadius.xs),
          ),
        ),
        SizedBox(height: QCopySpacing.space2),
        Container(
          width: 120,
          height: 10,
          decoration: BoxDecoration(
            color: baseColor,
            borderRadius: BorderRadius.circular(QCopyRadius.xs),
          ),
        ),
      ],
    );

    final content = Container(
      height: 56,
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space2,
      ),
      child: Row(
        children: [
          box,
          SizedBox(width: QCopySpacing.space3),
          Expanded(child: lines),
        ],
      ),
    );

    if (!animate) return content;

    return AnimatedBuilder(
      animation: animation,
      builder: (_, child) {
        return Opacity(opacity: 0.4 + animation.value * 0.4, child: child);
      },
      child: content,
    );
  }
}

/// Empty state when there is no clipboard history at all (UI design §3.3).
class HistoryEmptyState extends StatelessWidget {
  /// Creates the empty state.
  const HistoryEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.content_paste,
              size: 48,
              color: theme.textTheme.labelSmall?.color,
            ),
            SizedBox(height: QCopySpacing.space6),
            Text(l10n.historyEmptyTitle, style: theme.textTheme.headlineSmall),
            SizedBox(height: QCopySpacing.space2),
            Text(
              l10n.historyEmptyDesc,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// No-results state when the search query matches nothing (UI design §3.3).
class HistoryNoResults extends StatelessWidget {
  /// Creates the no-results state.
  const HistoryNoResults({super.key, required this.query, this.onClear});

  /// The active search query.
  final String query;

  /// Callback when the user taps "Clear search".
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off,
              size: 40,
              color: theme.textTheme.labelSmall?.color,
            ),
            SizedBox(height: QCopySpacing.space4),
            Text(
              l10n.historyNoResults(query),
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            if (onClear != null) ...[
              SizedBox(height: QCopySpacing.space4),
              OutlinedButton(
                onPressed: onClear,
                child: Text(l10n.historyClearSearch),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Error state when local cache cannot be read (UI design §3.3).
class HistoryErrorState extends StatelessWidget {
  /// Creates the error state.
  const HistoryErrorState({super.key, this.onRetry});

  /// Callback when the user taps "Retry".
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.warning_amber_rounded,
              size: 48,
              color: theme.colorScheme.error,
            ),
            SizedBox(height: QCopySpacing.space4),
            Text(l10n.historyLoadError, style: theme.textTheme.bodyMedium),
            if (onRetry != null) ...[
              SizedBox(height: QCopySpacing.space4),
              ElevatedButton(
                onPressed: onRetry,
                child: Text(l10n.historyRetryButton),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Bottom bar shown when the connection is offline (UI design §3.2).
class HistoryOfflineBar extends StatelessWidget {
  /// Creates the offline bar.
  const HistoryOfflineBar({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final offlineColor = QCopyTheme.statusColor(
      ConnectionStatusColor.offline,
      theme.brightness,
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space2,
      ),
      decoration: BoxDecoration(
        color: offlineColor.withValues(alpha: 0.08),
        border: Border(
          top: BorderSide(color: theme.dividerColor),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off, size: 14, color: offlineColor),
          SizedBox(width: QCopySpacing.space2),
          Expanded(
            child: Text(
              l10n.historyOfflineBar,
              style: theme.textTheme.labelSmall?.copyWith(color: offlineColor),
            ),
          ),
        ],
      ),
    );
  }
}
