/// Summary card (P0-4 / AC11, 2026-10 scheme E).
///
/// One card of the Ctrl+K panel's horizontal card flow: type colour band +
/// content preview (text ≤ 5 lines / image thumbnail with byte size / file
/// big icon with size and transfer status) + the bottom source-terminal and
/// time line. Cards stretch to the panel body height; [selected] draws the
/// accent border for the ←/→ keyboard selection.
library;


import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/files/widgets/file_row_meta.dart'
    show FileRowVisual, fileRowVisual;
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show bubblePreviewProvider, downloadStatesProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_favorite_mark.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// One summary card.
class SummaryCard extends ConsumerWidget {
  /// Constructs the card.
  const SummaryCard({
    required this.item,
    required this.selected,
    this.onTap,
    this.onSecondaryTap,
    super.key,
  });

  /// The clip this card renders.
  final RecentItem item;

  /// Whether the ←/→ cursor (or a pointer) selected this card.
  final bool selected;

  /// Card tap → paste flow (the page runs selectAndCopy).
  final VoidCallback? onTap;

  /// Right-click → shared context menu.
  final void Function(Offset position)? onSecondaryTap;

  /// The card width in the horizontal flow.
  static const double cardWidth = 216;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = QCopyStyleProfile.of(context);

    final meta = FileMetadata.fromItem(item);
    final isFile = item.type == ClipItemType.fileSmall ||
        item.type == ClipItemType.fileLarge;
    final visual = fileRowVisual(item, l10n, theme.brightness);

    return SizedBox(
      width: SummaryCard.cardWidth,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: QCopySpacing.space1,
          vertical: QCopySpacing.space2,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onSecondaryTapUp: (details) =>
              onSecondaryTap?.call(details.globalPosition),
          child: AnimatedContainer(
            key: Key('summary_card_${item.dedupHash}'),
            duration: QCopyMotion.fast,
            decoration: BoxDecoration(
              // 液态玻璃 B: unselected cards are the glass card wash on the
              // panel; selection keeps the accent contract.
              color: selected
                  ? (theme.brightness == Brightness.light
                      ? QCopyColors.accentSoftLight
                      : QCopyColors.accentSoftDark)
                  : (theme.brightness == Brightness.light
                      ? QCopyGlassColors.cardLight
                      : QCopyGlassColors.cardDark),
              borderRadius: BorderRadius.circular(style.cardRadius),
              border: Border.all(
                color: selected
                    ? scheme.primary
                    : (theme.brightness == Brightness.light
                        ? QCopyGlassColors.hairLight
                        : QCopyGlassColors.hairDark),
                width: selected ? 1.5 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Paste-style header: a tinted band naming the clip type.
                _TypeBand(visual: visual),                // Content preview.
                Expanded(
                  child:
                      _Preview(item: item, meta: meta, isFile: isFile),
                ),
                // Bottom line: source terminal + time.
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: QCopySpacing.space2,
                    vertical: QCopySpacing.space1,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            (item.sourceDevice?.isEmpty ?? true)
                                ? '—'
                                : _shortDevice(item.sourceDevice!),
                            _formatTime(item.serverTs),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (item.pinned)
                        Icon(Icons.star,
                            size: 12, color: kFavoriteOrange),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The card's type band: a tinted strip naming the clip type, with the type
/// glyph (or the extension badge of an unclassified file) at the trailing
/// edge.
///
/// The fill is the type colour at [QCopyAlpha.soft] with the type colour as
/// the ink — Paste's pastel header. A saturated fill with white ink would
/// fail contrast in dark mode, where the kind colours ARE the light variants.
class _TypeBand extends StatelessWidget {
  const _TypeBand({required this.visual});

  final FileRowVisual visual;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 26,
      color: visual.color.withValues(alpha: QCopyAlpha.soft),
      padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              visual.typeLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: visual.color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (visual.badge.isNotEmpty)
            Text(
              visual.badge.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: visual.color,
                fontWeight: FontWeight.w700,
              ),
            )
          else
            Icon(visual.icon, size: QCopyIconSize.sm, color: visual.color),
        ],
      ),
    );
  }
}

/// The card's content area, per type.
class _Preview extends ConsumerWidget {
  const _Preview({
    required this.item,
    required this.meta,
    required this.isFile,
  });

  final RecentItem item;
  final FileMetadata meta;
  final bool isFile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return switch (item.type) {
      // 文本 ≤ 5 行 (AC11); height-elastic so a short panel never overflows.
      ClipItemType.text => Padding(
          padding: const EdgeInsets.all(QCopySpacing.space2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  item.payload ?? '',
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurface),
                ),
              ),
            ],
          ),
        ),
      // 图片缩略图（带字节大小）.
      ClipItemType.image => _ImagePreview(
          item: item,
          sizeLabel: _byteSizeLabel(ref, item),
        ),
      // An image-shaped FILE reads as a picture (Paste's rule): the thumbnail
      // fills the card with its name overlaid, and the file card is the
      // fallback while its bytes are not local.
      ClipItemType.fileSmall || ClipItemType.fileLarge => isImageShapedClip(item)
          ? _ImagePreview(
              item: item,
              sizeLabel: meta.sizeLabel ?? _byteSizeLabel(ref, item),
              filename: meta.filename,
            )
          : _FilePreview(
              meta: meta,
              sizeLabel: meta.sizeLabel ?? l10n.historyFileNotDownloaded,
              statusLabel: _fileStatusLabel(ref, l10n),
            ),
    };
  }

  String _byteSizeLabel(WidgetRef ref, RecentItem item) {
    final preview = ref.watch(bubblePreviewProvider(item)).valueOrNull;
    if (preview == null || preview.isEmpty) return '—';
    return _humanBytes(preview.length);
  }

  String? _fileStatusLabel(WidgetRef ref, AppLocalizations l10n) {
    if (!isFile) return null;
    final state = ref.watch(downloadStatesProvider).value?[item.dedupHash];
    return switch (state?.status ?? DownloadStatus.idle) {
      DownloadStatus.idle => null,
      DownloadStatus.queued => l10n.itemFileQueued,
      DownloadStatus.running => l10n.itemFileDownloading(
          ((state?.fraction ?? 0) * 100).round(),
        ),
      DownloadStatus.done => l10n.itemFileDone,
      DownloadStatus.failed => l10n.itemFileFailed,
    };
  }
}

