/// One shared row for "a line of clipboard record" (2026-10 consolidation).
///
/// The history popup, the file window and the chat each used to hand-write
/// their own row widget; they now all render through THIS widget: one
/// implementation of the content cells, two layouts.
///
/// Each surface maps its own state into a [QCopyItemRowData] (a pure
/// presentation snapshot — the two download models, kernel `DownloadState`
/// and `FileDownloadState`, are deliberately unknown here; the pages turn
/// them into [QCopyItemStatus] + actions) and receives commands back through
/// the single [QCopyItemRow.onAction] port.
///
/// Layouts:
///   * [QCopyItemRowLayout.list] — history/file rows: `qcopyTileDecoration`
///     selection + hover, `minHeight` from the style profile, hover-revealed
///     inline actions with a reserved slot, an optional overflow menu and a
///     3px progress bar riding the row's bottom edge.
///   * [QCopyItemRowLayout.bubble] — chat: [QCopyItemDirection.mine] aligns
///     right on the brand container, other aligns left on
///     `surfaceContainerHigh`; the tail-side corner is smaller. Files without
///     a preview render as the WeChat-style standalone card, identical for
///     both directions.
///
/// Everything visual comes from [QCopyStyleProfile] and the UI tokens; the
/// stable test handles (`bubble_<hash>` / `bubble_meta_<hash>` /
/// `bubble_highlight_<hash>` / `file-action-<hash>`) are derived from
/// [QCopyItemRow.keySeed].
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_favorite_mark.dart';
import 'package:qcopy_app/domain/usecases/file_clip_kind.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart'
    show kClipBubbleMaxLines;
import 'package:qcopy_app/domain/usecases/text_clip_kind.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Which chat side a bubble row belongs to.
enum QCopyItemDirection { mine, other }

/// The two layouts one implementation serves.
enum QCopyItemRowLayout { list, bubble }

/// Commands a row can surface, funneled back through [QCopyItemRow.onAction].
enum QCopyItemAction {
  copy,
  open,
  download,
  cancel,
  retry,
  pin,
  unpin,
  delete,
  saveAs,
}

/// Normalized transfer lifecycle for the row's file cell: copy + icon + tone
/// + 0..1 progress. The pages map their own download model onto this, so the
/// row never learns about `DownloadState` or `FileDownloadState`.
class QCopyItemStatus {
  /// Creates a status snapshot.
  const QCopyItemStatus({
    required this.label,
    required this.icon,
    this.tone = QCopyTone.neutral,
    this.progress,
  });

  /// Status line copy (`Queued` / `Downloading 47%` / failure reason).
  final String label;

  /// Status glyph (rendered with the status line in the bubble file card).
  final IconData icon;

  /// Accent tone driving the status colour.
  final QCopyTone tone;

  /// 0..1 completion; null = no progress bar, 0 = flat track (queued).
  final double? progress;
}

/// The normalized record one row renders.
class QCopyItemRowData {
  /// Creates the row data.
  const QCopyItemRowData({
    required this.type,
    required this.primary,
    required this.secondary,
    this.primaryMono = false,
    this.kind = FileClipKind.other,
    this.imagePreview,
    this.imageLabel,
    this.status,
    this.pinned = false,
    this.actions = const {},
    this.primaryAction,
    this.primaryActionEnabled = true,
    this.opensTextViewer = false,
    this.menuActions = const {},
    this.trailingLabel,
  });

  /// What the record IS (drives the leading cell and the bubble tap route).
  final ClipItemType type;

  /// File name / text preview (single line, ellipsized).
  final String primary;

  /// Meta line (time · source · state — the surface decides the content).
  final String secondary;

  /// Renders [primary] in the monospace family (filenames / addresses).
  final bool primaryMono;

  /// File category colour ([QCopyColors.fileKind]).
  final FileClipKind kind;

  /// Image preview bytes — a real picture when present, the grey
  /// icon-placeholder otherwise.
  final Uint8List? imagePreview;

  /// Caption under a bubble image (filename of an image clip).
  final String? imageLabel;

  /// Download / send lifecycle, when the record has one.
  final QCopyItemStatus? status;

  /// Whether the record is pinned (pin marker + always-visible actions).
  final bool pinned;

  /// Inline hover-revealed actions (pin / unpin / delete on the history rows).
  final Set<QCopyItemAction> actions;

  /// The single state-driven command (download / cancel / open / retry):
  /// the list layout's inline command button, the bubble file card's control.
  final QCopyItemAction? primaryAction;

  /// Whether the primary TEXT content exceeds the bubble cap and tapping
  /// should open the scrollable 全文 viewer instead of copying (the page
  /// decides — it knows the untruncated payload; the row renders the capped
  /// string only).
  final bool opensTextViewer;

  /// Whether [primaryAction] is enabled (a non-retryable failure renders it
  /// faded out instead of omitting it).
  final bool primaryActionEnabled;

  /// Commands folded into the list layout's overflow menu
  /// (pin / save-as / delete on the file rows).
  final Set<QCopyItemAction> menuActions;

  /// Right-aligned monospaced trailing column on the list layout
  /// (file size / download percent); null omits the column.
  final String? trailingLabel;

  /// Whether real preview bytes are available.
  bool get hasPreview => imagePreview != null && imagePreview!.isNotEmpty;
}

