/// View options of the file page (方案 B 「专业紧凑列表」, 2026-11).
///
/// Three orthogonal knobs the desktop/tablet file page owns:
///
///   * [FileCategoryNav] — which slice of the clip ledger the rail's
///     文件 sub-items narrow the list to (全部内容 / 图片 / 文本 / 文件);
///     已收藏 is a rail tab of its own since 2026-12 and rides the
///     /favorites route instead — see [FileCategoryNav.favorite];
///   * [FileSortMode]    — the order of the list (最新 / 最旧 / 大小);
///   * [FileViewMode]    — the middle pane's shape (列表 / 网格).
///
/// Pure Dart (zero Flutter import) so the view state, the notifier and the
/// widget layer can all reference the same vocabulary — and so a test can
/// assert the option sets without a widget harness.
library;

/// The content categories of the file page (the rail's 文件 sub-items).
///
/// The taxonomy is by CLIP SHAPE (what the row renders as), not by the
/// file-kind taxonomy ([FileClipKind]): 图片 covers image clips and
/// image-shaped file clips alike, 文本 covers text clips, 文件 covers the
/// two file clip types, 已收藏 is the pinned slice of everything.
enum FileCategoryNav {
  /// Every clip in the ledger.
  all,

  /// Image clips and image-shaped file clips.
  image,

  /// Text clips.
  text,

  /// file_small + file_large clips.
  file,

  /// Pinned clips (the 收藏 flag is the pin flag — one concept, one word).
  ///
  /// NOT one of [navOrder]: since 2026-12 已收藏 is a rail tab of its own —
  /// the /favorites route fixes the list page's slice to this value.
  favorite;

  /// Stable order the rail renders the categories in.
  static const List<FileCategoryNav> navOrder = [
    FileCategoryNav.all,
    FileCategoryNav.image,
    FileCategoryNav.text,
    FileCategoryNav.file,
  ];
}

/// Sort order of the list / grid.
enum FileSortMode {
  /// Newest first (serverTs DESC) — the default.
  newest,

  /// Oldest first (serverTs ASC).
  oldest,

  /// Largest first (declared byte size DESC; ties fall back to newest).
  size;

  /// The order the sort flyout lists them in.
  static const List<FileSortMode> menuOrder = [
    FileSortMode.newest,
    FileSortMode.oldest,
    FileSortMode.size,
  ];
}

/// Rendering mode of the middle pane.
enum FileViewMode {
  /// The multi-column compact table (方案 B default).
  list,

  /// The thumbnail grid (reuses the preview store's bytes).
  grid;
}
