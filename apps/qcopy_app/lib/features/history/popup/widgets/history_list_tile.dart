// T-20: Clip list tile — renders one [RecentItem] in the history popup.
//
// Converged on the shared component layer (style guide §5.2 / §11.1): the row's
// selection + hover wash, the 3px Fluent leading indicator, the two-line body
// and the inline actions all come from `qcopy_tile_parts`, and every metric is
// read from the [QCopyStyleProfile] the host page declares (the history popup
// scopes the Fluent family) or from [QCopyDesktopDimens]. Nothing here
// hardcodes a radius, an alpha or a font size any more.
//
// Row contract, unchanged:
//   [28 kind block] [title / meta] [pin][delete]
//
// Two behaviours are deliberately local to this file:
//   * Desktop hover reveals the actions (they stay invisible elsewhere), and
//     their slot is always reserved so the text column cannot jump when the
//     pointer crosses the row. Faded-out actions take no input — an invisible
//     delete button must not be clickable.
//   * The row height is a fixed contract, not a suggestion. [QCopyTileBody]
//     does not shrink its own lines, so [_TileBody] gives it its natural
//     height and lets the row's clip cut the meta line instead of painting the
//     yellow/black overflow stripes (that bug shipped twice: 1 px at ~1.2
//     scale, 10 px at ~1.5).
//
// All strings from AppLocalizations; all visual tokens from QCopyTokens.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/text_clip_kind.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Row height (spec §7.1 — a fixed contract, not a suggestion). Two-line rows
/// are taller than the profile's single-line height, so the desktop history
/// dimension token is the source.
const double kHistoryRowHeight = QCopyDesktopDimens.historyTileHeight;

/// Width reserved for the pin + delete pair (always occupied, revealed on
/// hover): one desktop action box each.
const double kHistoryActionSlotWidth = QCopyDesktopDimens.touchTargetMin * 2;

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
    final style = QCopyStyleProfile.of(context);
    final item = widget.item;
    final isFile = item.type == ClipItemType.fileSmall ||
        item.type == ClipItemType.fileLarge;

    // Faded-out actions must not swallow clicks on the empty slot.
    final actionsVisible = _hovered || item.pinned || widget.selected;

    final rowLabel = [
      _primaryLabel(item, l10n),
      _secondaryLabel(item, l10n),
      if (item.pinned) l10n.a11yItemPinnedState,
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
            padding: EdgeInsets.symmetric(
              horizontal: style.gutter,
              vertical: QCopySpacing.space2,
            ),
            decoration: qcopyTileDecoration(
              context,
              selected: widget.selected,
              hovered: _hovered,
            ),
            clipBehavior: Clip.hardEdge,
            child: Row(
              children: [
                _KindBlock(item: item),
                const SizedBox(width: QCopySpacing.space3),
                Expanded(
                  child: _TileBody(
                    primary: _primaryLabel(item, l10n),
                    secondary: _secondaryLabel(item, l10n),
                    mono: isFile,
                  ),
                ),
                const SizedBox(width: QCopySpacing.space2),
                // The slot is always there — only the buttons fade — so the
                // text column cannot jump when the pointer arrives.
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
                          _RowAction(
                            icon: item.pinned
                                ? Icons.push_pin
                                : Icons.push_pin_outlined,
                            tooltip: item.pinned
                                ? l10n.historyUnpinTooltip
                                : l10n.historyPinTooltip,
                            color: item.pinned ? scheme.primary : null,
                            onPressed: widget.onTogglePin,
                          ),
                          _RowAction(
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

/// Kind block: what the clip IS, readable without reading its text.
///
/// File + image clips reuse the file list's kind ramp
/// ([QCopyColors.fileKind]) so both surfaces colour-code the same way; text
/// clips classify into url / path / code / plain.
class _KindBlock extends StatelessWidget {
  const _KindBlock({required this.item});

  final RecentItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = QCopyStyleProfile.of(context);
    final isLight = theme.brightness == Brightness.light;

    final (IconData icon, Color color) = switch (item.type) {
      ClipItemType.image => (
          Icons.image_outlined,
          QCopyColors.fileKind(theme.brightness, FileClipKind.image),
        ),
      ClipItemType.fileSmall || ClipItemType.fileLarge => _fileVisual(theme),
      ClipItemType.text => _textVisual(scheme),
    };

    return Container(
      // Same leading glyph box as the file list's rows.
      width: QCopyDesktopDimens.fileTileIconSize,
      height: QCopyDesktopDimens.fileTileIconSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        // Tone-container ramp (tokens §5.1): lighter wash in light mode.
        color: color.withValues(
          alpha: isLight ? QCopyAlpha.faint : QCopyAlpha.soft,
        ),
        borderRadius: BorderRadius.circular(style.controlRadius),
      ),
      child: Icon(icon, size: QCopyIconSize.sm, color: color),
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

/// Title + meta through [QCopyTileBody], kept inside the row's fixed height.
///
/// The shared body lays its two lines out at their natural height and does not
/// shrink them; giving it an unbounded max height (width stays bounded, so
/// ellipsis still works) means its Column can never report a flex overflow. The
/// [ClipRect] then cuts the copy at the row's content box — at a large text
/// scaler the meta line yields while the row keeps its height, instead of
/// painting the overflow stripes and breaking the layout.
class _TileBody extends StatelessWidget {
  const _TileBody({
    required this.primary,
    required this.secondary,
    required this.mono,
  });

  final String primary;
  final String secondary;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        maxHeight: double.infinity,
        child: QCopyTileBody(
          primary: primary,
          secondary: secondary,
          primaryMono: mono,
        ),
      ),
    );
  }
}

/// [QCopyTileActionButton] plus this row's screen-reader contract.
///
/// The shared part carries the tooltip (which only contributes a `tooltip`
/// semantic attribute, PRD §5 wants an accessible name + button role), so the
/// [Semantics] wrapper stays here until the shared part owns it.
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
  final oneMinute = const Duration(minutes: 1).inMilliseconds;
  final oneHour = const Duration(hours: 1).inMilliseconds;
  final oneDay = const Duration(days: 1).inMilliseconds;
  if (diff < oneMinute) return 'now';
  if (diff < oneHour) return '${diff ~/ oneMinute}m';
  if (diff < oneDay) return '${diff ~/ oneHour}h';
  return '${diff ~/ oneDay}d';
}