/// One row of clipboard record — the single implementation behind the chat
/// transcript, the history popup and the file window.
class QCopyItemRow extends StatefulWidget {
  /// Creates the row.
  const QCopyItemRow({
    super.key,
    required this.data,
    this.layout = QCopyItemRowLayout.list,
    this.direction = QCopyItemDirection.other,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.onAction,
    this.onOpenText,
    this.semanticLabel,
    this.keySeed,
    this.animateEntrance = false,
    this.highlighted = false,
  });

  /// The record to render.
  final QCopyItemRowData data;

  /// List (history / files) or chat bubble layout.
  final QCopyItemRowLayout layout;

  /// Chat side; only meaningful for the bubble layout.
  final QCopyItemDirection direction;

  /// Whether this row is the keyboard-selected / jump-target row.
  final bool selected;

  /// Whole-row tap. On the bubble layout this is the route for image / file
  /// taps (text taps route to [QCopyItemAction.copy] through [onAction] with
  /// the copy pulse).
  final VoidCallback? onTap;

  /// Long-press / right-click on the bubble (the context menu). The offset
  /// is the GLOBAL pointer position — the desktop menu anchors at the
  /// cursor (AC17); touch hosts ignore it (bottom sheet).
  final ValueChanged<Offset>? onLongPress;

  /// The single command port every button on the row reports through.
  final ValueChanged<QCopyItemAction>? onAction;

  /// 全文查看器入口: a TEXT bubble whose payload exceeds the bubble cap
  /// ([QCopyItemRowData.opensTextViewer]) routes its tap HERE instead of the
  /// copy pulse — 长文本在滚动弹窗里看, 复制入口在弹窗与右键菜单里
  /// (2026-11-28 长文本卡死报告的交互定稿).
  final VoidCallback? onOpenText;

  /// Screen-reader label. Defaults to `primary, secondary[, Pinned]`; the
  /// surfaces usually compose the fuller announcement themselves.
  final String? semanticLabel;

  /// Stable per-record handle the test keys derive from: the bubble layout
  /// renders `bubble_<seed>` / `bubble_meta_<seed>` / `bubble_highlight_<seed>`,
  /// the list layout's primary command renders `file-action-<seed>`.
  final String? keySeed;

  /// Whether a fresh bubble fades in (the primed stream never re-animates).
  final bool animateEntrance;

  /// Whether the bubble holds the notification-tap focus pulse.
  final bool highlighted;

  @override
  State<QCopyItemRow> createState() => _QCopyItemRowState();
}

/// Decoded-size ceiling of a row preview (thumbnail / image bubble), in
/// device pixels.
///
/// Previews are drawn in a 120×90dp box with `BoxFit.cover`, so the decoded
/// image only ever has to cover that box. Left at the source resolution a
/// desktop screenshot (2860×1620) became an 18MB texture for a 120dp bubble
/// — memory pressure and upload hitches when it scrolled into view
/// (2026-12-19 真机实测: 26–28ms frames on the chat stream). Three times
/// the box in each direction covers every aspect ratio from 9:20 to 4:1
/// without upscaling (`ResizeImagePolicy.fit` never scales a smaller source
/// up; the fullscreen viewer decodes its own full-resolution copy).
({int width, int height}) previewDecodeCeilingFor(double devicePixelRatio) {
  int px(double dp) => (dp * _kPreviewHeadroom * devicePixelRatio).ceil();
  return (
    width: px(QCopyCompactDimens.bubbleImageWidth),
    height: px(QCopyCompactDimens.bubbleImageHeight),
  );
}

const double _kPreviewHeadroom = 3;

