// T-24 (UI §7.6.2): File list item tile with download lifecycle UI.
//
// Layout: [file icon 28x28] [body two lines] [status badge + action buttons]
// Height: 64px (file-view density, UI §7.6.2).
//
// Animations (UI §7.6.7):
//   - Progress bar: TweenAnimationBuilder 300ms ease-out smoothing.
//   - Status badge: AnimatedSwitcher 200ms cross-fade.
//   - "Open" button: spring scale-in on downloaded.
// All animations respect reduce-motion.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/widgets/file_status_badge.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// A single file row in the file list (UI §7.6.2).
class FileListTile extends StatefulWidget {
  /// Creates a file list tile.
  const FileListTile({
    super.key,
    required this.item,
    required this.downloadState,
    this.selected = false,
    this.onDownload,
    this.onCancel,
    this.onOpen,
    this.onRetry,
    this.onTogglePin,
    this.onDelete,
  });

  /// The recent item backing this file.
  final RecentItem item;

  /// Current download lifecycle state for this file.
  final FileDownloadState downloadState;

  /// Whether this tile is selected (notification-jump highlight).
  final bool selected;

  /// Callback: user clicked "Download".
  final VoidCallback? onDownload;

  /// Callback: user clicked "Cancel".
  final VoidCallback? onCancel;

  /// Callback: user clicked "Open".
  final VoidCallback? onOpen;

  /// Callback: user clicked "Retry".
  final VoidCallback? onRetry;

  /// Callback: user clicked "Pin/Unpin".
  final VoidCallback? onTogglePin;

  /// Callback: user clicked "Delete".
  final VoidCallback? onDelete;

  @override
  State<FileListTile> createState() => _FileListTileState();
}

