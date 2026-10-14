/// Chat bubble (2026-10 assistant chat redesign): one history item rendered
/// as a conversation message — this device's sends align RIGHT in the
/// primary-container colour, other devices' items align LEFT in
/// surfaceVariant. Tail-side corner radius is smaller (the chat "tail").
///
/// Content by type: text → selectable text; image → thumbnail (the same
/// visual the list tile rendered) + filename caption; file → WeChat-style
/// standalone card (type-coded icon + name/status + download thermometer),
/// identical for both directions — only image-previewing "file" clips stay
/// inside the coloured bubble.
///
/// Interactions keep the pre-redesign semantics: tap copies (text copies
/// for real; image/file surface the honest text-only-clipboard explanation),
/// long-press opens the pin/copy/delete context menu, and the page wraps the
/// bubble in a swipe-to-dismiss row. The selectable text region owns
/// in-text gestures (selection — including horizontal drags, which
/// SelectionArea claims with eager victory on touch), so the tap /
/// long-press / swipe affordances are reachable on the bubble padding, the
/// meta line, file/image content, via right-click on desktop, and through
/// the Semantics node (screen readers activate the same callbacks).
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// One chat message bubble.
///
/// Purely presentational: interactions flow through the callbacks; the copy
/// pulse and the entrance fade are local visual state.
class AssistantChatBubble extends StatefulWidget {
  /// Creates the bubble.
  const AssistantChatBubble({
    required this.item,
    required this.isMine,
    required this.onCopy,
    required this.onLongPress,
    this.downloadState,
    this.onDownload,
    this.onCancelDownload,
    this.onRetryDownload,
    this.onOpen,
    this.previewBytes,
    this.animateEntrance = false,
    this.highlighted = false,
    super.key,
  });

  /// The rendered record.
  final RecentItem item;

  /// Alignment rule: `true` when [RecentItem.sourceDevice] equals THIS
  /// device's id → right-aligned primary-container bubble; `false` →
  /// left-aligned surfaceVariant bubble.
  final bool isMine;

  /// Whole-bubble tap (copy for text clips).
  final VoidCallback onCopy;

  /// Whole-bubble tap on an image / file clip: open it with the system's
  /// default application. Null degrades to [onCopy].
  final VoidCallback? onOpen;

  /// Whole-bubble long press / right-click (context menu).
  final VoidCallback onLongPress;

  /// Download snapshot when the bubble is a file, else null.
  final DownloadState? downloadState;

  /// Starts the lazy download (file bubbles only).
  final VoidCallback? onDownload;

  /// Cancels an in-flight download.
  final VoidCallback? onCancelDownload;

  /// Retries a failed download.
  final VoidCallback? onRetryDownload;

  /// Preview bytes for image clips (thumbnail / inline payload / own send).
  /// When present the bubble renders the real picture instead of the glyph
  /// placeholder; null degrades gracefully.
  final List<int>? previewBytes;

  /// Whether this bubble fades in (a freshly arrived message).
  final bool animateEntrance;

  /// Whether the bubble holds the notification-tap focus highlight
  /// (AC-T34-2: the page pulses the located bubble).
  final bool highlighted;

  @override
  State<AssistantChatBubble> createState() => _AssistantChatBubbleState();
}