class _QCopyItemRowState extends State<QCopyItemRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: QCopyMotion.normal,
  );

  bool _entranceInitialized = false;
  bool _hovered = false;
  bool _pulse = false;
  Timer? _pulseTimer;

  /// Global position of the last pointer-down inside the bubble — the
  /// long-press route to the context menu anchors the desktop menu there
  /// (AC17 cursor position; InkWell's onLongPress carries no position).
  Offset _lastPointerDown = Offset.zero;

  // The preview image provider, memoised on the BYTES IDENTITY: rebuilding
  // the provider per frame would re-decode the picture on every list rebuild
  // (download progress ticks rebuild the page).
  ImageProvider? _previewProvider;
  Uint8List? _previewSource;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_entranceInitialized) {
      _entranceInitialized = true;
      if (widget.animateEntrance && !MediaQuery.disableAnimationsOf(context)) {
        _entrance.forward();
      } else {
        _entrance.value = 1;
      }
    }
  }

  @override
  void dispose() {
    // A row that leaves the tree mid-pulse must not leave a pending timer
    // behind (pending timers fail the widget tests).
    _pulseTimer?.cancel();
    _entrance.dispose();
    super.dispose();
  }

  ImageProvider? _providerFor(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) return null;
    if (_previewProvider == null || !identical(_previewSource, bytes)) {
      _previewSource = bytes;
      final ceiling = previewDecodeCeilingFor(
        MediaQuery.devicePixelRatioOf(context),
      );
      _previewProvider = ResizeImage(
        MemoryImage(bytes),
        width: ceiling.width,
        height: ceiling.height,
        policy: ResizeImagePolicy.fit,
      );
    }
    return _previewProvider;
  }

  void _fireAction(QCopyItemAction action) => widget.onAction?.call(action);

  /// Whole-bubble tap: text copies (with the pulse feedback), image / file
  /// hands the clip to [QCopyItemRow.onTap] (the system-viewer route).
  void _handleBubbleTap() {
    if (widget.data.type == ClipItemType.text) {
      // 超限长文本: 点击进全文查看器, 复制留给弹窗 / 右键菜单.
      if (widget.data.opensTextViewer && widget.onOpenText != null) {
        widget.onOpenText!();
        return;
      }
      _pulseTimer?.cancel();
      setState(() => _pulse = true);
      _pulseTimer = Timer(QCopyMotion.copyPulse, () {
        if (mounted) setState(() => _pulse = false);
      });
      _fireAction(QCopyItemAction.copy);
      return;
    }
    widget.onTap?.call();
  }

  /// Opens the row's context menu at [position] (the bubble's centre when
  /// the menu is triggered without a pointer position — accessibility).
  void _openContextMenu(Offset position) => widget.onLongPress?.call(position);

  /// The row's centre in global coordinates (the accessibility long-press
  /// path carries no pointer position).
  Offset _rowCenterGlobal() {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(box.size.center(Offset.zero));
    }
    return Offset.zero;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final label = widget.semanticLabel ??
        [
          widget.data.primary,
          widget.data.secondary,
          if (widget.data.pinned) l10n.a11yItemPinnedState,
        ].join(', ');

    final isBubble = widget.layout == QCopyItemRowLayout.bubble;
    final contextMenu = isBubble && widget.onLongPress != null
        ? () => _openContextMenu(_rowCenterGlobal())
        : null;
    return Semantics(
      container: true,
      button: true,
      selected: widget.selected,
      label: label,
      onTap: isBubble ? _handleBubbleTap : widget.onTap,
      onLongPress: contextMenu,
      child: isBubble ? _buildBubble(context) : _buildList(context),
    );
  }

  // -- List layout (history popup / file window) -----------------------------

  Widget _buildList(BuildContext context) {
    final style = QCopyStyleProfile.of(context);
    final data = widget.data;
    final progress = data.status?.progress;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(style.rowRadius),
        child: Container(
          constraints: BoxConstraints(minHeight: style.rowHeight),
          decoration: qcopyTileDecoration(
            context,
            selected: widget.selected,
            hovered: _hovered,
          ),
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: style.gutter,
                  vertical: QCopySpacing.space2,
                ),
                child: Row(
                  children: [
                    _LeadingCell(
                      data: data,
                      provider: _providerFor(data.imagePreview),
                    ),
                    const SizedBox(width: QCopySpacing.space3),
                    Expanded(child: _ListBody(data: data)),
                    const SizedBox(width: QCopySpacing.space2),
                    if (data.trailingLabel != null) ...[
                      _TrailingColumn(
                        label: data.trailingLabel!,
                        active: data.status != null &&
                            (data.status!.progress ?? 0) > 0,
                      ),
                      const SizedBox(width: QCopySpacing.space2),
                    ],
                    if (data.primaryAction != null)
                      _PrimaryCommand(
                        action: data.primaryAction!,
                        enabled: data.primaryActionEnabled &&
                            widget.onAction != null,
                        seed: widget.keySeed,
                        onFire: _fireAction,
                      ),
                    if (data.menuActions.isNotEmpty)
                      _RowOverflowMenu(
                        actions: data.menuActions,
                        pinned: data.pinned,
                        onAction: _fireAction,
                      ),
                    if (data.actions.isNotEmpty) ...[
                      const SizedBox(width: QCopySpacing.space2),
                      _HoverActions(
                        visible: _hovered || data.pinned || widget.selected,
                        actions: data.actions,
                        pinned: data.pinned,
                        onAction: _fireAction,
                      ),
                    ],
                  ],
                ),
              ),
              if (progress != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _RowProgress(progress: progress.clamp(0.0, 1.0)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // -- Bubble layout (assistant chat) ----------------------------------------

  Widget _buildBubble(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = QCopyStyleProfile.of(context);
    final data = widget.data;
    final mine = widget.direction == QCopyItemDirection.mine;

    // Tail-side corner is smaller (chat tail); everything else full radius.
    // 液态玻璃 B (B-final kit `.bub`): full radius 20, and the TAIL lives on
    // the BOTTOM corner now (`.msg.in .bub{border-bottom-left-radius:7}` /
    // `.msg.out{border-bottom-right-radius:7}`), not the top.
    final fullRadius = QCopyGlassChat.bubbleRadius;
    final radius = BorderRadius.only(
      topLeft: Radius.circular(fullRadius),
      topRight: Radius.circular(fullRadius),
      bottomLeft:
          Radius.circular(mine ? fullRadius : QCopyGlassChat.bubbleTail),
      bottomRight:
          Radius.circular(mine ? QCopyGlassChat.bubbleTail : fullRadius),
    );
    final onBubble = mine ? Colors.white : scheme.onSurface;
    final metaColor =
        mine ? QCopyGlassChat.bubbleOutMetaLight : scheme.onSurfaceVariant;
    // 液态玻璃 B bubble material (kit `--bubble-in` / `--bubble-in-sh` and
    // the out-bubble glow), resolved per brightness.
    final isLight = theme.brightness == Brightness.light;
    final bubbleInFill = isLight
        ? QCopyGlassColors.bubbleInLight
        : QCopyGlassColors.bubbleInDark;
    final bubbleInBorder = isLight
        ? QCopyGlassChat.bubbleInBorderLight
        : QCopyGlassChat.bubbleInBorderDark;
    final bubbleInShadow = isLight
        ? QCopyGlassChat.bubbleInShadowLight
        : QCopyGlassChat.bubbleInShadowDark;
    final bubbleOutShadow = QCopyGlassChat.bubbleOutShadowLight;

    final seed = widget.keySeed;
    final meta = Text(
      key: seed == null ? null : Key('bubble_meta_$seed'),
      // Time only — the raw device id reads as a UUID blob on the transcript
      // (the sender identity stays in the screen-reader label instead).
      data.secondary,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelSmall?.copyWith(color: metaColor),
    );

    // WeChat-style file card: file messages WITHOUT an image preview render
    // as a standalone neutral card, NOT inside the coloured bubble — WeChat
    // keeps both directions' file cards identical, and a brand-tinted box
    // fights the type-coded icon. Text and image records (and files with a
    // preview) stay inside the coloured bubble.
    final isFileCard = !data.hasPreview &&
        (data.type == ClipItemType.fileSmall ||
            data.type == ClipItemType.fileLarge);

    final Widget inner;
    if (isFileCard) {
      inner = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Container(
            key: seed == null ? null : Key('bubble_$seed'),
            constraints: BoxConstraints(
              minWidth: QCopyGlassChat.fileBubbleMinWidth,
              maxWidth: style.bubbleMaxWidth,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: QCopyGlassChat.bubblePadX,
              vertical: QCopyGlassChat.bubblePadY,
            ),
            decoration: BoxDecoration(
              // 液态玻璃 B (kit `.filebub`): both directions render the
              // same glass-wash card, radius 18 with the tail corner.
              color: bubbleInFill,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(QCopyGlassChat.fileBubbleRadius),
                topRight:
                    const Radius.circular(QCopyGlassChat.fileBubbleRadius),
                bottomLeft: Radius.circular(mine
                    ? QCopyGlassChat.fileBubbleRadius
                    : QCopyGlassChat.bubbleTail),
                bottomRight: Radius.circular(mine
                    ? QCopyGlassChat.bubbleTail
                    : QCopyGlassChat.fileBubbleRadius),
              ),
              border: Border.all(color: bubbleInBorder),
              boxShadow: [
                BoxShadow(
                  offset: const Offset(0, 1),
                  blurRadius: 2,
                  color: bubbleInShadow,
                ),
              ],
            ),
            child: _FileCardCell(data: data, onAction: _fireAction),
          ),
          SizedBox(height: QCopySpacing.space1),
          meta,
        ],
      );
    } else {
      inner = Container(
        key: seed == null ? null : Key('bubble_$seed'),
        constraints: BoxConstraints(
          maxWidth: style.bubbleMaxWidth,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: QCopyGlassChat.bubblePadX,
          vertical: QCopyGlassChat.bubblePadY,
        ),
        decoration: BoxDecoration(
          // 液态玻璃 B (B-final kit `.msg.in .bub` / `.msg.out .bub`):
          // incoming = the translucent glass wash with a white hairline;
          // outgoing = the brand gradient (#3B76F6 → #2563EB) with the
          // brand glow. No hardcoded hex — the colours are glass tokens.
          gradient: mine
              ? const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    QCopyGlassColors.bubbleOutTopLight,
                    QCopyGlassColors.bubbleOutBottomLight,
                  ],
                )
              : null,
          color: mine ? null : bubbleInFill,
          borderRadius: radius,
          border: mine ? null : Border.all(color: bubbleInBorder),
          boxShadow: mine
              ? [
                  BoxShadow(
                    offset: const Offset(0, 8),
                    blurRadius: 18,
                    spreadRadius: -8,
                    color: bubbleOutShadow,
                  ),
                ]
              : [
                  BoxShadow(
                    offset: const Offset(0, 1),
                    blurRadius: 2,
                    color: bubbleInShadow,
                  ),
                ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            _BubbleContentCell(
              data: data,
              provider: _providerFor(data.imagePreview),
              onBubble: onBubble,
              onContextMenu:
                  widget.onLongPress == null ? null : _openContextMenu,
            ),
            SizedBox(height: QCopySpacing.space1),
            meta,
          ],
        ),
      );
    }

    return FadeTransition(
      opacity: CurvedAnimation(parent: _entrance, curve: QCopyMotion.easeOut),
      child: AnimatedContainer(
        key: seed == null ? null : Key('bubble_highlight_$seed'),
        duration: QCopyMotion.normal,
        decoration: BoxDecoration(
          color: (_pulse || widget.highlighted)
              ? theme.colorScheme.secondaryContainer
              : Colors.transparent,
        ),
        child: Padding(
          // Outer gutter: the side away from the alignment gets more room so
          // the bubble visually hugs its edge.
          padding: EdgeInsets.only(
            left: mine ? QCopySpacing.space8 : QCopySpacing.space3,
            right: mine ? QCopySpacing.space3 : QCopySpacing.space8,
            top: QCopySpacing.space1,
            bottom: QCopySpacing.space1,
          ),
          child: Align(
            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
            child: InkWell(
              onTap: _handleBubbleTap,
              // AC17: the context menu opens at the pointer. The long-press
              // callback itself carries no position, so the global tap-down
              // position is captured first (the tap-down that eventually
              // becomes the long press); right-click anchors on tap-up so only
              // the gesture-arena winner fires (avoiding a duplicate trigger if
              // held past kPressTimeout over SelectionArea).
              onTapDown: (details) => _lastPointerDown = details.globalPosition,
              onLongPress: widget.onLongPress == null
                  ? null
                  : () => _openContextMenu(_lastPointerDown),
              onSecondaryTapUp: widget.onLongPress == null
                  ? null
                  : (details) => _openContextMenu(details.globalPosition),
              radius: style.bubbleRadius * 4,
              borderRadius: radius,
              child: inner,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// List-layout cells
// ---------------------------------------------------------------------------

/// Extension badge for the unknown-kind file box: uppercase, at most 4 chars
/// ('' when the name carries none) — so two unrelated files never look
/// identical.
String _extensionBadge(String filename) {
  final dot = filename.lastIndexOf('.');
  if (dot <= 0 || dot == filename.length - 1) return '';
  final ext = filename.substring(dot + 1).toUpperCase();
  return ext.length <= 4 ? ext : ext.substring(0, 4);
}

/// Leading cell of a list row: a real image thumbnail when preview bytes
/// exist, otherwise the kind-coded box — text clips classify by content,
/// files colour-code by [FileClipKind] (what the record IS, readable without
/// reading its text).
class _LeadingCell extends StatelessWidget {
  const _LeadingCell({required this.data, this.provider});

  final QCopyItemRowData data;
  final ImageProvider? provider;

  @override
  Widget build(BuildContext context) {
    final style = QCopyStyleProfile.of(context);
    const size = QCopyDesktopDimens.historyThumbSize;

    if (provider != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(style.rowRadius),
        child: Image(
          image: provider!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _glyph(context, size),
        ),
      );
    }
    return _glyph(context, size);
  }

  Widget _glyph(BuildContext context, double size) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final (IconData icon, Color color) = switch (data.type) {
      ClipItemType.image => (
          Icons.image_outlined,
          QCopyColors.fileKind(theme.brightness, FileClipKind.image),
        ),
      ClipItemType.fileSmall || ClipItemType.fileLarge => _fileVisual(theme),
      ClipItemType.text => _textVisual(scheme),
    };

    final isFile = data.type == ClipItemType.fileSmall ||
        data.type == ClipItemType.fileLarge;
    final badge = isFile && data.kind == FileClipKind.other
        ? _extensionBadge(data.primary)
        : '';

    return QCopyKindChip(
      size: size,
      icon: icon,
      color: color,
      badge: badge,
    );
  }

  (IconData, Color) _fileVisual(ThemeData theme) {
    return (
      switch (data.kind) {
        FileClipKind.document => Icons.description_outlined,
        FileClipKind.image => Icons.image_outlined,
        FileClipKind.archive => Icons.folder_zip_outlined,
        FileClipKind.other => Icons.insert_drive_file_outlined,
      },
      QCopyColors.fileKind(theme.brightness, data.kind),
    );
  }

  (IconData, Color) _textVisual(ColorScheme scheme) {
    return switch (classifyTextClip(data.primary)) {
      // A link is the one text clip you can act on — it gets the accent.
      TextClipKind.url => (Icons.link, scheme.primary),
      TextClipKind.path => (Icons.folder_open, scheme.onSurfaceVariant),
      TextClipKind.code => (Icons.data_object, scheme.onSurfaceVariant),
      TextClipKind.plain => (Icons.notes, scheme.onSurfaceVariant),
    };
  }
}

/// Two-line copy through the shared [QCopyTileBody]. A live status recolours
/// the meta line by remapping `onSurfaceVariant` inside this subtree — the
/// shared body itself stays untouched.
class _ListBody extends StatelessWidget {
  const _ListBody({required this.data});

  final QCopyItemRowData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = data.status;
    final body = QCopyTileBody(
      primary: data.primary,
      secondary: data.secondary,
      primaryMono: data.primaryMono,
    );
    if (status == null) return body;
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          onSurfaceVariant: qcopyToneColor(status.tone, theme.brightness),
        ),
      ),
      child: body,
    );
  }
}