class _FileListTileState extends State<FileListTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final meta = FileMetadata.decodePayload(widget.item.payload);
    final item = widget.item;
    final downloadState = widget.downloadState;

    final isDownloading = downloadState.status == DownloadStatus.downloading;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: QCopySpacing.space1),
        decoration: qcopyTileDecoration(
          theme,
          selected: widget.selected,
          hovered: _hovered,
        ),
        child: InkWell(
          onTap: () => _onPrimaryAction(),
          onDoubleTap: downloadState.status == DownloadStatus.downloaded
              ? () => widget.onOpen?.call()
              : null,
          borderRadius: BorderRadius.circular(QCopyRadius.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space3,
              vertical: QCopySpacing.space2,
            ),
            child: Column(
              children: [
                // Main row.
                Row(
                  children: [
                    _FileIcon(mime: meta?.mime ?? ''),
                    const SizedBox(width: QCopySpacing.space3),
                    Expanded(
                      child: QCopyTileBody(
                        primary: meta?.filename ?? 'file',
                        secondary: _metaLine(item, meta, l10n),
                        primaryMono: true,
                      ),
                    ),
                    const SizedBox(width: QCopySpacing.space2),
                    FileStatusBadge(state: downloadState),
                    const SizedBox(width: QCopySpacing.space2),
                    _ActionButtons(
                      status: downloadState.status,
                      isRetryable: downloadState.isRetryable,
                      l10n: l10n,
                      reduceMotion: reduceMotion,
                      onDownload: widget.onDownload,
                      onCancel: widget.onCancel,
                      onOpen: widget.onOpen,
                      onRetry: widget.onRetry,
                      onTogglePin: widget.onTogglePin,
                      onDelete: widget.onDelete,
                      pinned: item.pinned,
                    ),
                  ],
                ),
                // Progress bar (downloading only).
                if (isDownloading) ...[
                  const SizedBox(height: QCopySpacing.space1),
                  _SmoothProgressBar(
                    progress: downloadState.progress,
                    reduceMotion: reduceMotion,
                  ),
                ],
                // Error reason (failed only).
                if (downloadState.status == DownloadStatus.failed) ...[
                  const SizedBox(height: QCopySpacing.space1),
                  _ErrorReason(
                    errorCode: downloadState.errorCode,
                    l10n: l10n,
                    theme: theme,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _onPrimaryAction() {
    switch (widget.downloadState.status) {
      case DownloadStatus.notDownloaded:
      case DownloadStatus.failed:
        if (widget.downloadState.isRetryable ||
            widget.downloadState.status == DownloadStatus.notDownloaded) {
          widget.onDownload?.call();
        } else if (widget.downloadState.status == DownloadStatus.failed &&
            widget.downloadState.isRetryable) {
          widget.onRetry?.call();
        }
        break;
      case DownloadStatus.downloaded:
        widget.onOpen?.call();
        break;
      case DownloadStatus.downloading:
      case DownloadStatus.queued:
        break;
    }
  }

  String _metaLine(RecentItem item, FileMetadata? meta, AppLocalizations l10n) {
    final sizeStr = _formatSize(meta?.size);
    final mimeStr = meta?.mime ?? '';
    final device = item.sourceDevice;
    final time = _relativeTime(item.serverTs);

    final parts = <String>[
      if (sizeStr != null) sizeStr,
      if (mimeStr.isNotEmpty) mimeStr.toUpperCase(),
      time,
    ];
    if (device != null && device.isNotEmpty) {
      parts.add(l10n.fileListFromDevice(device));
    }
    return parts.join(' · ');
  }

  String? _formatSize(int? bytes) {
    if (bytes == null || bytes == 0) return null;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _relativeTime(int ts) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final diff = now - ts;
    if (diff < 60000) return 'just now';
    if (diff < 3600000) return '${diff ~/ 60000} min ago';
    if (diff < 86400000) return '${diff ~/ 3600000} hr ago';
    return '${diff ~/ 86400000} d ago';
  }
}

// ---------------------------------------------------------------------------
// Sub-widgets
// ---------------------------------------------------------------------------

/// File type icon (28x28) colored by mime category.
class _FileIcon extends StatelessWidget {
  const _FileIcon({required this.mime});

  final String mime;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final category = FileMetadata.mimeToCategory(mime);

    final (iconData, color) = switch (category) {
      FileFilterType.document => (
          Icons.description,
          isLight ? QCopyColors.dangerLight : QCopyColors.dangerDark,
        ),
      FileFilterType.image => (
          Icons.image,
          isLight ? QCopyColors.mimeImageLight : QCopyColors.mimeImageDark,
        ),
      FileFilterType.archive => (
          Icons.folder_zip,
          isLight ? QCopyColors.warningLight : QCopyColors.warningDark,
        ),
      FileFilterType.other => (
          Icons.insert_drive_file,
          isLight ? QCopyColors.fgSecondaryLight : QCopyColors.fgSecondaryDark,
        ),
      FileFilterType.all => (
          Icons.insert_drive_file,
          isLight ? QCopyColors.fgSecondaryLight : QCopyColors.fgSecondaryDark,
        ),
    };

    return Icon(iconData, size: QCopyDesktopDimens.fileTileIconSize, color: color);
  }
}

/// Action button cluster, varies by download status.
class _ActionButtons extends StatelessWidget {
  const _ActionButtons({
    required this.status,
    required this.isRetryable,
    required this.l10n,
    required this.reduceMotion,
    required this.onDownload,
    required this.onCancel,
    required this.onOpen,
    required this.onRetry,
    required this.onTogglePin,
    required this.onDelete,
    required this.pinned,
  });

  final DownloadStatus status;
  final bool isRetryable;
  final AppLocalizations l10n;
  final bool reduceMotion;
  final VoidCallback? onDownload;
  final VoidCallback? onCancel;
  final VoidCallback? onOpen;
  final VoidCallback? onRetry;
  final VoidCallback? onTogglePin;
  final VoidCallback? onDelete;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildPrimaryButton(context),
        const SizedBox(width: QCopySpacing.space1),
        _iconButton(
          context,
          icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
          tooltip: pinned ? l10n.fileListButtonUnpin : l10n.fileListButtonPin,
          onTap: onTogglePin,
        ),
        _iconButton(
          context,
          icon: Icons.delete_outline,
          tooltip: l10n.fileListButtonDelete,
          onTap: onDelete,
        ),
      ],
    );
  }

  Widget _buildPrimaryButton(BuildContext context) {
    final button = switch (status) {
      DownloadStatus.notDownloaded => _ghostButton(
          context,
          label: l10n.fileListButtonDownload,
          icon: Icons.download,
          onTap: onDownload,
        ),
      DownloadStatus.queued => _ghostButton(
          context,
          label: l10n.fileListButtonCancel,
          icon: Icons.close,
          onTap: onCancel,
        ),
      DownloadStatus.downloading => _ghostButton(
          context,
          label: l10n.fileListButtonCancel,
          icon: Icons.close,
          onTap: onCancel,
        ),
      DownloadStatus.downloaded => _primaryButton(
          context,
          label: l10n.fileListButtonOpen,
          icon: Icons.open_in_new,
          onTap: onOpen,
        ),
      DownloadStatus.failed when isRetryable => _ghostButton(
          context,
          label: l10n.fileListButtonRetry,
          icon: Icons.refresh,
          onTap: onRetry,
        ),
      DownloadStatus.failed => SizedBox(
          width: 0,
          child: Text(l10n.fileListButtonRetry),
        ),
    };

    // Entrance for "Open" button (UI §7.6.7).
    if (status == DownloadStatus.downloaded && !reduceMotion) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.8, end: 1.0),
        duration: QCopyMotion.normal,
        curve: QCopyMotion.easeOut,
        builder: (context, scale, child) {
          return Transform.scale(scale: scale, child: child);
        },
        child: button,
      );
    }

    return button;
  }

  Widget _ghostButton(
    BuildContext context, {
    required String label,
    required IconData icon,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return _DebouncedIconButton(
      icon: icon,
      label: label,
      onTap: onTap,
      foreground: theme.colorScheme.primary,
      background:
          theme.colorScheme.primary.withValues(alpha: QCopyAlpha.faint),
    );
  }

  Widget _primaryButton(
    BuildContext context, {
    required String label,
    required IconData icon,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return _DebouncedIconButton(
      icon: icon,
      label: label,
      onTap: onTap,
      foreground: theme.colorScheme.onPrimary,
      background: theme.colorScheme.primary,
    );
  }

  Widget _iconButton(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: _DebouncedIconButton(
        icon: icon,
        label: tooltip,
        onTap: onTap,
        foreground: theme.brightness == Brightness.light
            ? QCopyColors.fgTertiaryLight
            : QCopyColors.fgTertiaryDark,
        background: Colors.transparent,
        compact: true,
      ),
    );
  }
}

