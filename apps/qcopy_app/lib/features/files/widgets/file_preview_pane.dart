/// File preview / detail pane (方案 B 「专业紧凑列表」, 2026-11).
///
/// A DOCKED column on the right of the file page (桌面 / 平板档; 480px when the
/// list still keeps its minimum width, 240px on a narrow page) — it never
/// covers the list behind a scrim, so the rows stay visible while the user
/// reads one item's facts.
///
/// Content, top to bottom:
///   * header      — filename + 更多 (置顶 / 隔空分享 / 删除) + 关闭
///   * preview     — the text body of a text clip, the picture, or the type
///                   block, on a LIGHT surface: the old pane filled that area
///                   with near-black, which is what made a picture read as a
///                   void. Pictures get an edge chevron on each side to step
///                   through the filtered run (null callback = that end, no
///                   button);
///   * meta rows   — 名称 / 类型 / 大小 / 尺寸（图片且字节已到本地）/ 时间 /
///                   来源设备 / 同步状态;
///   * actions     — 复制 (primary) and 打开 / 另存为.
///
/// The pane never throws on a missing seam: absent preview bytes degrade to
/// the type block and an unreadable picture degrades to no 尺寸 row.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

import 'package:qcopy_app/core/theme/qcopy_file_palette.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show previewBytesProvider;
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/widgets/file_row_meta.dart';
import 'package:qcopy_app/features/files/widgets/file_status_badge.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Action callbacks the preview pane reports to the page.
class FilePreviewActions {
  /// Constructs the action bundle.
  const FilePreviewActions({
    required this.onCopy,
    required this.onOpen,
    required this.onSaveAs,
    required this.onShareNearby,
    required this.onTogglePin,
    required this.onDelete,
  });

  /// 复制 — the pane's primary action (also what Enter does).
  final VoidCallback onCopy;

  /// 打开 — system handler / fullscreen viewer on the cached copy.
  final VoidCallback onOpen;

  /// 另存为 — the system save dialog on the cached copy.
  final VoidCallback onSaveAs;

  /// 隔空分享 — hidden when the host has no share surface.
  final VoidCallback onShareNearby;

  /// 置顶 / 取消置顶.
  final VoidCallback onTogglePin;

  /// 删除.
  final VoidCallback onDelete;
}

/// The preview pane for one file item.
class FilePreviewPane extends ConsumerWidget {
  /// Constructs the pane.
  const FilePreviewPane({
    required this.item,
    required this.downloadState,
    required this.canShareNearby,
    required this.actions,
    required this.onClose,
    this.onShowPrevious,
    this.onShowNext,
    super.key,
  });

  /// The previewed file item.
  final RecentItem item;

  /// The item's download lifecycle snapshot.
  final FileDownloadState downloadState;

  /// Whether the host offers the near-field share surface.
  final bool canShareNearby;

  /// Action callbacks (page-injected).
  final FilePreviewActions actions;

  /// Closes the pane (clears the selection).
  final VoidCallback onClose;

  /// Steps to the previous picture; null hides the left chevron (the page
  /// nulls it on the FIRST picture of the filtered run).
  final VoidCallback? onShowPrevious;

  /// Steps to the next picture; null hides the right chevron (the page nulls
  /// it on the LAST picture of the filtered run).
  final VoidCallback? onShowNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brightness = theme.brightness;
    final meta = FileMetadata.fromItem(item);
    final visual = fileRowVisual(item, l10n, brightness);

    final isImage = isImageShapedClip(item);
    final bytes = isImage
        ? ref.watch(previewBytesProvider(item.dedupHash)).valueOrNull
        : null;
    final preview = stablePreviewBytes(bytes);
    final dimensions = preview == null ? null : imageSizeOf(item.dedupHash, preview);
    // A text clip carries its body in the payload (the 复制 button reads the
    // very same field), so the preview needs no download and no seam.
    final body = item.type == ClipItemType.text ? item.payload : null;
    final text = (body == null || body.isEmpty) ? null : body;

