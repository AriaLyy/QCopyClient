/// T-31 UE placeholders (UI design §3): loading skeleton, first-run empty,
/// no-results and error states — delegates to the shared state views
/// (style guide §5.7) with the assistant's mobile-density rows.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_state_views.dart';

/// Loading skeleton with a looping shimmer fade.
class AssistantSkeleton extends StatelessWidget {
  /// Creates the skeleton.
  const AssistantSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return QCopySkeletonList(
      rowCount: 6,
      rowHeight: QCopyCompactDimens.listItemHeight,
      leadingSize: QCopyCompactDimens.thumbSize,
      thumbnail: true,
    );
  }
}

/// First-run empty state.
class AssistantEmptyPlaceholder extends StatelessWidget {
  /// Creates the placeholder.
  const AssistantEmptyPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyEmptyState(
      icon: Icons.content_paste_off_outlined,
      title: l10n.emptyTitle,
      description: l10n.emptyBody,
    );
  }
}

/// Search/filter produced nothing.
class AssistantNoResultsPlaceholder extends StatelessWidget {
  /// Creates the placeholder.
  const AssistantNoResultsPlaceholder({required this.onClear, super.key});

  /// Resets query + filters.
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyNoResultsState(
      icon: Icons.search_off,
      message: l10n.noResultsTitle,
      actionLabel: l10n.noResultsClear,
      onAction: onClear,
    );
  }
}

/// Cache read failure.
class AssistantErrorPlaceholder extends StatelessWidget {
  /// Creates the placeholder.
  const AssistantErrorPlaceholder({required this.onRetry, super.key});

  /// Re-runs the cache load.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return QCopyErrorState(
      icon: Icons.cloud_off_outlined,
      message: l10n.errorTitle,
      actionLabel: l10n.errorRetry,
      onRetry: onRetry,
    );
  }
}