/// Right-aligned monospaced trailing column so sizes / percents line up as a
/// scannable column and never jitter while downloading.
class _TrailingColumn extends StatelessWidget {
  const _TrailingColumn({required this.label, required this.active});

  final String label;
  final bool active;

  /// Fixed so every row's column starts at the same x.
  static const double _kWidth = 76;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: _kWidth,
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        textAlign: TextAlign.right,
        style: TextStyle(
          fontFamily: QCopyTypography.monoFontFamily,
          fontSize: QCopyTypography.bodySm,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: active
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The list row's single state-driven command (download / cancel / open /
/// retry): icon-only inside a fixed box, debounced so a double click cannot
/// start two transfers, faded out when disabled, with a spring entrance for
/// the downloaded "Open" chip.
class _PrimaryCommand extends StatefulWidget {
  const _PrimaryCommand({
    required this.action,
    required this.enabled,
    required this.onFire,
    this.seed,
  });

  final QCopyItemAction action;
  final bool enabled;
  final ValueChanged<QCopyItemAction> onFire;
  final String? seed;

  @override
  State<_PrimaryCommand> createState() => _PrimaryCommandState();
}

class _PrimaryCommandState extends State<_PrimaryCommand> {
  /// Debounce window for row commands (functional guard, not motion).
  static const Duration _kDebounce = Duration(milliseconds: 500);

  /// 32px visual inside a 36px hit box.
  static const double _kCommandSize = 36;

  Timer? _debounce;

  @override
  void dispose() {
    // Cancelled on dispose so a row that disappears mid-debounce cannot
    // leave a pending timer behind (this broke tests once before).
    _debounce?.cancel();
    super.dispose();
  }

  void _handleFire() {
    if (_debounce != null) return;
    widget.onFire(widget.action);
    _debounce = Timer(_kDebounce, () => _debounce = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final (IconData icon, String tooltip, bool filled) =
        switch (widget.action) {
      QCopyItemAction.cancel => (
          Icons.close,
          l10n.fileListButtonCancel,
          false,
        ),
      QCopyItemAction.open => (
          Icons.open_in_new,
          l10n.fileListButtonOpen,
          true,
        ),
      QCopyItemAction.retry => (
          Icons.refresh,
          l10n.fileListButtonRetry,
          false,
        ),
      _ => (
          Icons.download_outlined,
          l10n.fileListButtonDownload,
          false,
        ),
    };

    final button = QCopyTileActionButton(
      icon: icon,
      tooltip: tooltip,
      onPressed: _handleFire,
      color: filled ? theme.colorScheme.onPrimary : theme.colorScheme.primary,
    );

    // The downloaded rows' primary "Open" chip keeps its accent block.
    Widget command = Container(
      width: _kCommandSize,
      height: _kCommandSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: filled ? theme.colorScheme.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(style.controlRadius),
      ),
      child: button,
    );
    if (!widget.enabled) {
      command = IgnorePointer(
        child: Opacity(opacity: QCopyAlpha.border, child: command),
      );
    }

    // Spring entrance for the "Open" command (UI §7.6.7).
    if (widget.action == QCopyItemAction.open &&
        widget.enabled &&
        !reduceMotion) {
      command = TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.9, end: 1.0),
        duration: QCopyMotion.normal,
        curve: QCopyMotion.easeOut,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: command,
      );
    }
    return KeyedSubtree(
      key: widget.seed == null ? null : Key('file-action-${widget.seed}'),
      child: command,
    );
  }
}