/// Image thumbnail: real bytes when they resolve, the grey placeholder
/// otherwise, with the byte size caption. [filename] (an image-shaped file
/// clip) rides the bottom edge over a scrim, Paste-style.
class _ImagePreview extends StatelessWidget {
  const _ImagePreview({
    required this.item,
    required this.sizeLabel,
    this.filename,
  });

  final RecentItem item;
  final String sizeLabel;
  final String? filename;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Consumer(
      builder: (context, ref, _) {
        final bytes =
            ref.watch(bubblePreviewProvider(item)).valueOrNull;
        final image = stablePreviewBytes(bytes);
        // Decode at CARD size, not source size (2026-10-31 Windows crash):
        // an uncached Image.memory rasterises every photo at full resolution
        // — a strip of 200 phone pictures OOMs the process right after
        // history.load. cacheWidth bounds the decode to the 216 dp card
        // (× device pixel ratio, covered: BoxFit.cover only ever shows the
        // card-sized window).
        final cacheWidth = image == null
            ? null
            : (SummaryCard.cardWidth *
                    MediaQuery.devicePixelRatioOf(context))
                .round();
        return Stack(
          fit: StackFit.expand,
          children: [
            if (image != null)
              Image.memory(image,
                  fit: BoxFit.cover, cacheWidth: cacheWidth)
            else
              Center(
                child: Icon(
                  Icons.image_outlined,
                  size: 40,
                  color: QCopyColors.fileTypeImageLight,
                ),
              ),
            if (filename != null)
              Align(
                alignment: AlignmentDirectional.bottomStart,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(
                      QCopySpacing.space2, QCopySpacing.space3, QCopySpacing.space2,
                      QCopySpacing.space1),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        scheme.inverseSurface.withValues(alpha: 0.72),
                      ],
                    ),
                  ),
                  child: Text(
                    filename!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onInverseSurface,
                      fontFamily: QCopyTypography.monoFontFamily,
                    ),
                  ),
                ),
              ),
            PositionedDirectional(
              end: QCopySpacing.space1,
              bottom: QCopySpacing.space1,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: QCopySpacing.space1,
                  vertical: 1,
                ),
                decoration: BoxDecoration(
                  color: scheme.inverseSurface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(QCopyRadius.xs),
                ),
                child: Text(
                  sizeLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onInverseSurface,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// File preview: the big type-coloured glyph + filename + size + status.
class _FilePreview extends StatelessWidget {
  const _FilePreview({
    required this.meta,
    required this.sizeLabel,
    required this.statusLabel,
  });

  final FileMetadata meta;
  final String sizeLabel;
  final String? statusLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(QCopySpacing.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // All children are flexible: the card fills the panel height
          // (AC11) and never overflows when a section slice runs short (the
          // icon just paints smaller than its slot in that degenerate case).
          Flexible(
            flex: 5,
            child: Icon(
              switch (meta.kind) {
                FileClipKind.document => Icons.description_outlined,
                FileClipKind.image => Icons.image_outlined,
                FileClipKind.archive => Icons.folder_zip_outlined,
                FileClipKind.other => Icons.insert_drive_file_outlined,
              },
              size: 40,
              color: QCopyColors.fileKind(theme.brightness, meta.kind),
            ),
          ),
          const SizedBox(height: QCopySpacing.space2),
          Flexible(
            flex: 6,
            child: Text(
              meta.filename,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: QCopyTypography.monoFontFamily,
                color: scheme.onSurface,
              ),
            ),
          ),
          Flexible(
            flex: 2,
            child: Text(
              [
                sizeLabel,
                if (statusLabel != null) statusLabel,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

/// Coarse clock (cards are compact: MM-DD HH:MM for anything not today).
String _formatTime(int millis) {
  final dt = DateTime.fromMillisecondsSinceEpoch(millis);
  final now = DateTime.now();
  final sameDay =
      dt.year == now.year && dt.month == now.month && dt.day == now.day;
  String two(int v) => v.toString().padLeft(2, '0');
  final clock = '${two(dt.hour)}:${two(dt.minute)}';
  return sameDay ? clock : '${two(dt.month)}-${two(dt.day)} $clock';
}

String _humanBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _shortDevice(String device) {
  final cleaned = device.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  if (cleaned.length <= 8) return device;
  return device.substring(0, 8);
}
