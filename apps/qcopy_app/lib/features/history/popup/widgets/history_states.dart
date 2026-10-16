// T-20: Visual state widgets for the history popup (UI design §3.3).
//
// Thin delegates onto the shared state views (style guide §5.7 / §11) — the
// public class names stay because the popup and its tests look them up by
// type; everything below them is the one list-state implementation the desktop
// surfaces share. Only the row metrics are local, so the skeleton mirrors a
// real history row (height [QCopyDesktopDimens.historyTileHeight], leading box
// the kind block) rather than a generic one.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_state_views.dart';

/// Skeleton placeholder shown while items load (UI design §3.3).
class HistorySkeleton extends StatelessWidget {
  /// Creates the skeleton.
  const HistorySkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const QCopySkeletonList(
      rowCount: 4,
      rowHeight: QCopyDesktopDimens.historyTileHeight,
      leadingSize: QCopyDesktopDimens.fileTileIconSize,
    );
  }
}

/// Empty state when there is no clipboard history at all (UI design §3.3).
class HistoryEmptyState extends StatelessWidget {
  /// Creates the state.
  const HistoryEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyEmptyState(
      icon: Icons.content_paste,
      title: l10n.historyEmptyTitle,
      description: l10n.historyEmptyDesc,
    );
  }
}

/// No-results state when the search query matches nothing (UI design §3.3).
class HistoryNoResults extends StatelessWidget {
  /// Creates the state.
  const HistoryNoResults({super.key, required this.query, this.onClear});

  /// The active search query.
  final String query;

  /// Callback when the user taps "Clear search".
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyNoResultsState(
      icon: Icons.search_off,
      message: l10n.historyNoResults(query),
      actionLabel: l10n.historyClearSearch,
      onAction: onClear,
    );
  }
}

/// Error state when local cache cannot be read (UI design §3.3).
class HistoryErrorState extends StatelessWidget {
  /// Creates the state.
  const HistoryErrorState({super.key, this.onRetry});

  /// Callback when the user taps "Retry".
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyErrorState(
      icon: Icons.warning_amber_rounded,
      message: l10n.historyLoadError,
      actionLabel: l10n.historyRetryButton,
      onRetry: onRetry,
    );
  }
}

/// Bottom bar shown when the connection is offline (UI design §3.2).
class HistoryOfflineBar extends StatelessWidget {
  /// Creates the bar.
  const HistoryOfflineBar({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyOfflineBar(label: l10n.historyOfflineBar);
  }
}
