/// The file page's grid view (方案 B, 2026-11).
///
/// The middle pane's second shape: a thumbnail grid over the SAME rows the
/// table renders. Thumbnails come from the existing preview service
/// ([previewBytesProvider] → `ImagePreviewStore`) — no new dependency, and a
/// clip whose bytes never reached this device degrades to its type block.
///
/// The keyboard needs the column count to move ↑/↓ by a whole row, so the
/// layout maths lives in [fileGridColumnsFor] — the widget and the page's
/// cursor share it instead of re-deriving it and drifting apart.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/theme/qcopy_file_palette.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show previewBytesProvider;
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/files/widgets/file_row_meta.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Grid gutters (also the maths input of [fileGridColumnsFor]).
const double kFileGridPadding = QCopySpacing.space4;
const double kFileGridSpacing = QCopySpacing.space2;

/// How many cards fit across [width] (at least one).
int fileGridColumnsFor(double width) {
  final usable = width - 2 * kFileGridPadding + kFileGridSpacing;
  if (usable <= 0) return 1;
  final columns =
      usable ~/ (QCopyFilePalette.gridCardMaxWidth + kFileGridSpacing);
  return columns < 1 ? 1 : columns;
}

/// The file page's thumbnail grid.
class FileGridView extends ConsumerStatefulWidget {
  /// Constructs the grid.
  const FileGridView({
    required this.items,
    required this.downloadStateFor,
    required this.onTileTap,
    required this.onTileSecondaryTap,
    required this.rowKeyFor,
    this.selectedHash,
    this.controller,
    super.key,
  });

  /// Tiles in display order (same list the table renders).
  final List<RecentItem> items;

  /// Download lifecycle per dedup hash.
  final FileDownloadState Function(String dedupHash) downloadStateFor;

  /// Tile tap → the page selects the row (and opens it on a double tap).
  final ValueChanged<RecentItem> onTileTap;

  /// Right-click → the page opens the shared context menu at the cursor.
  final void Function(RecentItem item, Offset position) onTileSecondaryTap;

  /// Stable key per tile, used by [Scrollable.ensureVisible].
  final GlobalKey Function(String dedupHash) rowKeyFor;

  /// Currently selected (previewed) dedup hash, or null.
  final String? selectedHash;

  /// Page-owned scroll controller (the keyboard's fallback scroll).
  final ScrollController? controller;

  @override
  ConsumerState<FileGridView> createState() => _FileGridViewState();
}

class _FileGridViewState extends ConsumerState<FileGridView> {
  String? _hoveredHash;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;

    return GridView.builder(
      key: const Key('file_grid_tiles'),
      controller: widget.controller,
      padding: const EdgeInsets.all(kFileGridPadding),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: QCopyFilePalette.gridCardMaxWidth,
        mainAxisExtent: QCopyFilePalette.gridCardHeight,
        crossAxisSpacing: kFileGridSpacing,
        mainAxisSpacing: kFileGridSpacing,
      ),
      itemCount: widget.items.length,
      itemBuilder: (context, index) {
        final item = widget.items[index];
        final selected = item.dedupHash == widget.selectedHash;
        final hovered = item.dedupHash == _hoveredHash;
        final download = widget.downloadStateFor(item.dedupHash);
        return MouseRegion(
          onEnter: (_) => setState(() => _hoveredHash = item.dedupHash),
          onExit: (_) => setState(() => _hoveredHash = null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onTileTap(item),
            onSecondaryTapUp: (details) =>
                widget.onTileSecondaryTap(item, details.globalPosition),
            child: Container(
              key: widget.rowKeyFor(item.dedupHash),
              child: _GridCard(
                item: item,
                download: download,
                selected: selected,
                hovered: hovered,
                brightness: brightness,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One card: thumbnail (or type block) + name + size / transfer line.
class _GridCard extends ConsumerWidget {
  const _GridCard({
    required this.item,
    required this.download,
    required this.selected,
    required this.hovered,
    required this.brightness,
  });

  final RecentItem item;
  final FileDownloadState download;
  final bool selected;
  final bool hovered;
  final Brightness brightness;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final visual = fileRowVisual(item, l10n, brightness);

    final isImage = isImageShapedClip(item);
    final bytes = isImage
        ? ref.watch(previewBytesProvider(item.dedupHash)).valueOrNull
        : null;
    final preview = bytes == null || bytes.isEmpty
        ? null
        : Uint8List.fromList(bytes);

    return Container(
      key: Key('file_tile_${item.dedupHash}'),
      decoration: BoxDecoration(
        color: selected
            ? QCopyFilePalette.selectionFill(brightness)
            : hovered
                ? QCopyFilePalette.hoverFill(brightness)
                : scheme.surface,
        borderRadius: BorderRadius.circular(QCopyRadius.md),
        border: Border.all(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Thumbnail area — LIGHT backdrop, never the old black void.
          Expanded(
            child: Container(
              color: QCopyFilePalette.previewSurface(brightness),
              alignment: Alignment.center,
              child: preview != null
                  ? Image.memory(
                      preview,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      gaplessPlayback: true,
                    )
                  : QCopyKindChip(
                      size: QCopyFilePalette.kindBlockSizeLarge,
                      icon: visual.icon,
                      color: visual.color,
                      badge: visual.badge,
                      glyphSize: QCopyIconSize.md,
                      radius: QCopyRadius.sm,
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QCopySpacing.space2,
              QCopySpacing.space2,
              QCopySpacing.space2,
              QCopySpacing.space1,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    fileRowName(item, l10n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: QCopyTypography.monoFontFamily,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (item.pinned)
                  Icon(
                    Icons.star,
                    size: QCopyIconSize.xs,
                    color: QCopyFilePalette.forCategory(
                        brightness, FileCategoryNav.favorite),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QCopySpacing.space2,
              0,
              QCopySpacing.space2,
              QCopySpacing.space2,
            ),
            child: Text(
              switch (download.status) {
                DownloadStatus.downloading =>
                  '${(download.progress * 100).round()}%',
                DownloadStatus.queued => l10n.fileListStatusQueued,
                _ => FileMetadata.fromItem(item).sizeLabel ??
                    fileRelativeTime(item.serverTs, l10n),
              },
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: QCopyTypography.badge,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