/// Pin / save-as / delete behind one overflow control (file rows).
class _RowOverflowMenu extends StatelessWidget {
  const _RowOverflowMenu({
    required this.actions,
    required this.pinned,
    required this.onAction,
  });

  final Set<QCopyItemAction> actions;
  final bool pinned;
  final ValueChanged<QCopyItemAction> onAction;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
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
        'pin' => onAction(pinned ? QCopyItemAction.unpin : QCopyItemAction.pin),
        'save' => onAction(QCopyItemAction.saveAs),
        'delete' => onAction(QCopyItemAction.delete),
        _ => null,
      },
      itemBuilder: (context) => [
        if (actions.contains(QCopyItemAction.pin) ||
            actions.contains(QCopyItemAction.unpin))
          PopupMenuItem<String>(
            value: 'pin',
            height: style.menuItemHeight,
            child: _menuRow(
              context,
              pinned ? Icons.star : Icons.star_border,
              pinned ? l10n.fileListButtonUnpin : l10n.fileListButtonPin,
              null,
            ),
          ),
        if (actions.contains(QCopyItemAction.saveAs))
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
        if (actions.contains(QCopyItemAction.delete))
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
        width: _kMenuTriggerWidth,
        height: _kCommandBox,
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

/// Width of the overflow-menu trigger glyph box.
const double _kMenuTriggerWidth = 28;

/// Height box of the row's command widgets.
const double _kCommandBox = 36;

/// Hover-revealed inline actions with an always-reserved slot: desktop hover
/// reveals them (they stay invisible elsewhere), the slot is always occupied
/// so the text column cannot jump when the pointer crosses the row, and a
/// faded-out action takes no input — an invisible delete button must not be
/// clickable.
class _HoverActions extends StatelessWidget {
  const _HoverActions({
    required this.visible,
    required this.actions,
    required this.pinned,
    required this.onAction,
  });

  final bool visible;
  final Set<QCopyItemAction> actions;
  final bool pinned;
  final ValueChanged<QCopyItemAction> onAction;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final style = QCopyStyleProfile.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // Mirror the box the shared action button picks for the current control
    // density, so the reserved slot always fits its buttons.
    final box = style.controlHeight <= 32
        ? QCopyDesktopDimens.touchTargetMin
        : QCopyCompactDimens.touchTargetMin;

    final buttons = <Widget>[];
    for (final action in actions) {
      final IconData icon;
      final String tooltip;
      final Color? color;
      switch (action) {
        case QCopyItemAction.pin:
          icon = Icons.star_border;
          tooltip = l10n.historyPinTooltip;
          color = null;
        case QCopyItemAction.unpin:
          icon = Icons.star;
          tooltip = l10n.historyUnpinTooltip;
          color = kFavoriteOrange;
        case QCopyItemAction.delete:
          icon = Icons.delete_outline;
          tooltip = l10n.historyDeleteTooltip;
          color = scheme.error;
        default:
          continue;
      }
      buttons.add(
        _RowAction(
          icon: icon,
          tooltip: tooltip,
          color: color,
          onPressed: () => onAction(action),
        ),
      );
    }

    return SizedBox(
      width: box * actions.length,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: reduceMotion ? Duration.zero : QCopyMotion.fast,
          curve: QCopyMotion.easeOut,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: buttons,
          ),
        ),
      ),
    );
  }
}

