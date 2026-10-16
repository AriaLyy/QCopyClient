// T-24 (UI §7.6.2): File list item tile — redesigned 2026-10 to the
// system-file-manager / WeChat file-row language.
//
// Layout (64px row, UI §7.6.2 density):
//   [40 type badge] [name + meta] [size column] [one primary action] [⋮]
//
// What changed and why:
//   - The row used to render `payload` through a metadata decoder nothing ever
//     wrote, so every row said "file" with no size and one grey glyph. The
//     shared FileMetadata codec now carries the real name/size/kind.
//   - The status pill duplicated what the action glyph already said, and three
//     always-visible buttons per row made the list unreadable. One primary
//     action plus an overflow menu now carries the same commands.
//   - Transient status (排队中 / 下载中 47% / 失败原因) lives in the meta line,
//     which is where the eye already is; the progress bar rides the row's
//     bottom edge instead of adding a second line.
// Animations respect reduce-motion; the size column is monospaced so the
// numbers form a scannable column and never jitter while downloading.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/widgets/file_status_badge.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Row height (UI §7.6.2 file-view density) — the shared desktop file-row
/// metric, so the skeleton in `file_empty_states.dart` mirrors this tile.
const double kFileListRowHeight = QCopyDesktopDimens.fileTileHeight;

/// A single file row in the file list (UI §7.6.2).
class FileListTile extends StatelessWidget {
  /// Creates a file list tile.
  const FileListTile({
    super.key,
    required this.item,
    required this.downloadState,
    this.selected = false,
    this.previewBytes,
    this.onDownload,
    this.onCancel,
    this.onOpen,
    this.onSaveAs,
    this.onRetry,
    this.onTogglePin,
    this.onDelete,
  });

  /// The recent item backing this file.
  final RecentItem item;

  /// Current download lifecycle state for this file.
  final FileDownloadState downloadState;

  /// Whether this tile is selected (notification-jump / keyboard focus).
  final bool selected;

  /// Thumbnail bytes for an image-kind file, when the preview landed inline.
  final Uint8List? previewBytes;

  /// Callback: user clicked "Download".
  final VoidCallback? onDownload;

  /// Callback: user clicked "Cancel".
  final VoidCallback? onCancel;

  /// Callback: user clicked "Open".
  final VoidCallback? onOpen;

  /// Callback: user picked "Save as" from the overflow menu.
  final VoidCallback? onSaveAs;

  /// Callback: user clicked "Retry".
  final VoidCallback? onRetry;

  /// Callback: user clicked "Pin/Unpin".
  final VoidCallback? onTogglePin;

  /// Callback: user clicked "Delete".
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final meta = FileMetadata.fromItem(item);
    final showThumb = meta.kind == FileClipKind.image && previewBytes != null;

    // PRD §5: the row reads as ONE coherent screen-reader announcement —
    // filename, size, meta line and the download-state phrase.
    final rowLabel = [
      meta.filename,
      if (meta.sizeLabel != null) meta.sizeLabel!,
      _relativeTime(item.serverTs, l10n),
      if ((item.sourceDevice ?? '').isNotEmpty)
        l10n.fileListFromDevice(_shortDevice(item.sourceDevice!)),
      FileStatusBadge.semanticsLabelFor(downloadState, l10n),
    ].join(', ');

