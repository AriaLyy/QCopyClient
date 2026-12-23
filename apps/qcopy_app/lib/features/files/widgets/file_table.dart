/// File table (方案 B 「专业紧凑列表」, 2026-11).
///
/// The middle pane's list shape: a self-drawn four-column table
/// 名称 / 类型 / 大小 / 时间 with hairline row dividers, a hover wash, the
/// 2px leading selection bar on a light-blue fill, the 22px rounded type
/// block and the 收藏 marker beside the name. `DataTable` is deliberately
/// not used — the hover-wash + selection-bar visuals come straight from
/// [QCopyFilePalette].
///
/// The 类型 column is a WIDTH-dependent optional: below
/// [QCopyFilePalette.typeColumnBreakpoint] the page drops it (the name needs
/// the room more than a redundant label — the type block already carries the
/// hue). The column SET lives in [FileTableColumn]; which of them render is
/// the caller's [columns].
///
/// The compact band never renders the table (the legacy list stays — phone
/// zero-regression, AC5).
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/theme/qcopy_file_palette.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/files/widgets/file_row_meta.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// One table column — 方案 B's four, in render order.
enum FileTableColumn { name, type, size, time }

/// Hard width of a non-flexing column (null = the column flexes).
double? fileTableColumnWidth(FileTableColumn column) => switch (column) {
      FileTableColumn.name => null,
      FileTableColumn.type => 72.0,
      FileTableColumn.size => 110.0,
      FileTableColumn.time => 110.0,
    };

/// The columns rendered at [listWidth] — 类型 drops on a narrow pane.
List<FileTableColumn> fileTableColumnsFor(double listWidth) =>
    listWidth >= QCopyFilePalette.typeColumnBreakpoint
        ? FileTableColumn.values
        : const [
            FileTableColumn.name,
            FileTableColumn.size,
            FileTableColumn.time,
          ];

/// The file table.
class FileTable extends StatefulWidget {
  /// Constructs the table.
  const FileTable({
    required this.items,
    required this.downloadStateFor,
    required this.isSensitive,
    required this.onRowTap,
    required this.onRowSecondaryTap,
    required this.rowKeyFor,
    this.selectedHash,
    this.columns = FileTableColumn.values,
    this.controller,
    super.key,
  });

  /// Rows in display order.
  final List<RecentItem> items;

  /// Download lifecycle per dedup hash (page-owned notifier state).
  final FileDownloadState Function(String dedupHash) downloadStateFor;

  /// Sensitive-content predicate (settings-page rules); rows whose item
  /// matches carry the 「敏感 · 不上传」 marker. No rule engine ships in the
  /// client yet, so the page passes a constant false until one lands.
  final bool Function(RecentItem item) isSensitive;

  /// Row tap → the page selects the row (and opens it on a double tap).
  final ValueChanged<RecentItem> onRowTap;

  /// Right-click → the page opens the shared context menu at the cursor.
  final void Function(RecentItem item, Offset position) onRowSecondaryTap;

  /// Stable key per row, used by [Scrollable.ensureVisible] when the
  /// keyboard moves the selection (the page owns the key map).
  final GlobalKey Function(String dedupHash) rowKeyFor;

  /// Currently selected (previewed) dedup hash, or null.
  final String? selectedHash;

  /// Columns to render, in order (defaults to the full set).
  final List<FileTableColumn> columns;

  /// Page-owned scroll controller — the keyboard's fallback scroll and the
  /// notification jump-to drive it when a row is not built yet.
  final ScrollController? controller;

  @override
  State<FileTable> createState() => _FileTableState();
}