/// [QCopyTileActionButton] plus this row's screen-reader contract: the shared
/// part only contributes a `tooltip` semantic attribute, PRD §5 wants an
/// accessible name + button role.
class _RowAction extends StatelessWidget {
  const _RowAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: QCopyTileActionButton(
        icon: icon,
        tooltip: tooltip,
        color: color,
        onPressed: onPressed,
      ),
    );
  }
}

/// Progress riding the list row's bottom edge (no second line, no layout
/// shift).
class _RowProgress extends StatelessWidget {
  const _RowProgress({required this.progress});

  final double progress;

  /// Bar height (UI §7.6.2).
  static const double _kHeight = 3;

  /// The fill is painted directly: a determinate [LinearProgressIndicator]
  /// keeps its internal controller alive, which never settles a frame loop.
  Widget _track(double value, ColorScheme scheme, double radius) => ClipRRect(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(radius)),
        child: SizedBox(
          height: _kHeight,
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
    final radius = QCopyStyleProfile.of(context).rowRadius;
    // A queued row (progress 0) shows a flat track rather than an endless
    // indeterminate animation: the wait is short, and a spinner that never
    // settles is noise.
    if (progress <= 0 || MediaQuery.disableAnimationsOf(context)) {
      return _track(progress, scheme, radius);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: progress),
      duration: QCopyMotion.normal,
      curve: QCopyMotion.easeOut,
      builder: (context, value, _) => _track(value, scheme, radius),
    );
  }
}

