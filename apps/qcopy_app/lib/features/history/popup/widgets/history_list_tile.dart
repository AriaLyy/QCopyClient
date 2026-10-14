// T-20: Clip list tile — renders one [RecentItem] in the history popup.
//
// Redesigned 2026-10 alongside the file list, keeping the 56 px row contract:
//   [28 kind block] [title / meta] [pin][delete]
//
// Three things changed beyond colour:
//   * Every text clip used to carry the same grey document glyph, so a URL, a
//     path and a log line were visually identical. Text now classifies into
//     url / path / code / plain, and file + image clips reuse the file list's
//     kind ramp — one visual language across both surfaces.
//   * The hover actions used to APPEAR inside the row, squeezing the text
//     column every time the pointer crossed it. Their width is now reserved.
//   * At a system text scale above ~1.2 the two text lines exceeded the fixed
//     40 px content box and painted the yellow/black overflow stripes. The
//     lines are now flexible inside a clipped row: the row keeps its height
//     and the meta line yields instead of breaking the layout.
//
// All strings from AppLocalizations; all visual tokens from QCopyTokens.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/text_clip_kind.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Row height (spec §7.1 — a fixed contract, not a suggestion).
const double kHistoryRowHeight = 56;

/// Width reserved for the pin + delete pair (always occupied, revealed on
/// hover).
const double kHistoryActionSlotWidth = 64;

/// A single clip item row in the history popup list (spec §7.1).
class HistoryListTile extends StatefulWidget {
  /// Creates a clip list tile.
  const HistoryListTile({
    super.key,
    required this.item,
    required this.onSelect,
    required this.onTogglePin,
    required this.onDelete,
    this.selected = false,
  });

  /// The clip record to render.
  final RecentItem item;

  /// Called when the user taps / activates the row (write clipboard + top).
  final VoidCallback onSelect;

  /// Called when the user toggles the pin state.
  final VoidCallback onTogglePin;

  /// Called when the user taps the delete button.
  final VoidCallback onDelete;

  /// Whether this tile is the keyboard-selected (focused) row.
  final bool selected;

  @override
  State<HistoryListTile> createState() => _HistoryListTileState();
}

class _HistoryListTileState extends State<HistoryListTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;

    // Faded-out actions must not swallow clicks on the empty slot.
    final actionsVisible = _hovered || widget.item.pinned || widget.selected;

    final rowLabel = [
      _primaryLabel(widget.item, l10n),
      _secondaryLabel(widget.item, l10n),
      if (widget.item.pinned) l10n.a11yItemPinnedState,
    ].join(', ');

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onSelect,
        child: Semantics(
          container: true,
          button: true,
          label: rowLabel,
          onTap: widget.onSelect,
          child: Container(
            height: kHistoryRowHeight,
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space4,
              vertical: QCopySpacing.space2,
            ),
            decoration: BoxDecoration(
              color: widget.selected
                  ? scheme.surfaceContainerHighest
                  : _hovered
                      ? scheme.surfaceContainerHigh
                      : null,
              borderRadius: BorderRadius.circular(QCopyRadius.md),
            ),
            clipBehavior: Clip.hardEdge,
            child: Row(
              children: [
                _KindBlock(item: widget.item),
                const SizedBox(width: QCopySpacing.space3),
                Expanded(
                  child: _Content(
                    item: widget.item,
                    l10n: l10n,
                    selected: widget.selected,
                  ),
                ),
                const SizedBox(width: QCopySpacing.space2),
                // The slot is always there — only the buttons fade — so the
                // text column cannot jump when the pointer arrives. While
                // faded out they also take no input: an invisible delete
                // button must not be clickable.
                SizedBox(
                  width: kHistoryActionSlotWidth,
                  child: IgnorePointer(
                    ignoring: !actionsVisible,
                    child: AnimatedOpacity(
                      opacity: actionsVisible ? 1 : 0,
                        duration: QCopyMotion.fast,
                        curve: QCopyMotion.easeOut,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _ActionButton(
                            icon: widget.item.pinned
                                ? Icons.push_pin
                                : Icons.push_pin_outlined,
                            tooltip: widget.item.pinned
                                ? l10n.historyUnpinTooltip
                                : l10n.historyPinTooltip,
                            color: widget.item.pinned ? scheme.primary : null,
                            onPressed: widget.onTogglePin,
                          ),
                          _ActionButton(
                            icon: Icons.delete_outline,
                            tooltip: l10n.historyDeleteTooltip,
                            color: scheme.error,
                            onPressed: widget.onDelete,
                          ),
                        ],
                      ),
                    ),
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

/// 28 px kind block: what the clip IS, readable without reading its text.
class _KindBlock extends StatelessWidget {
  const _KindBlock({required this.item});

  final RecentItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (IconData icon, Color color) = switch (item.type) {
      ClipItemType.image => (
          Icons.image_outlined,
          QCopyColors.fileKind(theme.brightness, FileClipKind.image),
        ),
      ClipItemType.fileSmall || ClipItemType.fileLarge => _fileVisual(theme),
      ClipItemType.text => _textVisual(scheme),
    };

    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(
            alpha: theme.brightness == Brightness.light ? 0.12 : 0.2),
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
      ),
      child: Icon(icon, size: 16, color: color),
    );
  }

  (IconData, Color) _fileVisual(ThemeData theme) {
    final meta = FileMetadata.fromItem(item);
    return (
      switch (meta.kind) {
        FileClipKind.document => Icons.description_outlined,
        FileClipKind.image => Icons.image_outlined,
        FileClipKind.archive => Icons.folder_zip_outlined,
        FileClipKind.other => Icons.insert_drive_file_outlined,
      },
      QCopyColors.fileKind(theme.brightness, meta.kind),
    );
  }

  (IconData, Color) _textVisual(ColorScheme scheme) {
    return switch (classifyTextClip(item.payload ?? '')) {
      // A link is the one text clip you can act on — it gets the accent.
      TextClipKind.url => (Icons.link, scheme.primary),
      TextClipKind.path => (Icons.folder_open, scheme.onSurfaceVariant),
      TextClipKind.code => (Icons.data_object, scheme.onSurfaceVariant),
      TextClipKind.plain => (Icons.notes, scheme.onSurfaceVariant),
    };
  }
}

