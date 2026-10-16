// T-24 (US-T07 / UI §7.6): Immutable view-state for the desktop file list
// window.
//
// The file list view is a standalone 720×560 window that manages file-class
// clip items (file_small / file_large) with a download lifecycle:
//   not-downloaded → queued → downloading → downloaded / failed.
//
// This file is pure Dart (zero Flutter dependency) so it can be unit-tested
// without a widget harness.
library;

import 'package:qcopy_app/domain/usecases/file_clip_kind.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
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
  const FileListViewState({
    required this.items,
    this.downloadStates = const {},
    this.query = '',
    this.filter = FileFilterType.all,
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
  factory FileListViewState.initial() => const FileListViewState(
        items: [],
        isLoading: true,
      );

  // -- Computed views ------------------------------------------------------

  /// Only file-class items (file_small + file_large), excluding text/image.
  List<RecentItem> get fileItems {
    return items
        .where((i) =>
            i.type == ClipItemType.fileLarge ||
            i.type == ClipItemType.fileSmall)
        .toList();
  }

  /// File items after applying [query] + [filter], ordered by serverTs DESC.
  List<RecentItem> get filteredFileItems {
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

  /// Pinned file items after filtering.
  List<RecentItem> get pinnedFileItems =>
      filteredFileItems.where((i) => i.pinned).toList();

  /// Non-pinned file items after filtering.
  List<RecentItem> get recentFileItems =>
      filteredFileItems.where((i) => !i.pinned).toList();

  /// True when there are zero file items in the store at all.
  bool get isEmpty => fileItems.isEmpty;

  /// True when file items exist but the query/filter matches nothing.
  bool get hasNoResults => !isEmpty && filteredFileItems.isEmpty;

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
      isOffline: isOffline ?? this.isOffline,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      focusKey: clearFocus ? null : (focusKey ?? this.focusKey),
    );
  }

  // -- Fuzzy match ---------------------------------------------------------

  /// Tests whether [item] matches the lowercased query [q].
  ///
  /// Searches across filename, mime, and source-device (UI §7.6.4 search).
  static bool _matches(RecentItem item, String q) {
    final meta = FileMetadata.fromItem(item);
    if (meta.filename.toLowerCase().contains(q)) return true;
    if (meta.mime.toLowerCase().contains(q)) return true;
    final device = item.sourceDevice?.toLowerCase() ?? '';
    if (device.contains(q)) return true;
    return false;
  }
}