class _FileTableState extends State<FileTable> {
  String? _hoveredHash;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    // 液态玻璃 B: hairlines and row washes come from the glass tokens —
    // the table sits directly on the sheet, not on a Material surface.
    final hair = brightness == Brightness.light
        ? QCopyGlassColors.hair2Light
        : QCopyGlassColors.hair2Dark;
    final hoverFill = brightness == Brightness.light
        ? QCopyGlassColors.hoverLight
        : QCopyGlassColors.hoverDark;
    final selectedFill = brightness == Brightness.light
        ? QCopyGlassColors.washLight
        : QCopyGlassColors.dropletDark;
    final columns = widget.columns;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header row — 34px tall (方案 B's compact header).
        Container(
          constraints:
              const BoxConstraints(minHeight: QCopyFilePalette.headerHeight),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space4),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: hair)),
          ),
          child: Row(
            children: [
              for (final column in columns)
                _cell(
                  column,
                  _headerLabel(l10n, column),
                  brightness: brightness,
                  header: true,
                ),
            ],
          ),
        ),
        // Rows.
        Expanded(
          child: ListView.builder(
            key: const Key('file_table_rows'),
            controller: widget.controller,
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
                  onTap: () => widget.onRowTap(item),
                  onSecondaryTapUp: (details) =>
                      widget.onRowSecondaryTap(item, details.globalPosition),
                  child: Container(
                    key: widget.rowKeyFor(item.dedupHash),
                    child: Container(
                      key: Key('file_row_${item.dedupHash}'),
                      // 40px tall (方案 B's compact row).
                      constraints: const BoxConstraints(
                        minHeight: QCopyFilePalette.rowHeight,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? selectedFill
                            : hovered
                                ? hoverFill
                                : Colors.transparent,
                        border: Border(
                          bottom: BorderSide(color: hair),
                        ),
                      ),
                      child: Row(
                        children: [
                          // 2px leading selection bar (方案 B).
                          SizedBox(
                            width: selected
                                ? QCopyFilePalette.selectionBarWidth
                                : 0,
                            child: Container(color: scheme.primary),
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                for (final column in columns)
                                  _cell(
                                    column,
                                    _cellLabel(l10n, column, item, download),
                                    brightness: brightness,
                                    visual: column == FileTableColumn.name
                                        ? fileRowVisual(item, l10n, brightness)
                                        : null,
                                    block:
                                        column == FileTableColumn.name,
                                    mono: column == FileTableColumn.name ||
                                        column == FileTableColumn.size,
                                    trailing:
                                        column == FileTableColumn.name
                                            ? _NameMarkers(
                                                pinned: item.pinned,
                                                sensitive:
                                                    widget.isSensitive(item),
                                              )
                                            : null,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _cell(
    FileTableColumn column,
    String text, {
    required Brightness brightness,
    bool header = false,
    FileRowVisual? visual,
    bool block = false,
    bool mono = false,
    Widget? trailing,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = fileTableColumnWidth(column);
    final textStyle = (header
            ? theme.textTheme.labelSmall
            : theme.textTheme.bodySmall)
        ?.copyWith(
      fontFamily: mono ? QCopyTypography.monoFontFamily : null,
      color: header
          ? scheme.onSurfaceVariant
          : (column == FileTableColumn.size || column == FileTableColumn.time
              ? scheme.onSurfaceVariant
              : scheme.onSurface),
    );
    // Fixed columns are a plain, right-aligned single-line Text with a hard
    // width. Never route a fixed cell through an inner Row+Expanded — an
    // Expanded(flex: 0) hands the Text degenerate (≈0-width) constraints and
    // the label wraps one character per line (the reported "vertical" size
    // column overflow).
    if (width != null) {
      return SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: textStyle,
          ),
        ),
      );
    }
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
        child: Row(
          children: [
            if (block && visual != null) ...[
              // 方案 B: the 22px rounded type block is the row's leading
              // signal — tinted with the type hue, carrying its glyph (or the
              // uppercase extension for unclassified kinds).
              QCopyKindChip(
                size: QCopyFilePalette.kindBlockSize,
                icon: visual.icon,
                color: visual.color,
                badge: visual.badge,
                glyphSize: QCopyFilePalette.kindGlyphSize,
                radius: QCopyFilePalette.kindBlockRadius,
              ),
              SizedBox(width: QCopyShellDimens.fileKindChipGap),
            ],
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: textStyle,
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: QCopySpacing.space1),
              trailing,
            ],
          ],
        ),
      ),
    );
  }

  String _headerLabel(AppLocalizations l10n, FileTableColumn column) =>
      switch (column) {
        FileTableColumn.name => l10n.fileColumnName,
        FileTableColumn.type => l10n.fileColumnType,
        FileTableColumn.size => l10n.fileColumnSize,
        FileTableColumn.time => l10n.fileColumnTime,
      };

  String _cellLabel(
    AppLocalizations l10n,
    FileTableColumn column,
    RecentItem item,
    FileDownloadState download,
  ) =>
      switch (column) {
        FileTableColumn.name => fileRowName(item, l10n),
        FileTableColumn.type => fileRowVisual(
            item,
            l10n,
            Theme.of(context).brightness,
          ).typeLabel,
        // A live transfer is the row's most urgent number, so it borrows the
        // size cell instead of adding a fifth column.
        FileTableColumn.size => switch (download.status) {
            DownloadStatus.downloading =>
              '${(download.progress * 100).round()}%',
            DownloadStatus.queued => l10n.fileListStatusQueued,
            _ => FileMetadata.fromItem(item).sizeLabel ?? '—',
          },
        FileTableColumn.time => fileRelativeTime(item.serverTs, l10n),
      };
}

/// 收藏 / sensitive markers rendered beside the name cell content.
class _NameMarkers extends StatelessWidget {
  const _NameMarkers({required this.pinned, required this.sensitive});

  final bool pinned;
  final bool sensitive;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pinned)
          Tooltip(
            message: l10n.fileNavFavorite,
            child: Icon(
              Icons.star,
              size: QCopyIconSize.xs,
              color: QCopyFilePalette.forCategory(
                theme.brightness,
                FileCategoryNav.favorite,
              ),
            ),
          ),
        if (pinned && sensitive) const SizedBox(width: QCopySpacing.space1),
        if (sensitive)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space1,
              vertical: 1,
            ),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(QCopyRadius.xs),
            ),
            child: Text(
              l10n.sensitiveMarker,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: QCopyTypography.badge,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
