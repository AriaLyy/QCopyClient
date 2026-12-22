// T-24 (US-T07 / UI §7.6): Immutable view-state for the desktop file list
// window.
//
// The file list view is a standalone 720×560 window that manages file-class
// clip items (file_small / file_large) with a download lifecycle:
//   not-downloaded → queued → downloading → downloaded / failed.
//
// 2026-11 方案 B (专业紧凑列表): the page gained three view options —
// [FileCategoryNav] (the sidebar's content slice), [FileSortMode] and
// [FileViewMode]. The legacy `fileItems` / `filteredFileItems` /
// `pinnedFileItems` / `recentFileItems` views are KEPT verbatim: the compact
// (phone) band still renders that single-column list, and its tests assert
// it. The new desktop surface reads [visibleItems] + [countFor].
//
// This file is pure Dart (zero Flutter dependency) so it can be unit-tested
// without a widget harness.
library;

import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Enums
// ---------------------------------------------------------------------------

/// Machine-readable download lifecycle states (UI §7.6.5).
enum DownloadStatus {
  /// File metadata received; bytes not yet downloaded.
  notDownloaded,

  /// Waiting for a download slot (max 2 parallel, UI §7.6.5).
  queued,

  /// Actively downloading bytes.
  downloading,

  /// Download complete; bytes cached locally.
  downloaded,

  /// Download failed; see [FileDownloadState.errorCode] for retry eligibility.
  failed,
}

/// Type filter chips shown in the file list toolbar (UI §7.6.3).
enum FileFilterType {
  /// All files (default).
  all,

  /// PDF, Word, text, spreadsheet — `application/pdf`, `application/msword`,
  /// `application/vnd.*`, `text/*`.
  document,

  /// PNG, JPEG, GIF, etc. — `image/*`.
  image,

  /// ZIP, RAR, 7z, tar — `application/zip`, `application/x-*compressed*`.
  archive,

  /// Anything not matching the above categories.
  other,
  ;

  /// Maps the shared file-kind taxonomy onto the filter taxonomy (identical
  /// minus the `all` pseudo-value).
  static FileFilterType fromClipKind(FileClipKind kind) => switch (kind) {
        FileClipKind.document => FileFilterType.document,
        FileClipKind.image => FileFilterType.image,
        FileClipKind.archive => FileFilterType.archive,
        FileClipKind.other => FileFilterType.other,
      };
}

// ---------------------------------------------------------------------------
// FileMetadata
// ---------------------------------------------------------------------------

// The payload codec lives in the domain (the receive paths, the own-send
// mirror and the chat all read/write it); the file list imports it here so
// its view state keeps one import for file metadata.

// ---------------------------------------------------------------------------
// FileDownloadState
// ---------------------------------------------------------------------------

/// Per-file download lifecycle snapshot (UI §7.6.5).
class FileDownloadState {
  /// Creates a download state.
  const FileDownloadState({
    required this.status,
    this.progress = 0.0,
    this.errorCode,
    this.errorMessage,
  });

  /// Current lifecycle phase.
  final DownloadStatus status;

  /// Download progress in 0.0–1.0. Only meaningful when [status] is
  /// [DownloadStatus.downloading] or [DownloadStatus.downloaded].
  final double progress;

  /// Contract §5.2 machine-readable code for failures (e.g. `NOT_FOUND`).
  final String? errorCode;

  /// Human-readable failure reason (localizable).
  final String? errorMessage;

  // -- Factory constructors ------------------------------------------------

  /// Not-downloaded initial state.
  factory FileDownloadState.notDownloaded() =>
      const FileDownloadState(status: DownloadStatus.notDownloaded);

  /// Queued state (waiting for a parallel slot).
  factory FileDownloadState.queued() =>
      const FileDownloadState(status: DownloadStatus.queued);

  /// Downloading state with [progress].
  factory FileDownloadState.downloading(double progress) =>
      FileDownloadState(status: DownloadStatus.downloading, progress: progress);

  /// Downloaded state (complete, cached locally).
  factory FileDownloadState.downloaded() =>
      const FileDownloadState(status: DownloadStatus.downloaded, progress: 1.0);

