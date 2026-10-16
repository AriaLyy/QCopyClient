/// T-31 list item tile (UI design §3): 64dp row (76dp while downloading)
/// with leading type visual, payload + meta lines, PIN indicator and the
/// lazy-download badge; copy pulse (A3) and A10 staggered entrance.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// One history row.
///
/// Purely presentational: interactions flow through the callbacks; copy
/// pulse and the A10 entrance animation are local visual state.
class AssistantItemTile extends StatefulWidget {
  /// Creates the tile.
  const AssistantItemTile({
    required this.item,
    required this.onCopy,
    required this.onLongPress,
    this.downloadState,
    this.onDownload,
    this.onCancelDownload,
    this.onRetryDownload,
    this.animateEntrance = false,
    this.entranceIndex = 0,
    this.highlighted = false,
    super.key,
  });

  /// The rendered record.
  final RecentItem item;

  /// Whole-row tap (copy for text clips, A3).
  final VoidCallback onCopy;

  /// Whole-row long press (context menu).
  final VoidCallback onLongPress;

  /// Download snapshot when the row is a file, else null.
  final DownloadState? downloadState;

  /// Starts the lazy download (file rows only).
  final VoidCallback? onDownload;

  /// Cancels an in-flight download.
  final VoidCallback? onCancelDownload;

  /// Retries a failed download.
  final VoidCallback? onRetryDownload;

  /// Whether this row animates the A10 staggered entrance.
  final bool animateEntrance;

  /// Position in the entrance stagger (delay = index * 40ms, cap 8).
  final int entranceIndex;

  /// Whether the row holds the notification-tap focus highlight (AC-T34-2:
  /// the page pulses the located row; same visual as the copy pulse, held
  /// for the page's focus window).
  final bool highlighted;

  @override
  State<AssistantItemTile> createState() => _AssistantItemTileState();
}

