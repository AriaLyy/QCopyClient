// T-24 (US-T07 / UI §7.6): Riverpod providers for the desktop file list.
//
// Wires the file list page to its dependencies:
//   [fileListLocalStoreProvider]  — LocalStore (T-15), override point. Reuses
//                                   the same LocalStore as the history popup.
//   [fileDownloadServiceProvider] — abstract download seam (wraps
//                                   FileDownloader from T-12).
//   [fileListNotifierProvider]    — AsyncNotifier managing file list state,
//                                   download lifecycle, search/filter debounce.
//
// This file imports flutter_riverpod (presentation layer dependency).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_desktop/presentation/pages/file_list/download_concurrency_controller.dart';
import 'package:qcopy_desktop/presentation/pages/file_list/file_list_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Maximum number of concurrent downloads (UI §7.6.5).
const int kMaxConcurrentDownloads = 2;

/// Debounce window for search input (UI §7.6.4: 200ms).
const Duration kFileSearchDebounce = Duration(milliseconds: 200);

/// Maximum number of recent items loaded.
const int kFileListLoadLimit = 200;

// ---------------------------------------------------------------------------
// DI seams
// ---------------------------------------------------------------------------

/// Provides the [LocalStore] for the file list page.
///
/// Reuses [localStoreProvider] from history_popup (T-20) — both pages share
/// the same underlying SQLite store. Declared separately so tests can override
/// independently.
final fileListLocalStoreProvider = Provider<LocalStore>((ref) {
  throw UnimplementedError(
    'fileListLocalStoreProvider must be overridden with a LocalStore.',
  );
});

/// Abstract single-file download seam.
///
/// Production wraps [FileDownloader] from T-12; tests inject a fake to avoid
/// real WS/REST I/O. Progress is reported as 0.0–1.0.
abstract class FileDownloadService {
  /// Downloads the blob identified by [storageKey].
  ///
  /// Calls [onProgress] with values in 0.0–1.0 as chunks arrive. Throws on
  /// failure (FileNotFoundException, QuotaExceededException,
  /// FileIntegrityException, TimeoutException, etc.).
  Future<void> download({
    required String storageKey,
    required void Function(double progress) onProgress,
  });
}

/// Production wrapper that delegates to [FileDownloader].
///
/// Wiring (transport + REST signer + base URI) is completed at app bootstrap;
/// until then this provider throws.
final fileDownloadServiceProvider = Provider<FileDownloadService>((ref) {
  throw UnimplementedError(
    'fileDownloadServiceProvider must be overridden with a FileDownloadService.',
  );
});

// ---------------------------------------------------------------------------
// FileListNotifier
// ---------------------------------------------------------------------------

/// Manages the file list page state (T-24).
///
/// Responsibilities:
///   * **load** — reads recent items from [LocalStore.getRecent], filtering
///     to file-class items only (file_small + file_large). Per AC-T24-1,
///     loading does NOT trigger any downloads.
///   * **search** — applies a local fuzzy query with a 200ms debounce.
///   * **startDownload** — enqueues a download through the concurrency
///     controller (max 2 parallel, same-key serial).
///   * **cancelDownload** — removes a queued download.
///   * **retryDownload** — re-enqueues a failed download if retryable.
///   * **togglePin / delete** — persists mutations to the store.
///   * **setFocusKey** — stores the notification-jump target for highlighting.
class FileListNotifier extends AsyncNotifier<FileListViewState> {
  Timer? _debounceTimer;
  String _pendingQuery = '';
  late final DownloadConcurrencyController _concurrency;

  @override
  Future<FileListViewState> build() async {
    _concurrency = DownloadConcurrencyController(
      maxConcurrent: kMaxConcurrentDownloads,
      downloadFn: _executeDownload,
      onError: _onDownloadError,
    );
    ref.onDispose(() {
      _debounceTimer?.cancel();
      _concurrency.dispose();
    });
    return _load(FileListViewState.initial());
  }

  // -- Load ---------------------------------------------------------------