/// Smooth progress bar with TweenAnimationBuilder (UI §7.6.7).
class _SmoothProgressBar extends StatelessWidget {
  const _SmoothProgressBar({
    required this.progress,
    required this.reduceMotion,
  });

  final double progress;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (reduceMotion) {
      return LinearProgressIndicator(
        value: progress.clamp(0.0, 1.0),
        minHeight: 3,
        backgroundColor:
            theme.colorScheme.primary.withValues(alpha: QCopyAlpha.soft),
        valueColor: AlwaysStoppedAnimation(theme.colorScheme.primary),
      );
    }

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: progress.clamp(0.0, 1.0)),
      duration: QCopyMotion.normal,
      curve: QCopyMotion.easeOut,
      builder: (context, value, _) {
        return LinearProgressIndicator(
          value: value,
          minHeight: 3,
          backgroundColor: theme.colorScheme.primary
              .withValues(alpha: QCopyAlpha.soft),
          valueColor: AlwaysStoppedAnimation(theme.colorScheme.primary),
        );
      },
    );
  }
}

/// Error reason caption (UI §7.6.6 download failure).
class _ErrorReason extends StatelessWidget {
  const _ErrorReason({
    required this.errorCode,
    required this.l10n,
    required this.theme,
  });

  final String? errorCode;
  final AppLocalizations l10n;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final message = switch (errorCode) {
      'NOT_FOUND' => l10n.fileListErrorNotFound,
      'QUOTA_EXCEEDED' => l10n.fileListErrorQuota,
      'INTEGRITY_FAIL' => l10n.fileListErrorIntegrity,
      'TIMEOUT' => l10n.fileListErrorTimeout,
      'NETWORK_ERROR' => l10n.fileListErrorNetwork,
      _ => l10n.fileListErrorNetwork,
    };

    return Text(
      message,
      style: theme.textTheme.labelSmall?.copyWith(
        color: qcopyToneColor(QCopyTone.danger, theme.brightness),
      ),
    );
  }
}

/// Debounced icon+label button (flutter-dev: button debounce 500ms).
class _DebouncedIconButton extends StatefulWidget {
  /// Debounce window; repeated taps inside it are dropped.
  static const Duration _kTapDebounce = Duration(milliseconds: 500);

  const _DebouncedIconButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.foreground,
    required this.background,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color foreground;
  final Color background;
  final bool compact;

  @override
  State<_DebouncedIconButton> createState() => _DebouncedIconButtonState();
}

class _DebouncedIconButtonState extends State<_DebouncedIconButton> {
  bool _disabled = false;
  Timer? _debounceTimer;

  void _handleTap() {
    if (_disabled || widget.onTap == null) return;
    setState(() => _disabled = true);
    widget.onTap!();
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_DebouncedIconButton._kTapDebounce, () {
      if (mounted) setState(() => _disabled = false);
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: _disabled ? null : _handleTap,
      borderRadius: BorderRadius.circular(QCopyRadius.sm),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: widget.compact ? QCopySpacing.space1 : QCopySpacing.space2,
          vertical: QCopySpacing.space1,
        ),
        decoration: BoxDecoration(
          color: widget.background,
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(widget.icon, size: QCopyIconSize.sm, color: widget.foreground),
            if (!widget.compact) ...[
              const SizedBox(width: QCopySpacing.space1),
              Text(
                widget.label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: widget.foreground,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
