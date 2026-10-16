// T-24 (UI §7.6.2): Status badge for file download lifecycle.
//
// Renders a compact pill chip showing the current download status:
//   not-downloaded / queued / downloading (with %) / downloaded / failed.
// Colour comes from the shared semantic tones (qcopyToneColor /
// qcopyToneContainer), radius/alpha/icon size from the UI tokens.
// Uses AnimatedSwitcher for smooth state transitions (UI §7.6.7) and
// respects reduce-motion via MediaQuery.disableAnimationsOf.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Compact pill badge showing a file's download status (UI §7.6.2).
class FileStatusBadge extends StatelessWidget {
  /// Creates a status badge.
  const FileStatusBadge({
    super.key,
    required this.state,
  });

  /// The download state to render.
  final FileDownloadState state;

  /// PRD §5: the badge state spoken for screen readers — e.g. "已下载 /
  /// 下载中 47% / 下载失败，可重试" — shared with the tile row label so the
  /// whole row announces one coherent status.
  static String semanticsLabelFor(
      FileDownloadState state, AppLocalizations l10n) {
    return switch (state.status) {
      DownloadStatus.notDownloaded => l10n.fileListStatusNotDownloaded,
      DownloadStatus.queued => l10n.fileListStatusQueued,
      DownloadStatus.downloading =>
        l10n.fileListStatusDownloading((state.progress * 100).round()),
      DownloadStatus.downloaded => l10n.fileListStatusDownloaded,
      DownloadStatus.failed when state.isRetryable =>
        l10n.fileListStatusFailedRetryable,
      DownloadStatus.failed => l10n.fileListStatusFailed,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final (label, fgColor, bgColor, icon) = _resolveVisuals(
      state,
      l10n,
      theme,
    );
    final semanticsLabel = FileStatusBadge.semanticsLabelFor(state, l10n);

    final badge = Semantics(
      label: semanticsLabel,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: QCopySpacing.space2,
          vertical: QCopySpacing.space1,
        ),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(QCopyRadius.pill),
          border: Border.all(
            color: fgColor.withValues(alpha: QCopyAlpha.border),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: QCopyIconSize.xs, color: fgColor),
              const SizedBox(width: QCopySpacing.space1),
            ],
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(color: fgColor),
            ),
          ],
        ),
      ),
    );

    if (reduceMotion) return badge;

    return AnimatedSwitcher(
      duration: QCopyMotion.fast,
      switchInCurve: QCopyMotion.easeInOut,
      switchOutCurve: QCopyMotion.easeInOut,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: child,
      ),
      child: KeyedSubtree(
        key: ValueKey(state.status),
        child: badge,
      ),
    );
  }

  /// Maps [state] to (label, foreground, background, icon).
  ///
  /// Fills go through [qcopyToneContainer] so the badge shares the banner /
  /// status-card tone language instead of its own alphas.
  (String, Color, Color, IconData?) _resolveVisuals(
    FileDownloadState state,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    final brightness = theme.brightness;
    switch (state.status) {
      case DownloadStatus.notDownloaded:
        return (
          l10n.fileListStatusNotDownloaded,
          brightness == Brightness.light
              ? QCopyColors.fgTertiaryLight
              : QCopyColors.fgTertiaryDark,
          Colors.transparent,
          null,
        );
      case DownloadStatus.queued:
        return (
          l10n.fileListStatusQueued,
          brightness == Brightness.light
              ? QCopyColors.fgTertiaryLight
              : QCopyColors.fgTertiaryDark,
          qcopyToneContainer(QCopyTone.neutral, brightness),
          Icons.schedule,
        );
      case DownloadStatus.downloading:
        final percent = (state.progress * 100).round();
        return (
          l10n.fileListStatusDownloading(percent),
          qcopyToneColor(QCopyTone.brand, brightness),
          qcopyToneContainer(QCopyTone.brand, brightness),
          Icons.download,
        );
      case DownloadStatus.downloaded:
        return (
          l10n.fileListStatusDownloaded,
          qcopyToneColor(QCopyTone.success, brightness),
          qcopyToneContainer(QCopyTone.success, brightness),
          Icons.check_circle_outline,
        );
      case DownloadStatus.failed:
        return (
          l10n.fileListStatusFailed,
          qcopyToneColor(QCopyTone.danger, brightness),
          qcopyToneContainer(QCopyTone.danger, brightness),
          Icons.error_outline,
        );
    }
  }
}