// ---------------------------------------------------------------------------
// Bubble-layout cells
// ---------------------------------------------------------------------------

/// The bubble's content body by record type: text → selectable text;
/// image (and image-previewing file) clips → the real picture when the bytes
/// landed (2026-12: no filename caption — the picture is self-explanatory),
/// the grey glyph block with the filename as the honest degradation otherwise.
class _BubbleContentCell extends StatelessWidget {
  const _BubbleContentCell({
    required this.data,
    required this.provider,
    required this.onBubble,
    this.onContextMenu,
  });

  final QCopyItemRowData data;
  final ImageProvider? provider;
  final Color onBubble;
  final ValueChanged<Offset>? onContextMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (data.type == ClipItemType.text) {
      return _SelectableBubbleText(
        text: data.primary,
        style: theme.textTheme.bodyMedium?.copyWith(color: onBubble),
        onContextMenu: onContextMenu,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (provider != null)
          ClipRRect(
            borderRadius:
                const BorderRadius.all(Radius.circular(QCopyRadius.md)),
            child: Image(
              image: provider!,
              width: QCopyCompactDimens.bubbleImageWidth,
              height: QCopyCompactDimens.bubbleImageHeight,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          )
        else
          Container(
            width: QCopyCompactDimens.bubbleImageWidth,
            height: QCopyCompactDimens.bubbleImageHeight,
            decoration: BoxDecoration(
              borderRadius:
                  const BorderRadius.all(Radius.circular(QCopyRadius.md)),
              color: theme.colorScheme.surfaceContainerHighest,
            ),
            child: Icon(
              Icons.image_outlined,
              size: QCopyIconSize.lg,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        // 2026-12 用户要求「图片不需要展示文件名」: 真图自解释,不再渲染
        // 文件名说明;只在占位块(字节未落地,唯一辨识就是文件名)保留。
        if (!data.hasPreview &&
            data.imageLabel != null &&
            data.imageLabel!.isNotEmpty) ...[
          SizedBox(height: QCopySpacing.space1),
          Text(
            data.imageLabel!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(color: onBubble),
          ),
        ],
      ],
    );
  }
}

/// Selectable text inside a chat bubble that delegates right-clicks on
/// unselected text to the bubble's QCopy context menu instead of flashing
/// Flutter's lone "全选" / "Select all" toolbar.
///
/// When the user explicitly selects a substring and right-clicks ON that
/// selection, Flutter's adaptive selection toolbar (with Copy) stays intact so
/// partial copy continues to work.
class _SelectableBubbleText extends StatefulWidget {
  const _SelectableBubbleText({
    required this.text,
    required this.style,
    this.onContextMenu,
  });

  final String text;
  final TextStyle? style;
  final ValueChanged<Offset>? onContextMenu;

  @override
  State<_SelectableBubbleText> createState() => _SelectableBubbleTextState();
}

class _SelectableBubbleTextState extends State<_SelectableBubbleText> {
  String _selectedText = '';
  bool _hadSelectionAtSecondaryDown = false;
  bool _lastTriggerWasSecondaryClick = false;
  Offset? _lastSecondaryDownPosition;
  bool _delegatingContextMenu = false;

  static Widget _defaultContextMenuBuilder(
    BuildContext context,
    SelectableRegionState selectableRegionState,
  ) =>
      AdaptiveTextSelectionToolbar.selectableRegion(
        selectableRegionState: selectableRegionState,
      );

  Widget _buildContextMenu(
    BuildContext context,
    SelectableRegionState selectableRegionState,
  ) {
    final hasCopyAction = selectableRegionState.contextMenuButtonItems.any(
      (item) => item.type == ContextMenuButtonType.copy,
    );
    // Delegate to the bubble's QCopy context menu whenever there is no
    // copyable selection — or on macOS where right-clicking unselected text
    // auto-selects the word under the cursor before building the toolbar.
    final shouldDelegate = !hasCopyAction ||
        (_lastTriggerWasSecondaryClick && !_hadSelectionAtSecondaryDown);
    if (!shouldDelegate) {
      return _defaultContextMenuBuilder(context, selectableRegionState);
    }

    if (!_delegatingContextMenu) {
      _delegatingContextMenu = true;
      final position =
          _lastTriggerWasSecondaryClick && _lastSecondaryDownPosition != null
              ? _lastSecondaryDownPosition!
              : selectableRegionState.contextMenuAnchors.primaryAnchor;
      final clearAutoSelection =
          _lastTriggerWasSecondaryClick && !_hadSelectionAtSecondaryDown;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _delegatingContextMenu = false;
        if (!mounted) return;
        if (selectableRegionState.mounted) {
          selectableRegionState.hideToolbar();
          if (clearAutoSelection) {
            selectableRegionState.clearSelection();
          }
        }
        widget.onContextMenu?.call(position);
      });
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      widget.text,
      // 20 行视觉上限兜底 —— 展示字符串已由页面截断(排版预算有界),
      // 这一行只负责短文本超行的视觉收口.
      maxLines: kClipBubbleMaxLines,
      overflow: TextOverflow.ellipsis,
      style: widget.style,
    );
    if (widget.onContextMenu == null) {
      return SelectionArea(child: text);
    }
    // Touch platforms route the long-press to the bubble's QCopy context
    // menu: SelectionArea's selection recognizer would win the gesture arena
    // over the outer InkWell's onLongPress and pop the system copy toolbar
    // instead (field report 2026-12-06, Android 17). Selection is
    // consciously not mounted here — whole-bubble tap already copies the
    // full text, and the full-text viewer (clip_text_viewer) keeps
    // drag-selection for partial copy.
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.android || platform == TargetPlatform.iOS) {
      return text;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if ((event.buttons & kSecondaryMouseButton) != 0) {
          _lastTriggerWasSecondaryClick = true;
          _hadSelectionAtSecondaryDown = _selectedText.isNotEmpty;
          _lastSecondaryDownPosition = event.position;
          _delegatingContextMenu = false;
        } else if ((event.buttons & kPrimaryButton) != 0) {
          _lastTriggerWasSecondaryClick = false;
          _lastSecondaryDownPosition = null;
        }
      },
      child: SelectionArea(
        onSelectionChanged: (content) {
          _selectedText = content?.plainText ?? '';
        },
        contextMenuBuilder: _buildContextMenu,
        child: text,
      ),
    );
  }
}