class _AssistantItemTileState extends State<AssistantItemTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    // A10: one entrance = 200ms (UI design §3 动效).
    duration: const Duration(milliseconds: 200),
  );

  bool _pulse = false;

  @override
  void initState() {
    super.initState();
    if (widget.animateEntrance) {
      // A10 stagger: 40ms interval per row, capped at 8 rows.
      const cap = 8;
      final delay = Duration(
        milliseconds: 40 * widget.entranceIndex.clamp(0, cap),
      );
      Future.delayed(delay, _entrance.forward);
    } else {
      _entrance.value = 1;
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  void _handleCopy() {
    setState(() => _pulse = true);
    widget.onCopy();
    // Pulse window: the highlight fades back after the animation window.
    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _pulse = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final item = widget.item;
    final download = widget.downloadState;
    final downloading =
        download != null && download.status == DownloadStatus.running;
    final isFile = item.type == ClipItemType.fileSmall ||
        item.type == ClipItemType.fileLarge;

    // PRD §5: the whole row reads as ONE coherent screen-reader
    // announcement — payload (or type), source device + time, pin state
    // and the file download state — instead of a component soup of
    // separate text/icon nodes.
    final rowLabel = [
      _label.isEmpty ? _typeLabel(l10n, item) : _label,
      '${item.sourceDevice ?? ''} · ${_formatTs(item.serverTs)}',
      if (item.pinned) l10n.a11yItemPinnedState,
      if (isFile) _fileStateLabel(l10n, download),
    ].join(', ');

    return Semantics(
      container: true,
      button: true,
      label: rowLabel,
      onTap: _handleCopy,
      onLongPress: widget.onLongPress,
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _entrance, curve: Curves.easeOut),
        child: AnimatedContainer(
          key: Key('tile_highlight_${item.dedupHash}'),
          duration: const Duration(milliseconds: 300),
          decoration: BoxDecoration(
            color: (_pulse || widget.highlighted)
                ? theme.colorScheme.secondaryContainer
                : Colors.transparent,
          ),
          child: InkWell(
            onTap: _handleCopy,
            onLongPress: widget.onLongPress,
            child: SizedBox(
              key: Key('tile_${item.dedupHash}'),
              height: downloading
                  ? QCopyCompactDimens.listItemHeightDownloading
                  : QCopyCompactDimens.listItemHeight,
              child: Row(
                children: [
                  SizedBox(width: QCopySpacing.space4),
                  _leading(l10n, theme, item),
                  SizedBox(width: QCopySpacing.space3),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _label.isEmpty ? _typeLabel(l10n, item) : _label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: QCopyTypographyCompact.titleMd,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: QCopySpacing.space1),
                        Text(
                          '${item.sourceDevice ?? ''} · '
                          '${_formatTs(item.serverTs)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: QCopyTypographyCompact.bodySm,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (item.pinned) ...[
                    Icon(Icons.push_pin,
                        size: QCopyTypographyCompact.titleMd,
                        color: theme.colorScheme.primary),
                    SizedBox(width: QCopySpacing.space2),
                  ],
                  if (isFile) _trailing(l10n, theme, download),
                  SizedBox(width: QCopySpacing.space4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _leading(
    AppLocalizations l10n,
    ThemeData theme,
    RecentItem item,
  ) {
    switch (item.type) {
      case ClipItemType.image:
        return Container(
          width: QCopyCompactDimens.thumbSize,
          height: QCopyCompactDimens.thumbSize,
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.all(
              Radius.circular(QCopyRadius.md),
            ),
            color: theme.colorScheme.surfaceContainerHighest,
          ),
          child: Icon(Icons.image_outlined,
              size: QCopyTypographyCompact.displaySm,
              color: theme.brightness == Brightness.light
                  ? QCopyColors.fileTypeImageLight
                  : QCopyColors.fileTypeImageDark),
        );
      case ClipItemType.fileSmall:
      case ClipItemType.fileLarge:
        return Icon(Icons.insert_drive_file_outlined,
            size: QCopyCompactDimens.thumbSize,
            color: theme.colorScheme.onSurfaceVariant);
      case ClipItemType.text:
        return Icon(Icons.notes_outlined,
            size: QCopyCompactDimens.thumbSize,
            color: theme.colorScheme.onSurfaceVariant);
    }
  }

  /// File rows: the download badge / progress / cancel affordance.
  Widget _trailing(
    AppLocalizations l10n,
    ThemeData theme,
    DownloadState? download,
  ) {
    final state = download?.status ?? DownloadStatus.idle;
    switch (state) {
      case DownloadStatus.idle:
        return TextButton(
          onPressed: widget.onDownload,
          child: Text(l10n.itemFileDownload),
        );
      case DownloadStatus.queued:
        return Text(
          l10n.itemFileQueued,
          style: TextStyle(
            fontSize: QCopyTypographyCompact.bodySm,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        );
      case DownloadStatus.running:
        final percent = ((download?.fraction ?? 0) * 100).round();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.itemFileDownloading(percent),
              style: TextStyle(
                fontSize: QCopyTypographyCompact.bodySm,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            IconButton(
              tooltip: l10n.itemFileCancel,
              icon: const Icon(Icons.close),
              onPressed: widget.onCancelDownload,
            ),
          ],
        );
      case DownloadStatus.done:
        return Text(
          l10n.itemFileDone,
          style: TextStyle(
            fontSize: QCopyTypographyCompact.bodySm,
            color: theme.colorScheme.primary,
          ),
        );
      case DownloadStatus.failed:
        return TextButton(
          onPressed: widget.onRetryDownload,
          child: Text(l10n.itemFileFailed),
        );
    }
  }

  /// PRD §5: the file download state spoken for screen readers (file rows).
  String _fileStateLabel(AppLocalizations l10n, DownloadState? download) {
    return switch (download?.status ?? DownloadStatus.idle) {
      DownloadStatus.idle => l10n.itemFileDownload,
      DownloadStatus.queued => l10n.itemFileQueued,
      DownloadStatus.running =>
        l10n.itemFileDownloading(((download?.fraction ?? 0) * 100).round()),
      DownloadStatus.done => l10n.itemFileDone,
      DownloadStatus.failed => l10n.itemFileFailed,
    };
  }

  /// The clip's display text — file payloads are metadata JSON, never raw.
  String get _label => clipDisplayLabel(widget.item);

  String _typeLabel(AppLocalizations l10n, RecentItem item) {
    return switch (item.type) {
      ClipItemType.image => l10n.itemImageLabel,
      ClipItemType.fileSmall || ClipItemType.fileLarge => _label,
      ClipItemType.text => '',
    };
  }

  String _formatTs(int millis) {
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final sameDay = dt.year == now.year && dt.month == now.month &&
        dt.day == now.day;
    String two(int v) => v.toString().padLeft(2, '0');
    final clock = '${two(dt.hour)}:${two(dt.minute)}';
    return sameDay ? clock : '${two(dt.month)}-${two(dt.day)} $clock';
  }
}