    return Semantics(
      container: true,
      button: true,
      label: rowLabel,
      onTap: _onPrimaryAction,
      child: _HoverRow(
        selected: selected,
        onTap: _onPrimaryAction,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: QCopySpacing.space3,
                vertical: QCopySpacing.space2,
              ),
              child: Row(
                children: [
                  _FileTypeBadge(
                    meta: meta,
                    thumbBytes: showThumb ? previewBytes : null,
                  ),
                  const SizedBox(width: QCopySpacing.space3),
                  Expanded(
                    child: _FileBody(
                      meta: meta,
                      downloadState: downloadState,
                      pinned: item.pinned,
                      device: item.sourceDevice,
                      timestamp: item.serverTs,
                      l10n: l10n,
                      theme: theme,
                    ),
                  ),
                  const SizedBox(width: QCopySpacing.space2),
                  _SizeColumn(
                    meta: meta,
                    downloadState: downloadState,
                    theme: theme,
                  ),
                  const SizedBox(width: QCopySpacing.space2),
                  _PrimaryAction(
                    key: Key('file-action-${item.dedupHash}'),
                    downloadState: downloadState,
                    l10n: l10n,
                    reduceMotion: reduceMotion,
                    onDownload: onDownload,
                    onCancel: onCancel,
                    onOpen: onOpen,
                    onRetry: onRetry,
                  ),
                  _OverflowMenu(
                    l10n: l10n,
                    pinned: item.pinned,
                    canSaveAs:
                        downloadState.status == DownloadStatus.downloaded,
                    onTogglePin: onTogglePin,
                    onSaveAs: onSaveAs,
                    onDelete: onDelete,
                  ),
                ],
              ),
            ),
            if (downloadState.status == DownloadStatus.downloading ||
                downloadState.status == DownloadStatus.queued)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _RowProgress(
                  progress: downloadState.status == DownloadStatus.downloading
                      ? downloadState.progress
                      : 0,
                  indeterminate: downloadState.status == DownloadStatus.queued,
                  reduceMotion: reduceMotion,
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _onPrimaryAction() {
    switch (downloadState.status) {
      case DownloadStatus.notDownloaded:
        onDownload?.call();
        break;
      case DownloadStatus.failed:
        if (downloadState.isRetryable) onRetry?.call();
        break;
      case DownloadStatus.downloaded:
        onOpen?.call();
        break;
      case DownloadStatus.downloading:
      case DownloadStatus.queued:
        break;
    }
  }
}

// ---------------------------------------------------------------------------
// Sub-widgets
// ---------------------------------------------------------------------------

/// Coarse relative age, localized (the row used to hardcode English "2 hr
/// ago" into a Chinese UI).
String _relativeTime(int ts, AppLocalizations l10n) {
  final diff = DateTime.now().millisecondsSinceEpoch - ts;
  if (diff < 60000) return l10n.fileListTimeJustNow;
  if (diff < 3600000) return l10n.fileListTimeMinutesAgo(diff ~/ 60000);
  if (diff < 86400000) return l10n.fileListTimeHoursAgo(diff ~/ 3600000);
  return l10n.fileListTimeDaysAgo(diff ~/ 86400000);
}

/// Device ids arrive as uuids; the first 8 chars disambiguate at a glance and
/// keep the meta line short enough to survive a narrow window.
String _shortDevice(String device) {
  final cleaned = device.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  if (cleaned.length <= 8) return device;
  return device.substring(0, 8);
}

/// Row chrome: hover wash (desktop pointer) and the keyboard/jump selection
/// treatment, both rendered through the shared [qcopyTileDecoration] — the
/// style profile in force decides the radius, the wash alphas and the
/// leading selection indicator.
class _HoverRow extends StatefulWidget {
  const _HoverRow({
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_HoverRow> createState() => _HoverRowState();
}

class _HoverRowState extends State<_HoverRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final style = QCopyStyleProfile.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(style.rowRadius),
        child: Container(
          height: kFileListRowHeight,
          decoration: qcopyTileDecoration(
            context,
            selected: widget.selected,
            hovered: _hover,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// 40x40 kind badge: a real thumbnail for images, otherwise the kind glyph on
/// a tinted block; unknown types show their extension instead of a glyph so
/// two unrelated files never look identical.
class _FileTypeBadge extends StatelessWidget {
  const _FileTypeBadge({required this.meta, this.thumbBytes});

  final FileMetadata meta;
  final Uint8List? thumbBytes;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    const size = QCopyDesktopDimens.historyThumbSize;

    if (thumbBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
        child: Image.memory(
          thumbBytes!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _glyph(context, isLight, size),
        ),
      );
    }
    return _glyph(context, isLight, size);
  }

  Widget _glyph(BuildContext context, bool isLight, double size) {
    final theme = Theme.of(context);
    final color = QCopyColors.fileKind(Theme.of(context).brightness, meta.kind);
    final icon = switch (meta.kind) {
      FileClipKind.document => Icons.description_outlined,
      FileClipKind.image => Icons.image_outlined,
      FileClipKind.archive => Icons.folder_zip_outlined,
      FileClipKind.other => Icons.insert_drive_file_outlined,
    };
    final ext = meta.extensionBadge;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(
            alpha: isLight ? QCopyAlpha.faint : QCopyAlpha.soft),
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
      ),
      alignment: Alignment.center,
      child: meta.kind == FileClipKind.other && ext.isNotEmpty
          ? Text(
              ext,
              style: theme.textTheme.labelSmall?.copyWith(
                fontFamily: QCopyTypography.monoFontFamily,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: color,
              ),
            )
          : Icon(icon, size: QCopyIconSize.md, color: color),
    );
  }
}

/// Name line (+ pin marker) and the meta line, which also carries transient
/// download status and failure reasons.
class _FileBody extends StatelessWidget {
  const _FileBody({
    required this.meta,
    required this.downloadState,
    required this.pinned,
    required this.device,
    required this.timestamp,
    required this.l10n,
    required this.theme,
  });