class _AssistantChatBubbleState extends State<AssistantChatBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  bool _pulse = false;

  @override
  void initState() {
    super.initState();
    if (widget.animateEntrance) {
      _entrance.forward();
    } else {
      _entrance.value = 1;
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  /// Whole-bubble tap: text copies (with the pulse feedback), image / file
  /// hands the clip to the system viewer (no local feedback to pulse).
  void _handleTap() {
    final onOpen = widget.onOpen;
    if (widget.item.type != ClipItemType.text && onOpen != null) {
      onOpen();
      return;
    }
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
    final scheme = theme.colorScheme;
    final item = widget.item;
    final download = widget.downloadState;
    final isFile = item.type == ClipItemType.fileSmall ||
        item.type == ClipItemType.fileLarge;
    // WeChat-style file card: file messages without an image preview render
    // as a standalone neutral card (icon + name/status + progress), NOT
    // inside the coloured bubble — WeChat keeps both directions' file cards
    // identical, and a brand-tinted box fights the type-coded icon.
    final isFileCard = isFile && !_hasPreview;

    // Bubble colour roles: no hardcoded hex — surfaceContainerHighest for
    // received, primary container for this device's sends.
    final bubbleColor =
        widget.isMine ? scheme.primaryContainer : scheme.surfaceContainerHighest;
    final onBubble =
        widget.isMine ? scheme.onPrimaryContainer : scheme.onSurface;
    final metaColor = widget.isMine
        ? scheme.onPrimaryContainer.withValues(alpha: 0.7)
        : scheme.onSurfaceVariant;

    // Tail-side corner is smaller (chat tail); everything else full radius.
    final tailRadius = QCopyRadius.xs;
    final fullRadius = QCopyRadius.lg;
    final radius = BorderRadius.only(
      topLeft: Radius.circular(widget.isMine ? fullRadius : tailRadius),
      topRight: Radius.circular(widget.isMine ? tailRadius : fullRadius),
      bottomLeft: Radius.circular(fullRadius),
      bottomRight: Radius.circular(fullRadius),
    );

    // PRD §5: the whole bubble reads as ONE coherent screen-reader
    // announcement — payload (or type), the from-device phrase (chat
    // redesign copyability contract), time, pin state and the file
    // download state.
    final rowLabel = [
      if (_label.isEmpty) _typeLabel(l10n, item) else null,
      if (_label.isNotEmpty) _label,
      _sourcePhrase(l10n, item),
      _formatTs(item.serverTs),
      if (item.pinned) l10n.a11yItemPinnedState,
      if (isFile) _fileStateLabel(l10n, download),
    ].whereType<String>().join(', ');

    return Semantics(
      container: true,
      button: true,
      label: rowLabel,
      onTap: _handleTap,
      onLongPress: widget.onLongPress,
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _entrance, curve: Curves.easeOut),
        child: AnimatedContainer(
          key: Key('bubble_highlight_${item.dedupHash}'),
          duration: const Duration(milliseconds: 300),
          decoration: BoxDecoration(
            color: (_pulse || widget.highlighted)
                ? theme.colorScheme.secondaryContainer
                : Colors.transparent,
          ),
          child: Padding(
            // Outer gutter: the side away from the alignment gets more room
            // so the bubble visually hugs its edge.
            padding: EdgeInsets.only(
              left: widget.isMine ? QCopySpacing.space8 : QCopySpacing.space3,
              right: widget.isMine ? QCopySpacing.space3 : QCopySpacing.space8,
              top: QCopySpacing.space1,
              bottom: QCopySpacing.space1,
            ),
            child: Align(
              alignment:
                  widget.isMine ? Alignment.centerRight : Alignment.centerLeft,
              child: InkWell(
                onTap: _handleTap,
                onLongPress: widget.onLongPress,
                onSecondaryTap: widget.onLongPress,
                radius: QCopyRadius.lg * 4,
                borderRadius: radius,
                child: isFileCard
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: widget.isMine
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          Container(
                            key: Key('bubble_${item.dedupHash}'),
                            width: QCopyCompactDimens.bubbleMaxWidth,
                            padding: const EdgeInsets.symmetric(
                              horizontal: QCopySpacing.space3,
                              vertical: QCopySpacing.space3,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surface,
                              borderRadius: const BorderRadius.all(
                                Radius.circular(QCopyRadius.lg),
                              ),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: _buildFileCard(l10n, download),
                          ),
                          SizedBox(height: QCopySpacing.space1),
                          Text(
                            key: Key('bubble_meta_${item.dedupHash}'),
                            _formatTs(item.serverTs),
                            style: TextStyle(
                              fontSize: QCopyTypographyCompact.caption,
                              color: metaColor,
                            ),
                          ),
                        ],
                      )
                    : Container(
                        key: Key('bubble_${item.dedupHash}'),
                        constraints: const BoxConstraints(
                          maxWidth: QCopyCompactDimens.bubbleMaxWidth,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: QCopySpacing.space3,
                          vertical: QCopySpacing.space2,
                        ),
                        decoration: BoxDecoration(
                          color: bubbleColor,
                          borderRadius: radius,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: widget.isMine
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: [
                            _content(l10n, theme, onBubble),
                            SizedBox(height: QCopySpacing.space1),
                            Text(
                              key: Key('bubble_meta_${item.dedupHash}'),
                              // Time only — the raw device id reads as a UUID
                              // blob on the transcript (the sender identity
                              // stays in the screen-reader label instead).
                              _formatTs(item.serverTs),
                              style: TextStyle(
                                fontSize: QCopyTypographyCompact.caption,
                                color: metaColor,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Content body by item type.
  Widget _content(
    AppLocalizations l10n,
    ThemeData theme,
    Color onBubble,
  ) {
    final item = widget.item;
    switch (item.type) {
      case ClipItemType.text:
        return SelectionArea(
          child: Text(
            _label.isEmpty ? _typeLabel(l10n, item) : _label,
            style: TextStyle(
              fontSize: QCopyTypographyCompact.bodyMd,
              color: onBubble,
            ),
          ),
        );
      case ClipItemType.image:
        // Real preview when the bytes landed (thumbnail / inline payload /
        // own send); the glyph box is the honest degradation otherwise.
        if (_hasPreview) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _previewImage(),
              if (_label.isNotEmpty) ...[
                SizedBox(height: QCopySpacing.space1),
                Text(
                  _label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: QCopyTypographyCompact.caption,
                    color: onBubble,
                  ),
                ),
              ],
            ],
          );
        }
        // Same thumbnail visual the list tile rendered (rounded box with the
        // image glyph on surfaceContainerHighest), plus the filename caption.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: QCopyCompactDimens.bubbleImageWidth,
              height: QCopyCompactDimens.bubbleImageHeight,
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.all(
                  Radius.circular(QCopyRadius.md),
                ),
                color: theme.colorScheme.surfaceContainerHighest,
              ),
              child: Icon(Icons.image_outlined,
                  size: QCopyTypographyCompact.displaySm,
                  color: theme.colorScheme.onSurfaceVariant),
            ),
            if (_label.isNotEmpty) ...[
              SizedBox(height: QCopySpacing.space1),
              Text(
                _label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: QCopyTypographyCompact.caption,
                  color: onBubble,
                ),
              ),
            ],
          ],
        );
      case ClipItemType.fileSmall:
      case ClipItemType.fileLarge:
        // Reached only with an image-shaped preview (composer image sends
        // wire as file_small); preview-less files take the standalone
        // WeChat-style card in build() instead of the bubble.
        if (_hasPreview) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _previewImage(),
              if (_label.isNotEmpty) ...[
                SizedBox(height: QCopySpacing.space1),
                Text(
                  _label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: QCopyTypographyCompact.caption,
                    color: onBubble,
                  ),
                ),
              ],
            ],
          );
        }
        return const SizedBox.shrink();
    }
  }

  bool get _hasPreview =>
      widget.previewBytes != null && widget.previewBytes!.isNotEmpty;

  ImageProvider? _previewSourceProvider;
  List<int>? _previewSourceBytes;

  /// The preview image provider, memoised on the BYTES IDENTITY: rebuilding
  /// the provider per frame would re-decode the picture on every list
  /// rebuild (the upload progress ticks rebuild the page).
  ImageProvider? get _previewProvider {
    final bytes = widget.previewBytes;
    if (bytes == null || bytes.isEmpty) return null;
    if (_previewSourceProvider == null || !identical(_previewSourceBytes, bytes)) {
      _previewSourceBytes = bytes;
      _previewSourceProvider = MemoryImage(Uint8List.fromList(bytes));
    }
    return _previewSourceProvider;
  }

  /// The rounded real-image preview.
  Widget _previewImage() {
    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(QCopyRadius.md)),
      child: Image(
        image: _previewProvider!,
        width: QCopyCompactDimens.bubbleImageWidth,
        height: QCopyCompactDimens.bubbleImageHeight,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      ),
    );
  }

  /// WeChat-style file card: [type-coded icon box] [name + status] [control].
  /// The icon hue follows the same type coding as the file list (documents
  /// blue / images violet / archives orange, resolved from the filename
  /// extension — the clip row carries no mime metadata).
  Widget _buildFileCard(AppLocalizations l10n, DownloadState? download) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final item = widget.item;
    final filename =
        _label.isEmpty ? _typeLabel(l10n, item) : _label;
    final (icon, typeColor) = _fileTypeVisual(theme.brightness);
    final status = download?.status ?? DownloadStatus.idle;
    final subtitle = switch (status) {
      DownloadStatus.queued => l10n.itemFileQueued,
      DownloadStatus.running => l10n.itemFileDownloading(
          ((download?.fraction ?? 0) * 100).round()),
      DownloadStatus.done => l10n.itemFileDone,
      // idle/failed speak through the control slot instead.
      _ => null,
    };

    return Row(
      children: [
        Container(
          width: QCopyCompactDimens.thumbSize,
          height: QCopyCompactDimens.thumbSize,
          decoration: BoxDecoration(
            color: typeColor.withValues(alpha: 0.12),
            borderRadius:
                const BorderRadius.all(Radius.circular(QCopyRadius.sm)),
          ),
          child: Icon(icon, size: 24, color: typeColor),
        ),
        const SizedBox(width: QCopySpacing.space3),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                filename,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: QCopyTypographyCompact.bodySm,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: QCopyTypographyCompact.caption,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        _fileControl(l10n, download),
      ],
    );
  }

  /// File-type visual coding by filename extension — mirrors the mime
  /// category coding in the file list tiles.
  (IconData, Color) _fileTypeVisual(Brightness brightness) {
    final name = _label.toLowerCase();
    const imageExt = ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp', '.heic'];
    const archiveExt = ['.zip', '.rar', '.7z', '.tar', '.gz', '.tgz'];
    final isLight = brightness == Brightness.light;
    if (imageExt.any(name.endsWith)) {
      return (
        Icons.image_outlined,
        isLight
            ? QCopyColors.fileTypeImageLight
            : QCopyColors.fileTypeImageDark,
      );
    }
    if (archiveExt.any(name.endsWith)) {
      return (
        Icons.folder_zip_outlined,
        isLight
            ? QCopyColors.fileTypeArchiveLight
            : QCopyColors.fileTypeArchiveDark,
      );
    }
    return (
      Icons.description_outlined,
      isLight
          ? QCopyColors.fileTypeDocumentLight
          : QCopyColors.fileTypeDocumentDark,
    );
  }

  /// Card control slot: download / retry affordances; while running the
  /// WeChat-style vertical thermometer (progress fills bottom-up) + cancel.
  Widget _fileControl(AppLocalizations l10n, DownloadState? download) {
    final scheme = Theme.of(context).colorScheme;
    switch (download?.status ?? DownloadStatus.idle) {
      case DownloadStatus.idle:
        return TextButton(
          onPressed: widget.onDownload,
          child: Text(l10n.itemFileDownload),
        );
      case DownloadStatus.queued:
      case DownloadStatus.done:
        return const SizedBox.shrink();
      case DownloadStatus.running:
        final fraction = (download?.fraction ?? 0).clamp(0.0, 1.0);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 4,
              height: QCopyCompactDimens.thumbSize,
              child: Stack(
                alignment: AlignmentDirectional.bottomCenter,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius:
                          BorderRadius.circular(QCopyRadius.pill),
                    ),
                  ),
                  FractionallySizedBox(
                    heightFactor: fraction,
                    child: Container(
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius:
                            BorderRadius.circular(QCopyRadius.pill),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: l10n.itemFileCancel,
              icon: const Icon(Icons.close, size: 20),
              onPressed: widget.onCancelDownload,
            ),
          ],
        );
      case DownloadStatus.failed:
        return TextButton(
          onPressed: widget.onRetryDownload,
          child: Text(l10n.itemFileFailed),
        );
    }
  }

  /// PRD §5: the from-device phrase — this device's sends vs other
  /// devices' messages — spoken with the copyability contract.
  String _sourcePhrase(AppLocalizations l10n, RecentItem item) {
    final device = item.sourceDevice ?? '';
    return switch (item.type) {
      ClipItemType.text =>
        widget.isMine
            ? l10n.bubbleA11yMineText
            : l10n.bubbleA11yOtherText(device),
      ClipItemType.image =>
        widget.isMine
            ? l10n.bubbleA11yMineImage
            : l10n.bubbleA11yOtherImage(device),
      ClipItemType.fileSmall ||
      ClipItemType.fileLarge =>
        widget.isMine
            ? l10n.bubbleA11yMineFile
            : l10n.bubbleA11yOtherFile(device),
    };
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

  /// The clip's display text. File payloads are metadata JSON, so they never
  /// reach the UI raw — see [clipDisplayLabel].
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
