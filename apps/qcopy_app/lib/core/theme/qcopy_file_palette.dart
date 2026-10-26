/// One colour board for the file surfaces (方案 B 「专业紧凑列表」, 2026-11).
///
/// 方案 B asks for a type-coloured 22px rounded glyph block per row
/// (图片 = 蓝 / 文档 = 琥珀 / 文本 = 青绿) plus a light selection wash with a
/// 2px accent bar. The pre-existing [QCopyColors.fileKind] board encodes a
/// DIFFERENT mapping (文档 blue / 图片 violet) and is still consumed by the
/// chat and history rows, so the file page cannot simply switch it.
///
/// Every constant a file surface needs lives HERE: no widget in
/// `features/files/**` may inline a hex literal or a magic dimension
/// (AC-T25-3). Light/dark pairs only — surfaces resolve through
/// [Brightness], never through `Theme.of` internals.
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/file_clip_kind.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';

/// File-type colour board + the file page's layout constants.
abstract final class QCopyFilePalette {
  // -- Type hues ----------------------------------------------------------
  // Chosen against the status set (green / amber / red) so a type block never
  // reads as a status: image blue, document amber, text teal, archive orange.
  // Each pair clears 3:1 as a UI glyph on its own surface in both modes.

  /// Images — light mode (blue-600).
  static const Color imageLight = Color(0xFF2563EB);

  /// Images — dark mode (blue-400).
  static const Color imageDark = Color(0xFF60A5FA);

  /// Documents — light mode (amber-700, also 4.5:1 as text).
  static const Color documentLight = Color(0xFFB45309);

  /// Documents — dark mode (amber-400).
  static const Color documentDark = Color(0xFFFBBF24);

  /// Text clips — light mode (teal-700).
  static const Color textLight = Color(0xFF0F766E);

  /// Text clips — dark mode (teal-400).
  static const Color textDark = Color(0xFF2DD4BF);

  /// Archives — light mode (orange-600).
  static const Color archiveLight = Color(0xFFEA580C);

  /// Archives — dark mode (orange-400).
  static const Color archiveDark = Color(0xFFFB923C);

  /// Anything unclassified — light mode (neutral secondary).
  static const Color otherLight = QCopyColors.fgSecondaryLight;

  /// Anything unclassified — dark mode.
  static const Color otherDark = QCopyColors.fgSecondaryDark;

  // -- Layout constants ---------------------------------------------------

  /// Edge length of the row's rounded type block (方案 B: 22px).
  static const double kindBlockSize = 22;

  /// Corner radius of that block.
  static const double kindBlockRadius = 6;

  /// Glyph size inside the 22px block.
  static const double kindGlyphSize = 14;

  /// The bigger glyph block the grid card and the preview pane use.
  static const double kindBlockSizeLarge = 40;

  /// Width of the leading accent bar on the selected row (方案 B: 2px).
  static const double selectionBarWidth = 2;

  /// Width of the docked preview / detail pane (2026-11: 480 — the picture
  /// preview needed twice the 方案 B column).
  static const double previewPaneWidth = 480;

  /// Fallback column on a page too narrow to spare 480 from the list.
  static const double previewPaneCompactWidth = 240;

  /// Smallest width the list may keep while a pane is docked.
  static const double previewPaneMinListWidth = 360;

  /// Page width at or above which the preview pane is docked.
  static const double previewPaneBreakpoint = 640;

  /// Docked pane width for a page of [pageWidth] — 0 renders no pane.
  ///
  /// The 480 column only when the list still clears [previewPaneMinListWidth]
  /// without it; the 240 compact column above the docking breakpoint.
  static double previewPaneWidthFor(double pageWidth) {
    if (pageWidth < previewPaneBreakpoint) return 0;
    if (pageWidth - previewPaneWidth >= previewPaneMinListWidth) {
      return previewPaneWidth;
    }
    return previewPaneCompactWidth;
  }

  /// List width below which the 类型 column is dropped (the name cell needs
  /// the room more than a redundant type label).
  static const double typeColumnBreakpoint = 420;

  /// Height of the table's header row (方案 B's compact header).
  static const double headerHeight = 34;

  /// Height of one table row.
  static const double rowHeight = 40;

  /// Maximum card width of the grid view.
  static const double gridCardMaxWidth = 150;

  /// Height of one grid card (thumbnail + two label lines).
  static const double gridCardHeight = 132;

  /// Height of the grid card's thumbnail area.
  static const double gridThumbHeight = 84;

  // -- Resolution ---------------------------------------------------------

  /// Type colour of a file clip kind.
  static Color forClipKind(Brightness brightness, FileClipKind kind) {
    final isLight = brightness == Brightness.light;
    return switch (kind) {
      FileClipKind.image => isLight ? imageLight : imageDark,
      FileClipKind.document => isLight ? documentLight : documentDark,
      FileClipKind.archive => isLight ? archiveLight : archiveDark,
      FileClipKind.other => isLight ? otherLight : otherDark,
    };
  }

  /// Type colour of a sidebar category (文本 clips have no [FileClipKind]).
  static Color forCategory(Brightness brightness, FileCategoryNav category) {
    final isLight = brightness == Brightness.light;
    return switch (category) {
      FileCategoryNav.all => isLight ? otherLight : otherDark,
      FileCategoryNav.image => isLight ? imageLight : imageDark,
      FileCategoryNav.text => isLight ? textLight : textDark,
      FileCategoryNav.file => isLight ? documentLight : documentDark,
      FileCategoryNav.favorite => isLight ? archiveLight : archiveDark,
    };
  }

  /// Glyph of a file clip kind.
  static IconData iconForClipKind(FileClipKind kind) => switch (kind) {
        FileClipKind.image => Icons.image_outlined,
        FileClipKind.document => Icons.description_outlined,
        FileClipKind.archive => Icons.folder_zip_outlined,
        FileClipKind.other => Icons.insert_drive_file_outlined,
      };

  /// Glyph of a sidebar category.
  static IconData iconForCategory(FileCategoryNav category) => switch (category) {
        FileCategoryNav.all => Icons.inbox_outlined,
        FileCategoryNav.image => Icons.image_outlined,
        FileCategoryNav.text => Icons.text_snippet_outlined,
        FileCategoryNav.file => Icons.folder_open_outlined,
        FileCategoryNav.favorite => Icons.star_border,
      };

  /// Fill of the selected row / card (方案 B: 浅蓝背景).
  static Color selectionFill(Brightness brightness) =>
      brightness == Brightness.light
          ? QCopyColors.accentSoftLight
          : QCopyColors.accentSoftDark;

  /// Fill of the hovered row / card (a whisper of the accent).
  static Color hoverFill(Brightness brightness) => QCopyColors.brandLight
      .withValues(alpha: brightness == Brightness.light ? 0.05 : 0.09);

  /// Backdrop of the preview area — LIGHT on purpose: the old pane filled
  /// the picture's letterbox with near-black, which read as a void.
  static Color previewSurface(Brightness brightness) =>
      brightness == Brightness.light
          ? QCopyColors.surfaceContainerLowLight
          : QCopyColors.surfaceContainerLowDark;
}