    return Container(
      key: const Key('file_preview_pane'),
      // 液态玻璃 B: the pane rides inside the page's GlassPanel float —
      // no own fill, the glass recipe beneath provides the surface.
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context, l10n, meta.filename),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          // Preview area — light backdrop, centred content.
          Expanded(
            child: _PreviewArea(
              visual: visual,
              bytes: preview,
              text: text,
              onShowPrevious: onShowPrevious,
              onShowNext: onShowNext,
            ),
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          // Meta rows (natural height — the preview above takes the slack).
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QCopySpacing.space3,
              QCopySpacing.space3,
              QCopySpacing.space3,
              QCopySpacing.space2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                  _metaRow(context, l10n.fileColumnName, meta.filename,
                      mono: true),
                  _metaRow(context, l10n.fileColumnType, visual.typeLabel),
                  _metaRow(
                      context, l10n.fileColumnSize, meta.sizeLabel ?? '—'),
                  // 尺寸 only for pictures whose bytes are actually here.
                  if (dimensions != null)
                    _metaRow(
                      context,
                      l10n.filePreviewDimensions,
                      l10n.filePreviewDimensionsValue(
                        dimensions.$1,
                        dimensions.$2,
                      ),
                    ),
                  _metaRow(context, l10n.fileColumnTime,
                      fileRelativeTime(item.serverTs, l10n)),
                  _metaRow(
                    context,
                    l10n.filePreviewSource,
                    (item.sourceDevice ?? '').isEmpty
                        ? '—'
                        : item.sourceDevice!,
                  ),
                  _metaRow(
                    context,
                    l10n.filePreviewSyncStatus,
                    FileStatusBadge.semanticsLabelFor(downloadState, l10n),
                  ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          // Actions: 复制 (primary) + 打开 / 另存为.
          Padding(
            padding: const EdgeInsets.all(QCopySpacing.space3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.icon(
                  key: const Key('file_preview_copy'),
                  onPressed: actions.onCopy,
                  icon: const Icon(Icons.copy_all_outlined,
                      size: QCopyIconSize.sm),
                  label: Text(l10n.filePreviewCopy),
                ),
                const SizedBox(height: QCopySpacing.space2),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('file_preview_open'),
                        onPressed: actions.onOpen,
                        icon: const Icon(Icons.open_in_new,
                            size: QCopyIconSize.sm),
                        label: Text(l10n.fileListButtonOpen),
                      ),
                    ),
                    const SizedBox(width: QCopySpacing.space2),
                    Expanded(
                      child: TextButton.icon(
                        key: const Key('file_preview_download'),
                        onPressed: actions.onSaveAs,
                        icon: const Icon(Icons.download_for_offline_outlined,
                            size: QCopyIconSize.sm),
                        label: Text(l10n.fileListButtonSaveAs),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, AppLocalizations l10n, String name) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space2,
        QCopySpacing.space2,
        QCopySpacing.space1,
        QCopySpacing.space2,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontFamily: QCopyTypography.monoFontFamily,
                fontSize: QCopyTypography.titleSm,
              ),
            ),
          ),
          // Overflow: the secondary command set stays one tap away without
          // crowding the header row.
          PopupMenuButton<String>(
            key: const Key('file_preview_more'),
            tooltip: l10n.fileListMoreActions,
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.more_vert, size: QCopyIconSize.sm),
            color: scheme.surfaceContainerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(QCopyRadius.sm),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                key: const Key('file_preview_pin'),
                value: 'pin',
                height: QCopyDesktopDimens.buttonHeight,
                child: Row(
                  children: [
                    Icon(
                      item.pinned ? Icons.star : Icons.star_border,
                      size: QCopyIconSize.sm,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: QCopySpacing.space2),
                    Expanded(
                      child: Text(
                        item.pinned
                            ? l10n.fileListButtonUnpin
                            : l10n.fileListButtonPin,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              if (canShareNearby)
                PopupMenuItem<String>(
                  key: const Key('file_preview_share'),
                  value: 'share',
                  height: QCopyDesktopDimens.buttonHeight,
                  child: Row(
                    children: [
                      Icon(Icons.ios_share,
                          size: QCopyIconSize.sm,
                          color: scheme.onSurfaceVariant),
                      const SizedBox(width: QCopySpacing.space2),
                      Expanded(
                        child: Text(
                          l10n.itemShareAction,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              PopupMenuItem<String>(
                key: const Key('file_preview_delete'),
                value: 'delete',
                height: QCopyDesktopDimens.buttonHeight,
                child: Row(
                  children: [
                    Icon(Icons.delete_outline,
                        size: QCopyIconSize.sm,
                        color: scheme.error),
                    const SizedBox(width: QCopySpacing.space2),
                    Expanded(
                      child: Text(
                        l10n.itemDeleteAction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: scheme.error),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            onSelected: (value) => switch (value) {
              'pin' => actions.onTogglePin(),
              'share' => actions.onShareNearby(),
              'delete' => actions.onDelete(),
              _ => null,
            },
          ),
          IconButton(
            key: const Key('file_preview_close'),
            tooltip: l10n.fileListButtonClose,
            icon: const Icon(Icons.close, size: QCopyIconSize.sm),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }

  Widget _metaRow(
    BuildContext context,
    String label,
    String value, {
    bool mono = false,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily:
                    mono ? QCopyTypography.monoFontFamily : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The pane's placeholder while nothing is selected.
class FilePreviewEmpty extends StatelessWidget {
  /// Constructs the empty pane.
  const FilePreviewEmpty({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: const Key('file_preview_empty'),
      // 液态玻璃 B: transparent — the float's glass panel is the surface.
      color: Colors.transparent,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(QCopySpacing.space4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.preview_outlined,
                size: QCopyIconSize.xl,
                color: scheme.onSurfaceVariant
                    .withValues(alpha: QCopyAlpha.accentDim),
              ),
              const SizedBox(height: QCopySpacing.space3),
              Text(
                l10n.filePreviewEmptyTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: QCopySpacing.space1),
              Text(
                l10n.filePreviewEmptyBody,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The preview visual: the text body / the picture on the pane's LIGHT
/// surface, otherwise the big type-coloured block.
///
/// A picture with neighbours gets an edge chevron on each side (2026-11
/// request: step through the pictures without leaving the pane). Which
/// callbacks arrive is the page's decision — it nulls the left one on the
/// FIRST picture and the right one on the LAST, so an end of the run simply
/// has no button rather than a dead one.
class _PreviewArea extends StatelessWidget {
  const _PreviewArea({
    required this.visual,
    required this.bytes,
    required this.text,
    required this.onShowPrevious,
    required this.onShowNext,
  });

  final FileRowVisual visual;
  final Uint8List? bytes;

  /// A text clip's body (2026-11 request: read it in the pane instead of an
  /// icon); null for every other clip shape.
  final String? text;

  final VoidCallback? onShowPrevious;
  final VoidCallback? onShowNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final brightness = theme.brightness;

    return Container(
      color: QCopyFilePalette.previewSurface(brightness),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(QCopySpacing.space5),
            child: text != null
                ? _TextPreview(key: const Key('file_preview_text'), body: text!)
                : Center(
                    child: bytes != null
                        ? ClipRRect(
                            borderRadius:
                                BorderRadius.circular(QCopyRadius.md),
                            child: Image.memory(
                              bytes!,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              errorBuilder: (context, error, stack) => Icon(
                                Icons.broken_image_outlined,
                                size: QCopyIconSize.xl,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        : QCopyKindChip(
                            size: QCopyFilePalette.kindBlockSizeLarge,
                            icon: visual.icon,
                            color: visual.color,
                            badge: visual.badge,
                            glyphSize: QCopyIconSize.lg,
                            radius: QCopyRadius.md,
                          ),
                  ),
          ),
          if (onShowPrevious != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(left: QCopySpacing.space2),
                child: _PagerButton(
                  key: const Key('file_preview_prev'),
                  icon: Icons.chevron_left,
                  tooltip: l10n.imageViewerPrevious,
                  onTap: onShowPrevious!,
                ),
              ),
            ),
          if (onShowNext != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.only(right: QCopySpacing.space2),
                child: _PagerButton(
                  key: const Key('file_preview_next'),
                  icon: Icons.chevron_right,
                  tooltip: l10n.imageViewerNext,
                  onTap: onShowNext!,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The text-clip body: scrollable and selectable, top-aligned (centring a
/// long body would hide where it starts).
class _TextPreview extends StatelessWidget {
  const _TextPreview({required this.body, super.key});

  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      child: SelectableText(
        body,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurface,
          height: 1.5,
        ),
      ),
    );
  }
}

/// One picture-paging chevron floating on the preview surface.
class _PagerButton extends StatelessWidget {
  const _PagerButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, size: QCopyIconSize.lg),
      style: IconButton.styleFrom(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Picture dimensions
// ---------------------------------------------------------------------------

/// Decode ceiling: a picture bigger than this is not decoded just to read
/// two integers (the preview store caps at 8 MB).
const int kFilePreviewMaxDecodeBytes = 2 * 1024 * 1024;

/// Memo of decoded picture sizes, keyed by dedup hash (cap 64 entries).
final Map<String, (int, int)> _imageSizeMemo = <String, (int, int)>{};

/// Pixel size of [bytes], or null when they are unreadable / oversized.
///
/// Memoized by [key] (the dedup hash) so a pane rebuild — every selection
/// change and every download-progress tick — never re-decodes the picture.
(int, int)? imageSizeOf(String key, Uint8List bytes) {
  final cached = _imageSizeMemo[key];
  if (cached != null) return cached;
  if (bytes.length > kFilePreviewMaxDecodeBytes) return null;
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final size = (decoded.width, decoded.height);
    _imageSizeMemo
      ..remove(key)
      ..[key] = size;
    while (_imageSizeMemo.length > 64) {
      _imageSizeMemo.remove(_imageSizeMemo.keys.first);
    }
    return size;
  } on Object {
    // A malformed preview degrades to no 尺寸 row — never to a broken pane.
    return null;
  }
}
