/// One visual identity for a file row, shared by the table, the grid and the
/// preview pane (方案 B, 2026-11).
///
/// The row's leading 22px block, the 类型 column label and the preview pane's
/// 类型 meta row all answer the same question — "what is this clip?" — so
/// they resolve through [fileRowVisual] instead of each growing its own
/// switch. Text clips are first-class here (they have no [FileClipKind]):
/// they get their own hue and label rather than being misfiled as 其他.
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/theme/qcopy_file_palette.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// The glyph + hue + type label one row renders.
@immutable
class FileRowVisual {
  /// Creates a row visual.
  const FileRowVisual({
    required this.icon,
    required this.color,
    required this.typeLabel,
    this.badge = '',
  });

  /// Glyph inside the rounded type block.
  final IconData icon;

  /// Type hue (also the tint source of the block).
  final Color color;

  /// Localized 类型 label (文档 / 图片 / 压缩包 / 文本 / 其他).
  final String typeLabel;

  /// Short mono label rendered INSTEAD of [icon] (uppercase extension for
  /// unclassified kinds); '' keeps the glyph.
  final String badge;
}

/// Resolves the visual identity of [item].
FileRowVisual fileRowVisual(
  RecentItem item,
  AppLocalizations l10n,
  Brightness brightness,
) {
  if (item.type == ClipItemType.text) {
    return FileRowVisual(
      icon: Icons.text_snippet_outlined,
      color: QCopyFilePalette.forCategory(brightness, FileCategoryNav.text),
      typeLabel: l10n.fileNavText,
    );
  }
  if (item.type == ClipItemType.image) {
    return FileRowVisual(
      icon: Icons.image_outlined,
      color: QCopyFilePalette.forCategory(brightness, FileCategoryNav.image),
      typeLabel: l10n.fileNavImage,
    );
  }
  final meta = FileMetadata.fromItem(item);
  final kind = meta.kind;
  return FileRowVisual(
    icon: QCopyFilePalette.iconForClipKind(kind),
    color: QCopyFilePalette.forClipKind(brightness, kind),
    typeLabel: switch (kind) {
      FileClipKind.image => l10n.fileNavImage,
      FileClipKind.document => l10n.fileListFilterDocument,
      FileClipKind.archive => l10n.fileListFilterArchive,
      FileClipKind.other => l10n.fileListFilterOther,
    },
    // Unclassified kinds carry their extension instead of a generic glyph
    // (same rule as the chat row's leading chip).
    badge: kind == FileClipKind.other ? meta.extensionBadge : '',
  );
}

/// The single-line name a row shows: the filename for file clips, the clip
/// text for text clips (newlines collapsed so a multi-line paste cannot
/// break the row layout).
String fileRowName(RecentItem item, AppLocalizations l10n) {
  final raw = clipDisplayLabel(item);
  final collapsed = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.isEmpty) {
    return item.type == ClipItemType.text ? l10n.fileNavText : 'file';
  }
  return collapsed;
}

/// Coarse relative age, localized (the same contract every file surface
/// shares — kept in ONE place so the table, the grid and the pane agree).
String fileRelativeTime(int ts, AppLocalizations l10n) {
  final diff = DateTime.now().millisecondsSinceEpoch - ts;
  if (diff < 60000) return l10n.fileListTimeJustNow;
  if (diff < 3600000) return l10n.fileListTimeMinutesAgo(diff ~/ 60000);
  if (diff < 86400000) return l10n.fileListTimeHoursAgo(diff ~/ 3600000);
  return l10n.fileListTimeDaysAgo(diff ~/ 86400000);
}