  final FileMetadata meta;
  final FileDownloadState downloadState;
  final bool pinned;
  final String? device;
  final int timestamp;
  final AppLocalizations l10n;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final status = downloadState.status;
    final metaText = switch (status) {
      DownloadStatus.failed => _errorText(l10n),
      DownloadStatus.queued => l10n.fileListStatusQueued,
      DownloadStatus.downloading =>
        l10n.fileListStatusDownloading((downloadState.progress * 100).round()),
      _ => [
          _relativeTime(timestamp, l10n),
          if ((device ?? '').isNotEmpty)
            l10n.fileListFromDevice(_shortDevice(device!)),
        ].join(' · '),
    };
    final metaColor = switch (status) {
      DownloadStatus.failed => theme.colorScheme.error,
      DownloadStatus.queued ||
      DownloadStatus.downloading =>
        theme.colorScheme.primary,
      _ => theme.colorScheme.onSurfaceVariant,
    };

    // The two copy lines render through the shared [QCopyTileBody]. Its
    // secondary line paints with `onSurfaceVariant`, so the status-driven
    // colour (error red / progress accent) is carried by remapping that one
    // role inside this subtree — the shared widget itself stays untouched.
    final body = Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(onSurfaceVariant: metaColor),
      ),
      child: QCopyTileBody(
        primary: meta.filename,
        secondary: metaText,
      ),
    );

    if (!pinned) return body;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: QCopySpacing.space1),
          child: Icon(
            Icons.push_pin,
            size: QCopyIconSize.xs,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: QCopySpacing.space1),
        Expanded(child: body),
      ],
    );
  }

  String _errorText(AppLocalizations l10n) {
    return switch (downloadState.errorCode) {
      'NOT_FOUND' => l10n.fileListErrorNotFound,
      'QUOTA_EXCEEDED' => l10n.fileListErrorQuota,
      'INTEGRITY_FAIL' => l10n.fileListErrorIntegrity,
      'TIMEOUT' => l10n.fileListErrorTimeout,
      _ => l10n.fileListErrorNetwork,
    };
  }
}

/// Right-aligned size column (monospaced so the numbers line up as a column).
class _SizeColumn extends StatelessWidget {
  const _SizeColumn({
    required this.meta,
    required this.downloadState,
    required this.theme,
  });