/// WeChat-style file card: [type-coded icon box] [name + status] [control].
/// The icon hue follows the same type coding as the list rows (documents
/// blue / images violet / archives orange), carried by the page-provided
/// [QCopyItemRowData.kind].
class _FileCardCell extends StatelessWidget {
  const _FileCardCell({required this.data, required this.onAction});

  final QCopyItemRowData data;
  final ValueChanged<QCopyItemAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = QCopyStyleProfile.of(context);
    final status = data.status;
    final toneColor =
        status == null ? null : qcopyToneColor(status.tone, theme.brightness);

    return Row(
      children: [
        Container(
          width: QCopyCompactDimens.thumbSize,
          height: QCopyCompactDimens.thumbSize,
          decoration: BoxDecoration(
            color: QCopyColors.fileKind(theme.brightness, data.kind)
                .withValues(alpha: QCopyAlpha.soft),
            borderRadius: BorderRadius.circular(style.controlRadius),
          ),
          child: Icon(
            switch (data.kind) {
              FileClipKind.document => Icons.description_outlined,
              FileClipKind.image => Icons.image_outlined,
              FileClipKind.archive => Icons.folder_zip_outlined,
              FileClipKind.other => Icons.insert_drive_file_outlined,
            },
            size: QCopyIconSize.lg,
            color: QCopyColors.fileKind(theme.brightness, data.kind),
          ),
        ),
        const SizedBox(width: QCopySpacing.space3),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data.primary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFamily:
                      data.primaryMono ? QCopyTypography.monoFontFamily : null,
                  color: scheme.onSurface,
                ),
              ),
              if (status != null) ...[
                SizedBox(height: QCopySpacing.space1),
                Row(
                  children: [
                    Icon(
                      status.icon,
                      size: QCopyIconSize.xs,
                      color: toneColor,
                    ),
                    const SizedBox(width: QCopySpacing.space1),
                    Expanded(
                      child: Text(
                        status.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: toneColor),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        _FileCardControl(data: data, onAction: onAction),
      ],
    );
  }
}

/// File-card control slot: download / retry affordances; while running the
/// WeChat-style vertical thermometer (progress fills bottom-up) + cancel.
class _FileCardControl extends StatelessWidget {
  const _FileCardControl({required this.data, required this.onAction});

  final QCopyItemRowData data;
  final ValueChanged<QCopyItemAction> onAction;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    switch (data.primaryAction) {
      case QCopyItemAction.download:
        return TextButton(
          onPressed: () => onAction(QCopyItemAction.download),
          child: Text(l10n.itemFileDownload),
        );
      case QCopyItemAction.retry:
        return TextButton(
          onPressed: () => onAction(QCopyItemAction.retry),
          child: Text(l10n.itemFileFailed),
        );
      case QCopyItemAction.cancel:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Thermometer(progress: data.status?.progress ?? 0),
            QCopyTileActionButton(
              icon: Icons.close,
              tooltip: l10n.itemFileCancel,
              onPressed: () => onAction(QCopyItemAction.cancel),
            ),
          ],
        );
      default:
        // queued / done speak through the status line instead.
        return const SizedBox.shrink();
    }
  }
}

/// The bubble file card's vertical progress fill (bottom-up).
class _Thermometer extends StatelessWidget {
  const _Thermometer({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final fraction = progress.clamp(0.0, 1.0);
    return SizedBox(
      width: 4,
      height: QCopyCompactDimens.thumbSize,
      child: Stack(
        alignment: AlignmentDirectional.bottomCenter,
        children: [
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(QCopyRadius.pill),
            ),
          ),
          if (reduceMotion)
            FractionallySizedBox(
              heightFactor: fraction,
              child: Container(
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(QCopyRadius.pill),
                ),
              ),
            )
          else
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: fraction),
              duration: QCopyMotion.normal,
              curve: QCopyMotion.easeOut,
              builder: (context, value, _) => FractionallySizedBox(
                heightFactor: value.clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(QCopyRadius.pill),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