  Future<FileListViewState> _load(FileListViewState prev) async {
    final store = ref.read(fileListLocalStoreProvider);
    try {
      final items = await store.getRecent(kFileListLoadLimit);
      return FileListViewState(
        items: items,
        query: prev.query,
        filter: prev.filter,
        isOffline: prev.isOffline,
        isLoading: false,
        focusKey: prev.focusKey,
      );
    } catch (e) {
      return FileListViewState(
        items: const [],
        query: prev.query,
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  /// (Re)loads recent items from the store.
  Future<void> refresh() async {
    final prev = state.valueOrNull;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _load(prev ?? const FileListViewState(items: [])));
  }

  // -- Search / filter ----------------------------------------------------

  /// Sets the search query, debounced by [kFileSearchDebounce].
  void setQuery(String query) {
    _pendingQuery = query;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(kFileSearchDebounce, () {
      final current = state.valueOrNull;
      if (current != null) {
        state = AsyncData(current.copyWith(query: _pendingQuery));
      }
    });
  }

  /// Sets the type filter chip (immediate, no debounce).
  void setFilter(FileFilterType filter) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(filter: filter));
    }
  }

  // -- Download lifecycle -------------------------------------------------

  /// Resolves the storage_key for a [dedupHash].
  ///
  /// For file_large, dedupHash == storage_key (sha256). For file_small, the
  /// bytes are inlined so no download is needed.
  String? _storageKeyFor(String dedupHash) {
    final current = state.valueOrNull;
    if (current == null) return null;
    final item = current.items.firstWhere(
      (i) => i.dedupHash == dedupHash,
      orElse: () => const RecentItem(
        dedupHash: '',
        type: ClipItemType.text,
        serverTs: 0,
        clientTs: 0,
      ),
    );
    if (item.dedupHash.isEmpty) return null;
    final meta = FileMetadata.decodePayload(item.payload);
    return meta?.storageKey ?? dedupHash;
  }

  /// Starts a download for the file identified by [dedupHash] (AC-T24-2).
  ///
  /// No-op if the file is already downloaded, actively downloading, or queued
  /// (same-key serial). file_small items are inlined and never need download.
  void startDownload(String dedupHash) {
    final current = state.valueOrNull;
    if (current == null) return;

    // Already downloaded → skip (AC-T24-3).
    final dlState = current.downloadStateFor(dedupHash);
    if (dlState.status == DownloadStatus.downloaded) return;
    if (dlState.status == DownloadStatus.downloading) return;
    if (dlState.status == DownloadStatus.queued) return;

    // Resolve storage key.
    final storageKey = _storageKeyFor(dedupHash);
    if (storageKey == null) return;

    // Mark as queued in state.
    state = AsyncData(current.copyWith(
      downloadStates: {
        ...current.downloadStates,
        dedupHash: FileDownloadState.queued(),
      },
    ));

    // Enqueue with progress callback.
    _concurrency.enqueue(
      storageKey,
      onProgress: (progress) {
        _updateDownloadState(dedupHash, FileDownloadState.downloading(progress));
      },
    );
  }

  /// Cancels a queued download (AC-T24-2).
  void cancelDownload(String dedupHash) {
    final storageKey = _storageKeyFor(dedupHash);
    if (storageKey != null) {
      _concurrency.cancel(storageKey);
    }
    _updateDownloadState(
        dedupHash, FileDownloadState.notDownloaded());
  }

  /// Retries a failed download if the error is retryable (AC-T24-3/4).
  void retryDownload(String dedupHash) {
    final current = state.valueOrNull;
    if (current == null) return;
    final dlState = current.downloadStateFor(dedupHash);
    if (!dlState.isRetryable) return;
    startDownload(dedupHash);
  }

  /// The actual download function passed to the concurrency controller.
  ///
  /// Maps typed exceptions to error codes (AC-T24-4) and updates state on
  /// success/failure.
  Future<void> _executeDownload(
    String storageKey,
    void Function(double) onProgress,
  ) async {
    final dedupHash = _dedupHashForStorageKey(storageKey);
    if (dedupHash == null) return;

    final service = ref.read(fileDownloadServiceProvider);
    try {
      await service.download(
        storageKey: storageKey,
        onProgress: onProgress,
      );
      _updateDownloadState(dedupHash, FileDownloadState.downloaded());
    } on FileNotFoundException {
      _updateDownloadState(
        dedupHash,
        FileDownloadState.failed(
          errorCode: 'NOT_FOUND',
          errorMessage: 'File not found on hub',
        ),
      );
    } on QuotaExceededException {
      _updateDownloadState(
        dedupHash,
        FileDownloadState.failed(
          errorCode: 'QUOTA_EXCEEDED',
          errorMessage: 'Storage quota exceeded',
        ),
      );
    } on FileIntegrityException {
      _updateDownloadState(
        dedupHash,
        FileDownloadState.failed(
          errorCode: 'INTEGRITY_FAIL',
          errorMessage: 'File integrity check failed',
        ),
      );
    } on TimeoutException {
      _updateDownloadState(
        dedupHash,
        FileDownloadState.failed(
          errorCode: 'TIMEOUT',
          errorMessage: 'Download timed out',
        ),
      );
    } catch (e) {
      _updateDownloadState(
        dedupHash,
        FileDownloadState.failed(
          errorCode: 'NETWORK_ERROR',
          errorMessage: e.toString(),
        ),
      );
    }
  }

  /// Error callback from the concurrency controller (for downloads that throw
  /// outside the typed-exception path — defensive).
  void _onDownloadError(String storageKey, Object error) {
    final dedupHash = _dedupHashForStorageKey(storageKey);
    if (dedupHash == null) return;
    // State is already set by _executeDownload's catch block. This callback
    // is for unexpected errors that bypass the typed catch.
  }

  String? _dedupHashForStorageKey(String storageKey) {
    final current = state.valueOrNull;
    if (current == null) return null;
    // dedupHash == storageKey for file_large (sha256 content addressing).
    final direct = current.items
        .where((i) => i.dedupHash == storageKey)
        .firstOrNull;
    if (direct != null) return direct.dedupHash;
    // Fall back to decoding payload.
    for (final item in current.items) {
      final meta = FileMetadata.decodePayload(item.payload);
      if (meta?.storageKey == storageKey) return item.dedupHash;
    }
    return null;
  }

  void _updateDownloadState(String dedupHash, FileDownloadState dlState) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(
      downloadStates: {
        ...current.downloadStates,
        dedupHash: dlState,
      },
    ));
  }

  // -- Focus (AC-T24-5) ---------------------------------------------------

  /// Sets the file to highlight after load (notification jump-to).
  void setFocusKey(String dedupHash) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(focusKey: dedupHash));
    }
  }

  /// Clears the focus key (called after the highlight animation finishes).
  void clearFocusKey() {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(clearFocus: true));
    }
  }

  // -- PIN / delete -------------------------------------------------------

  /// Toggles the pinned flag on a file item and persists.
  Future<void> togglePin(RecentItem item) async {
    final store = ref.read(fileListLocalStoreProvider);
    final updated = item.copyWith(pinned: !item.pinned);
    await store.upsert(updated);

    final current = state.valueOrNull;
    if (current != null) {
      final newItems = current.items.map((i) {
        return i.dedupHash == updated.dedupHash ? updated : i;
      }).toList();
      state = AsyncData(current.copyWith(items: newItems, clearError: true));
    }
  }

  /// Deletes a file item from store and state.
  Future<void> delete(RecentItem item) async {
    final store = ref.read(fileListLocalStoreProvider);
    await store.delete(item.dedupHash);

    final current = state.valueOrNull;
    if (current != null) {
      final newItems = current.items
          .where((i) => i.dedupHash != item.dedupHash)
          .toList();
      state = AsyncData(current.copyWith(items: newItems, clearError: true));
    }
  }
}

/// The file list notifier provider consumed by [FileListPage].
final fileListNotifierProvider =
    AsyncNotifierProvider<FileListNotifier, FileListViewState>(
  FileListNotifier.new,
);