  final FileMetadata meta;
  final FileDownloadState downloadState;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final text = switch (downloadState.status) {
      DownloadStatus.downloading =>
        '${(downloadState.progress * 100).round()}%',
      _ => meta.sizeLabel ?? '—',
    };
    return SizedBox(
      width: 76,
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        textAlign: TextAlign.right,
        style: TextStyle(
          fontFamily: QCopyTypography.monoFontFamily,
          fontSize: QCopyTypography.bodySm,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: downloadState.status == DownloadStatus.downloading
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Row command icon button (download / cancel / open / retry): rendered
/// through the shared [QCopyTileActionButton], with two local adaptations the
/// shared part does not expose yet — the filled "Open" chip and a debounced
/// tap so a double click cannot start two transfers.
class _PrimaryAction extends StatefulWidget {
  const _PrimaryAction({
    super.key,
    required this.downloadState,
    required this.l10n,
    required this.reduceMotion,
    required this.onDownload,
    required this.onCancel,
    required this.onOpen,
    required this.onRetry,
  });

  final FileDownloadState downloadState;
  final AppLocalizations l10n;
  final bool reduceMotion;
  final VoidCallback? onDownload;
  final VoidCallback? onCancel;
  final VoidCallback? onOpen;
  final VoidCallback? onRetry;

  @override
  State<_PrimaryAction> createState() => _PrimaryActionState();
}

class _PrimaryActionState extends State<_PrimaryAction> {
  /// Debounce window for row commands (functional guard, not motion).
  static const Duration _kDebounce = Duration(milliseconds: 500);

  Timer? _debounce;

  @override
  void dispose() {
    // Cancelled on dispose so a row that disappears mid-debounce cannot
    // leave a pending timer behind (this broke tests once before).
    _debounce?.cancel();
    super.dispose();
  }

  void _handleTap(VoidCallback? onTap) {
    if (_debounce != null || onTap == null) return;
    onTap();
    _debounce = Timer(_kDebounce, () => _debounce = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final downloadState = widget.downloadState;
    final l10n = widget.l10n;
    final (icon, label, onTap, filled) = switch (downloadState.status) {
      DownloadStatus.queued || DownloadStatus.downloading => (
          Icons.close,
          l10n.fileListButtonCancel,
          widget.onCancel,
          false
        ),
      DownloadStatus.downloaded => (
          Icons.open_in_new,
          l10n.fileListButtonOpen,
          widget.onOpen,
          true,
        ),
      DownloadStatus.failed => (
          Icons.refresh,
          l10n.fileListButtonRetry,
          widget.onRetry,
          false,
        ),
      DownloadStatus.notDownloaded => (
          Icons.download_outlined,
          l10n.fileListButtonDownload,
          widget.onDownload,
          false,
        ),
    };
    final disabled = onTap == null ||
        (downloadState.status == DownloadStatus.failed &&
            !downloadState.isRetryable);

    final button = QCopyTileActionButton(
      icon: icon,
      tooltip: label,
      onPressed: () => _handleTap(onTap),
      color: filled ? theme.colorScheme.onPrimary : theme.colorScheme.primary,
    );

    // QCopyTileActionButton has no filled variant yet — the downloaded rows'
    // primary "Open" chip keeps its accent block via a local wrapper.
    Widget command = Container(
      width: kRowCommandSize,
      height: kRowCommandSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: filled ? theme.colorScheme.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(style.controlRadius),
      ),
      child: button,
    );
    if (disabled) {
      command = IgnorePointer(
        child: Opacity(opacity: QCopyAlpha.border, child: command),
      );
    }

    // Spring entrance for the "Open" command (UI §7.6.7).
    if (downloadState.status == DownloadStatus.downloaded &&
        !widget.reduceMotion) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.9, end: 1.0),
        duration: QCopyMotion.normal,
        curve: QCopyMotion.easeOut,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: command,
      );
    }
    return command;
  }
}

/// Pin / save-as / delete behind one overflow control.
class _OverflowMenu extends StatelessWidget {
  const _OverflowMenu({
    required this.l10n,
    required this.pinned,
    required this.canSaveAs,
    required this.onTogglePin,
    required this.onSaveAs,
    required this.onDelete,
  });