  /// Failed state with optional error details.
  factory FileDownloadState.failed({
    String? errorCode,
    String? errorMessage,
  }) =>
      FileDownloadState(
        status: DownloadStatus.failed,
        errorCode: errorCode,
        errorMessage: errorMessage,
      );

  // -- Computed ------------------------------------------------------------

  /// Whether the user can retry the download (UI §7.6.5 failure 分流).
  ///
  /// Non-retryable codes: NOT_FOUND, QUOTA_EXCEEDED, INTEGRITY_FAIL.
  /// Retryable: TIMEOUT, NETWORK_ERROR, or unknown (null errorCode).
  bool get isRetryable {
    if (status != DownloadStatus.failed) return false;
    switch (errorCode) {
      case 'NOT_FOUND':
      case 'QUOTA_EXCEEDED':
      case 'INTEGRITY_FAIL':
        return false;
      default:
        return true;
    }
  }

  /// Immutable copy with partial overrides.
  FileDownloadState copyWith({
    DownloadStatus? status,
    double? progress,
    String? errorCode,
    String? errorMessage,
    bool clearError = false,
  }) {
    return FileDownloadState(
      status: status ?? this.status,
      progress: progress ?? this.progress,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  String toString() =>
      'FileDownloadState(status: $status, progress: $progress, '
      'errorCode: $errorCode)';
}

// ---------------------------------------------------------------------------
// FileListViewState
// ---------------------------------------------------------------------------

/// Immutable view-state for the file list page (T-24).
class FileListViewState {
  /// Creates a file list state snapshot.
  FileListViewState({
    required this.items,
    this.downloadStates = const {},
    this.query = '',
    this.filter = FileFilterType.all,
    this.category = FileCategoryNav.all,
    this.sort = FileSortMode.newest,
    this.view = FileViewMode.list,
    this.isOffline = false,
    this.isLoading = false,
    this.error,
    this.focusKey,
  });

  /// All items loaded from [LocalStore.getRecent] (text + image + file).
  final List<RecentItem> items;

  /// Per-file download lifecycle states, keyed by [RecentItem.dedupHash].
  final Map<String, FileDownloadState> downloadStates;

  /// Active search query (empty = no filter).
  final String query;

  /// Active type filter chip.
  final FileFilterType filter;

  /// Active sidebar category (方案 B: 全部内容 / 图片 / 文本 / 文件 / 已收藏).
  final FileCategoryNav category;

  /// Active sort order (方案 B: 最新 / 最旧 / 大小).
  final FileSortMode sort;

  /// Active pane shape (方案 B: 列表 / 网格).
  final FileViewMode view;

  /// Whether the connection is offline (disables new downloads).
  final bool isOffline;

  /// Whether data is being (re)loaded from the store.
  final bool isLoading;

  /// Error message when the store read fails; null when healthy.
  final String? error;

  /// Dedup hash / storage key of the file to highlight on load (notification
  /// jump-to, UI §7.6.1 entry 2). Cleared after the highlight animation plays.
  final String? focusKey;

  /// Initial empty state.
  factory FileListViewState.initial() => FileListViewState(
        items: const [],
        isLoading: true,
      );

  // -- Computed views ------------------------------------------------------

  /// Only file-class items (file_small + file_large), excluding text/image.
  List<RecentItem> get fileItems => _fileItems;

  /// File items after applying [query] + [filter], ordered by serverTs DESC.
  ///
  /// Resolved once per snapshot (see [visibleItems]).
  List<RecentItem> get filteredFileItems => _filteredFiles;

  /// Pinned file items after filtering.
  List<RecentItem> get pinnedFileItems =>
      filteredFileItems.where((i) => i.pinned).toList();

  /// Non-pinned file items after filtering.
  List<RecentItem> get recentFileItems =>
      filteredFileItems.where((i) => !i.pinned).toList();

  /// The rows the current surface renders: [category] + [query] + [filter],
  /// ordered by [sort].
  ///
  /// This is the single source the desktop table, the grid and the keyboard
  /// cursor read — the three can never disagree about what "the next row"
  /// means.
  ///
  /// Resolved once per snapshot AND category, on the first read. One page
  /// build reads the row list several times plus one [countFor] per sidebar
  /// category; each read used to re-filter and re-sort (and re-lowercase
  /// every text clip's whole payload while a query was active) — the file
  /// window's twin of the 2026-12-20 phone stall.
  List<RecentItem> get visibleItems => _select(category);

  /// How many rows [category] would show under the CURRENT [query] +
  /// [filter] — so the sidebar's count badges move with the search box
  /// instead of quoting unrelated totals.
  int countFor(FileCategoryNav category) => _select(category).length;

  /// Declared byte size of one item (0 when the payload carries none).
  static int sizeOf(RecentItem item) => FileMetadata.fromItem(item).size;

  /// Sum of the declared sizes of [items] (0 when nothing declares one).
  static int totalSizeOf(Iterable<RecentItem> items) =>
      items.fold<int>(0, (sum, item) => sum + sizeOf(item));

  /// Humanized total size of [items] (null when every size is unknown).
  static String? sizeLabelOf(Iterable<RecentItem> items) =>
      formatFileClipSize(totalSizeOf(items));

  /// True when there are zero file items in the store at all.
  bool get isEmpty => fileItems.isEmpty;

  /// True when file items exist but the query/filter matches nothing.
  bool get hasNoResults => !isEmpty && filteredFileItems.isEmpty;

  /// True when the store has rows but the current category / query / filter
  /// leaves the desktop surface with nothing to render.
  bool get hasNoVisibleItems => items.isNotEmpty && visibleItems.isEmpty;

  /// Returns the download state for [dedupHash], defaulting to notDownloaded
  /// when no explicit entry exists.
  FileDownloadState downloadStateFor(String dedupHash) {
    return downloadStates[dedupHash] ?? FileDownloadState.notDownloaded();
  }

  /// Number of files currently in the [DownloadStatus.downloading] state.
  int get activeDownloadCount => downloadStates.values
      .where((s) => s.status == DownloadStatus.downloading)
      .length;

  /// Number of files in the [DownloadStatus.queued] state.
  int get queuedCount => downloadStates.values
      .where((s) => s.status == DownloadStatus.queued)
      .length;

  /// Number of files that have finished (downloaded).
  int get completedCount => downloadStates.values
      .where((s) => s.status == DownloadStatus.downloaded)
      .length;

  // -- Immutable update ----------------------------------------------------

  /// Copy with partial overrides.
  FileListViewState copyWith({
    List<RecentItem>? items,
    Map<String, FileDownloadState>? downloadStates,
    String? query,
    FileFilterType? filter,
    FileCategoryNav? category,
    FileSortMode? sort,
    FileViewMode? view,
    bool? isOffline,
    bool? isLoading,
    String? error,
    String? focusKey,
    bool clearError = false,
    bool clearFocus = false,
  }) {
    return FileListViewState(
      items: items ?? this.items,
      downloadStates: downloadStates ?? this.downloadStates,
      query: query ?? this.query,
      filter: filter ?? this.filter,
      category: category ?? this.category,
      sort: sort ?? this.sort,
      view: view ?? this.view,
      isOffline: isOffline ?? this.isOffline,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      focusKey: clearFocus ? null : (focusKey ?? this.focusKey),
    );
  }

  // -- Selection -----------------------------------------------------------

  /// The rows of [category] after the query / type filter, in [sort] order.
  List<RecentItem> _select(FileCategoryNav category) =>
      _selections[category] ??= _selectFor(category);

  List<RecentItem> _selectFor(FileCategoryNav category) {
    final q = query.trim().toLowerCase();
    var matched = items.where((item) => _matchesCategory(item, category));
    if (q.isNotEmpty) {
      matched = matched.where((item) => _matches(item, q));
    }
    // The type flyout is a FILE-kind filter (文档 / 图片 / 压缩包 / 其他):
    // text and image clips are not part of that taxonomy, so they pass
    // through it instead of being re-classified as 「其他」 and hidden.
    if (filter != FileFilterType.all) {
      matched = matched.where((item) =>
          !_isFileClip(item) ||
          FileFilterType.fromClipKind(FileMetadata.fromItem(item).kind) ==
              filter);
    }
    final sorted = matched.toList()..sort(_comparator);
    return sorted;
  }

  late final List<RecentItem> _fileItems = items
      .where((i) =>
          i.type == ClipItemType.fileLarge || i.type == ClipItemType.fileSmall)
      .toList();

  late final List<RecentItem> _filteredFiles = _filterFiles();

  List<RecentItem> _filterFiles() {
    final q = query.trim().toLowerCase();
    var matched = fileItems;
    if (q.isNotEmpty) {
      matched = matched.where((item) => _matches(item, q)).toList();
    }
    if (filter != FileFilterType.all) {
      matched = matched.where((item) {
        return FileFilterType.fromClipKind(FileMetadata.fromItem(item).kind) ==
            filter;
      }).toList();
    }
    final sorted = [...matched]
      ..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    return sorted;
  }

  /// [visibleItems] per category, memoised for this snapshot (its query,
  /// filter and sort are final, so a category's rows cannot change under it).
  final Map<FileCategoryNav, List<RecentItem>> _selections =
      <FileCategoryNav, List<RecentItem>>{};

  /// Order comparator for the active [sort].
  int Function(RecentItem, RecentItem) get _comparator => comparatorFor(sort);

  /// The order comparator of [mode] - the ONE place the three orders are
  /// defined, so the state, the notifier and a unit test cannot disagree
  /// about what the sort labels mean.
  static int Function(RecentItem, RecentItem) comparatorFor(
    FileSortMode mode,
  ) =>
      switch (mode) {
        FileSortMode.newest => (a, b) => b.serverTs.compareTo(a.serverTs),
        FileSortMode.oldest => (a, b) => a.serverTs.compareTo(b.serverTs),
        // Largest first; ties (and unknown sizes) fall back to newest.
        FileSortMode.size => (a, b) {
            final bySize = sizeOf(b).compareTo(sizeOf(a));
            return bySize != 0 ? bySize : b.serverTs.compareTo(a.serverTs);
          },
      };

  /// Whether [item] is one of the two file clip types.
  static bool _isFileClip(RecentItem item) =>
      item.type == ClipItemType.fileSmall ||
      item.type == ClipItemType.fileLarge;

  /// Whether [item] belongs to [category].
  static bool _matchesCategory(RecentItem item, FileCategoryNav category) {
    return switch (category) {
      FileCategoryNav.all => true,
      // Image clips AND image-shaped file clips — one rule for the whole
      // app (the chat bubble asks the same question).
      FileCategoryNav.image => isImageShapedClip(item),
      FileCategoryNav.text => item.type == ClipItemType.text,
      FileCategoryNav.file => _isFileClip(item),
      FileCategoryNav.favorite => item.pinned,
    };
  }

  // -- Fuzzy match ---------------------------------------------------------

  /// Tests whether [item] matches the lowercased query [q].
  ///
  /// Searches across filename, mime, source-device and (for text clips) the
  /// payload itself (UI §7.6.4 search).
  static bool _matches(RecentItem item, String q) {
    // A text clip has no real filename/mime: [FileMetadata.fromItem]'s
    // fallback filename for a plain payload is (a tail of) the payload
    // itself, so the meta checks would lowercase 400k chars only to match
    // what the haystack already covers — clipDisplayLabel passes a text
    // payload through untouched, so the haystack IS the payload lowercased.
    if (item.type == ClipItemType.text) {
      final device = item.sourceDevice?.toLowerCase() ?? '';
      return device.contains(q) || clipSearchHaystack(item).contains(q);
    }
    final meta = FileMetadata.fromItem(item);
    if (meta.filename.toLowerCase().contains(q)) return true;
    if (meta.mime.toLowerCase().contains(q)) return true;
    final device = item.sourceDevice?.toLowerCase() ?? '';
    if (device.contains(q)) return true;
    // Every non-text payload (a file's metadata JSON, an image's storage
    // key) is a short string — lowercasing it per snapshot is fine.
    return (item.payload ?? '').toLowerCase().contains(q);
  }
}