/// Title + meta, both single-line and both allowed to shrink: the row height
/// is fixed, so an enlarged system font must cost a glyph, not the layout.
class _Content extends StatelessWidget {
  const _Content({
    required this.item,
    required this.l10n,
    required this.selected,
  });

  final RecentItem item;
  final AppLocalizations l10n;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isFile = item.type == ClipItemType.fileSmall ||
        item.type == ClipItemType.fileLarge;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            _primaryLabel(item, l10n),
            style: isFile
                ? TextStyle(
                    fontSize: QCopyTypographyCompact.monoMd,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                    color: theme.textTheme.bodyMedium?.color,
                    fontFamily: QCopyTypography.monoFontFamily,
                  )
                : theme.textTheme.titleSmall?.copyWith(height: 1.25),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Flexible(
          child: Text(
            _secondaryLabel(item, l10n),
            style: theme.textTheme.bodySmall?.copyWith(height: 1.2),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Primary line of a clip row: preview text / image label / filename
/// (spec §7.1). Shared with the row's screen-reader label (PRD §5).
String _primaryLabel(RecentItem item, AppLocalizations l10n) {
  switch (item.type) {
    case ClipItemType.text:
      return item.payload ?? '';
    case ClipItemType.image:
      return l10n.historyImageGeneric;
    case ClipItemType.fileSmall:
    case ClipItemType.fileLarge:
      final name = clipDisplayLabel(item);
      return name.isEmpty ? l10n.historyFileNotDownloaded : name;
  }
}

/// Secondary meta line of a clip row: source app + time (+ not-downloaded
/// state for large files). Shared with the row's screen-reader label.
String _secondaryLabel(RecentItem item, AppLocalizations l10n) {
  final parts = <String>[];
  if (item.sourceApp != null) parts.add(item.sourceApp!);
  parts.add(_formatTime(item.clientTs));
  if (item.type == ClipItemType.fileLarge && item.payload == null) {
    parts.add(l10n.historyFileNotDownloaded);
  }
  return parts.join(' · ');
}

/// Relative time formatter ( simplistic — full intl relative time is a
/// future enhancement; spec §11 says "刚刚 / 3 分钟前" etc.).
String _formatTime(int ms) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final diff = now - ms;
  if (diff < 60000) return 'now';
  if (diff < 3600000) return '${diff ~/ 60000}m';
  if (diff < 86400000) return '${diff ~/ 3600000}h';
  return '${diff ~/ 86400000}d';
}

/// Hover/tap action icon button (spec §7.2 ghost button).
class _ActionButton extends StatelessWidget {
  const _ActionButton({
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
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        // PRD §5: explicit label for the icon-only row action.
        button: true,
        label: tooltip,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(QCopyRadius.xs),
          child: Padding(
            padding: const EdgeInsets.all(QCopySpacing.space1),
            child: Icon(icon, size: 18, color: color ?? scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}