  final AppLocalizations l10n;
  final bool pinned;
  final bool canSaveAs;
  final VoidCallback? onTogglePin;
  final VoidCallback? onSaveAs;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    if (onTogglePin == null && onDelete == null) {
      return const SizedBox(width: kRowCommandSize);
    }
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    return PopupMenuButton<String>(
      tooltip: l10n.fileListMoreActions,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 160),
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(style.menuRadius),
        side: BorderSide(color: theme.dividerColor),
      ),
      onSelected: (value) => switch (value) {
        'pin' => onTogglePin?.call(),
        'save' => onSaveAs?.call(),
        'delete' => onDelete?.call(),
        _ => null,
      },
      itemBuilder: (context) => [
        if (onTogglePin != null)
          PopupMenuItem<String>(
            value: 'pin',
            height: style.menuItemHeight,
            child: _menuRow(
              context,
              pinned ? Icons.push_pin : Icons.push_pin_outlined,
              pinned ? l10n.fileListButtonUnpin : l10n.fileListButtonPin,
              null,
            ),
          ),
        if (canSaveAs && onSaveAs != null)
          PopupMenuItem<String>(
            value: 'save',
            height: style.menuItemHeight,
            child: _menuRow(
              context,
              Icons.save_alt,
              l10n.fileListButtonSaveAs,
              null,
            ),
          ),
        if (onDelete != null)
          PopupMenuItem<String>(
            value: 'delete',
            height: style.menuItemHeight,
            child: _menuRow(
              context,
              Icons.delete_outline,
              l10n.fileListButtonDelete,
              Theme.of(context).colorScheme.error,
            ),
          ),
      ],
      child: const SizedBox(
        width: 28,
        height: kRowCommandSize,
        child: Center(child: Icon(Icons.more_horiz, size: QCopyIconSize.md)),
      ),
    );
  }

  Widget _menuRow(
    BuildContext context,
    IconData icon,
    String label,
    Color? color,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(
          icon,
          size: QCopyIconSize.md,
          color: color ?? scheme.onSurfaceVariant,
        ),
        const SizedBox(width: QCopySpacing.space3),
        Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: color ?? scheme.onSurface,
              ),
        ),
      ],
    );
  }
}

/// Row command icon button: 32px visual inside a 36px hit box, debounced so a
/// double tap cannot start two transfers.
const double kRowCommandSize = 36;

/// Progress riding the row's bottom edge (no second line, no layout shift).
class _RowProgress extends StatelessWidget {
  const _RowProgress({
    required this.progress,
    required this.indeterminate,
    required this.reduceMotion,
  });

  final double progress;
  final bool indeterminate;
  final bool reduceMotion;

  /// The fill is painted directly: a determinate [LinearProgressIndicator]
  /// keeps its internal controller alive, which never settles a frame loop.
  /// The fill is painted directly: a determinate [LinearProgressIndicator]
  /// keeps its internal controller alive, which never settles a frame loop.
  Widget _track(double value, ColorScheme scheme) => ClipRRect(
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(QCopyRadius.md),
        ),
        child: SizedBox(
          height: 3,
          child: ColoredBox(
            color: scheme.primary.withValues(alpha: QCopyAlpha.soft),
            child: FractionallySizedBox(
              widthFactor: value,
              alignment: Alignment.centerLeft,
              child: ColoredBox(color: scheme.primary),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // A queued row shows a flat track rather than an endless indeterminate
    // animation: the wait is short, and a spinner that never settles is noise.
    if (indeterminate) return _track(0, scheme);
    if (reduceMotion) return _track(progress.clamp(0.0, 1.0), scheme);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: progress.clamp(0.0, 1.0)),
      duration: QCopyMotion.fast,
      curve: QCopyMotion.easeOut,
      builder: (context, value, _) => _track(value, scheme),
    );
  }
}
