// T-24 (UI §7.6.6): Empty, skeleton, error, and offline states for the file
// list.
//
// These are thin delegations onto the shared state views
// (`qcopy_state_views.dart`) — the file list keeps its own *named* entry
// points (tests and the page refer to these types) but no longer owns a
// second implementation of a skeleton / empty / error / offline view. Row and
// leading metrics come from the desktop dimension tokens so the skeleton
// mirrors a real `QCopyItemRow` list row.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_state_views.dart';

/// Skeleton loading state: placeholder rows mirroring the 64px file rows.
class FileListSkeleton extends StatelessWidget {
  /// Creates a skeleton.
  const FileListSkeleton({super.key, this.itemCount = 6});

  /// Number of placeholder rows.
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return QCopySkeletonList(
      rowCount: itemCount,
      rowHeight: QCopyDesktopDimens.fileTileHeight,
      leadingSize: QCopyDesktopDimens.fileTileIconSize,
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
    return QCopyEmptyState(
      icon: Icons.folder_open,
      title: l10n.fileListEmptyTitle,
      description: l10n.fileListEmptyBody,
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
    return QCopyNoResultsState(
      icon: Icons.search_off,
      message: l10n.fileListNoResults,
      actionLabel: l10n.fileListClearFilters,
      onAction: onClear,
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
    return QCopyErrorState(
      icon: Icons.warning_amber_rounded,
      message: l10n.fileListLoadError,
      actionLabel: l10n.fileListRetryLoad,
      onRetry: onRetry,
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
    return QCopyOfflineBar(label: l10n.fileListOfflineBar);
  }
}
