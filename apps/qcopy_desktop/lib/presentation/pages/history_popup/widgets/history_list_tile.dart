// T-20: Clip list tile — renders one [RecentItem] in the history popup.
//
// Three visual variants dispatched by [RecentItem.type] (design spec §7.1):
//   text     → file-text icon + preview text
//   image    → thumbnail placeholder + "Image" label
//   file*    → file icon + filename (mono-md)
//
// The tile is 56 px tall, 16 px horizontal padding, 8 px vertical. It shows
// pin/delete action buttons on hover (or always when pinned). Selecting the
// tile writes the payload to the clipboard and bumps the item to the top.
//
// All strings from AppLocalizations; all visual tokens from QCopyTokens.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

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
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final brandColor =
        isLight ? QCopyColors.brandLight : QCopyColors.brandDark;
    final brandContainer =
        isLight ? QCopyColors.brandContainerLight : QCopyColors.brandContainerDark;

    final showActions = _hovered || widget.item.pinned || widget.selected;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onSelect,
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space4,
            vertical: QCopySpacing.space2,
          ),
          decoration: BoxDecoration(
            color: widget.selected
                ? brandContainer
                : _hovered
                    ? brandContainer.withValues(alpha: 0.3)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(QCopyRadius.md),
            border: widget.selected
                ? Border(
                    left: BorderSide(color: brandColor, width: 3),
                  )
                : null,
          ),
          child: Row(
            children: [
              _TypeIcon(item: widget.item),
              SizedBox(width: QCopySpacing.space3),
              Expanded(child: _Content(item: widget.item, l10n: l10n)),
              if (showActions) ...[
                _ActionButton(
                  icon: widget.item.pinned
                      ? Icons.push_pin
                      : Icons.push_pin_outlined,
                  tooltip: widget.item.pinned
                      ? l10n.historyUnpinTooltip
                      : l10n.historyPinTooltip,
                  color: widget.item.pinned ? brandColor : null,
                  onPressed: widget.onTogglePin,
                ),
                _ActionButton(
                  icon: Icons.delete_outline,
                  tooltip: l10n.historyDeleteTooltip,
                  onPressed: widget.onDelete,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Left-side type icon, dispatched by [ClipItemType] (spec §7.1).
class _TypeIcon extends StatelessWidget {
  const _TypeIcon({required this.item});

  final RecentItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fgTertiary = theme.textTheme.labelSmall?.color;

    switch (item.type) {
      case ClipItemType.text:
        return Icon(Icons.description_outlined, size: 24, color: fgTertiary);
      case ClipItemType.image:
        return Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(QCopyRadius.md),
          ),
          child: Icon(Icons.image_outlined, size: 20, color: fgTertiary),
        );
      case ClipItemType.fileSmall:
      case ClipItemType.fileLarge:
        return Icon(Icons.insert_drive_file_outlined,
            size: 24, color: fgTertiary);
    }
  }
}

/// Main content area: preview text + metadata (spec §7.1).
class _Content extends StatelessWidget {
  const _Content({required this.item, required this.l10n});

  final RecentItem item;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _primaryText,
          style: item.type == ClipItemType.fileLarge ||
                  item.type == ClipItemType.fileSmall
              ? TextStyle(
                  fontSize: QCopyTypography.monoMd,
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                  color: theme.textTheme.bodyMedium?.color,
                  fontFamily: QCopyTypography.monoFontFamily,
                )
              : theme.textTheme.titleSmall?.copyWith(height: 1.2),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          _secondaryText,
          style: theme.textTheme.bodySmall?.copyWith(height: 1.2),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  String get _primaryText {
    switch (item.type) {
      case ClipItemType.text:
        return item.payload ?? '';
      case ClipItemType.image:
        return l10n.historyImageGeneric;
      case ClipItemType.fileSmall:
      case ClipItemType.fileLarge:
        return item.payload ?? l10n.historyFileNotDownloaded;
    }
  }

  String get _secondaryText {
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
  static String _formatTime(int ms) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final diff = now - ms;
    if (diff < 60000) return 'now';
    if (diff < 3600000) return '${diff ~/ 60000}m';
    if (diff < 86400000) return '${diff ~/ 3600000}h';
    return '${diff ~/ 86400000}d';
  }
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
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(QCopyRadius.xs),
        child: Padding(
          padding: const EdgeInsets.all(QCopySpacing.space1),
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }
}
