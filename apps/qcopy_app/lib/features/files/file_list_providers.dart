// T-24 (US-T07 / UI §7.6): Riverpod providers for the desktop file list.
//
// Wires the file list page to its dependencies:
//   [fileListLocalStoreProvider]  — LocalStore (T-15), override point. Reuses
//                                   the same LocalStore as the history popup.
//   [fileDownloadServiceProvider] — abstract download seam, bound to the
//                                   shared REST download engine (the same
//                                   Range/resume implementation the mobile
//                                   assistant drives).
//   [fileListNotifierProvider]    — AsyncNotifier managing file list state,
//                                   download lifecycle, search/filter debounce.
//
// This file imports flutter_riverpod (presentation layer dependency).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/app_startup.dart' show startupAppliedProvider;
import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/domain/usecases/toggle_favorite.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show
        SessionPinChannel,
        mobileDownloadCacheBaseDirProvider,
        mobileDownloadDepsProvider;
import 'package:qcopy_app/features/files/download_concurrency_controller.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_app/platform/shared/rest_download_engine.dart';
import 'package:qcopy_app/services/clip_ledger.dart' show ClipLanded;
import 'package:qcopy_sync/qcopy_sync.dart';

/// Maximum number of concurrent downloads (UI §7.6.5).
const int kMaxConcurrentDownloads = 2;

/// Debounce window for search input (UI §7.6.4: 200ms).
const Duration kFileSearchDebounce = Duration(milliseconds: 200);

/// Maximum number of recent items loaded.
const int kFileListLoadLimit = 200;

/// The file currently shown in the preview popup (dedup hash), or null when
/// the popup is closed (P0-5). Pure UI selection state — the page is the only
/// writer, the table / popup / column layout read it.
///
/// autoDispose ON PURPOSE: the selection is page-scoped. Leaving the file
/// page (a tab switch disposes the route) resets it, so the popup never
/// reopens on the next visit — and the page never has to write provider
/// state from `dispose`, which asserts (its own element is already defunct).
final filePreviewSelectionProvider =
    StateProvider.autoDispose<String?>((ref) => null);

// ---------------------------------------------------------------------------
// DI seams
// ---------------------------------------------------------------------------

/// Provides the [LocalStore] for the file list page.
///
/// Reuses [localStoreProvider] from history_popup (T-20) — both pages share
/// the same underlying SQLite store. Declared separately so tests can override
/// independently.
final fileListLocalStoreProvider = Provider<LocalStore>((ref) {
  return ref.watch(localStoreProvider);
});

/// The file list's LocalStore, tolerant of the startup race (B1 root fix).
///
/// The rail mounts [fileListNotifierProvider] the moment the shell builds —
/// often BEFORE the T-37 bootstrap has opened the store (the sync seam still
/// throws its not-loaded [StateError] then). The notifier's plain `ref.read`
/// turned that first failed read into a permanent 「本地数据读取失败」 that
/// only a manual retry cleared — the data source was fine all along, only
/// the first load raced the bootstrap. This provider AWAITS the store:
///
///   * Overrides (tests bind the fake store here): resolves straight through
///     [fileListLocalStoreProvider].
///   * Production, bootstrap in flight: pends — the watches below re-run
///     this build the moment the store slot fills, which re-runs the
///     awaiting notifier build (no timer, no polling, no error flash).
///   * Production, startup applied with NO store (unpaired / opener
///     failure): throws — the honest retryable error state, as before.
final fileListStoreReadyProvider = FutureProvider<LocalStore>((ref) async {
  try {
    return ref.watch(fileListLocalStoreProvider);
  } on Object {
    // Store seam not loaded yet (T-37 bootstrap in flight) — wait below.
  }
  final slot = ref.watch(loadedLocalStoreProvider);
  final applied = ref.watch(startupAppliedProvider);
  if (slot != null) return slot;
  if (applied) {
    // Typed so the page can branch: unpaired desktop is a supported state
    // (pairing CTA), a genuinely broken db keeps the retryable error.
    throw StoreUnavailableError(
      'QCopy: local store unavailable (unpaired or bootstrap open failed)',
      unpaired: true,
    );
  }
  // Bootstrap still running: pend. The two watches above re-run this build
  // (and the awaiting notifier build with it) when the slot fills or the
  // startup gate applies, so this future only ever ends via a rebuild —
  // it is abandoned, never errored, keeping the awaiter in AsyncLoading.
  await Completer<void>().future;
  // Unreachable: the pend above never completes of its own.
  throw StateError('fileListStoreReadyProvider: rebuild dropped the await');
});

// ---------------------------------------------------------------------------
// DI seams: hub PIN / DELETE control messages (#8 / #9)
// ---------------------------------------------------------------------------

/// Outbound control channel for the file list's pin/delete sends, bound to
/// the live session's raw envelope send (same seam as the assistant page).
///
/// Resolving this while unpaired throws (progressive degradation) — the
/// notifier catches and keeps the mutation local.
final fileListControlChannelProvider = Provider<PinChannel>((ref) {
  return SessionPinChannel(ref.watch(syncSessionProvider));
});

/// Hub DELETE envelope sender (#8: this list used to delete locally only).
final fileListDeleteItemProvider = Provider<DeleteItem>(
    (ref) => DeleteItem(channel: ref.watch(fileListControlChannelProvider)));

/// T-14: local-first favorite toggle bound to THIS list's store slot
/// (production resolves to the same app store; tests bind their fake here).
final fileListToggleFavoriteProvider = Provider<ToggleFavorite>((ref) =>
    ToggleFavorite(
      localStore: ref.watch(fileListLocalStoreProvider),
      ledger: ref.watch(clipLedgerProvider),
    ));

/// T-13: local-first deletion bound to the same slot.
final fileListRemoveItemProvider = Provider<RemoveItem>((ref) => RemoveItem(
      localStore: ref.watch(fileListLocalStoreProvider),
      ledger: ref.watch(clipLedgerProvider),
    ));

/// Abstract single-file download seam.
///
/// Production delegates to the shared [RestDownloadEngine]; tests inject a
/// fake to avoid real WS/REST I/O. Progress is reported as 0.0–1.0.
abstract class FileDownloadService {
  /// Downloads the blob identified by [storageKey].
  ///
  /// [expectedBytes] is the size declared by the clip metadata — the
  /// engine's independent upper bound (see [RestDownloadEngine.download]).
  ///
  /// Calls [onProgress] with values in 0.0–1.0 as chunks arrive. Throws on
  /// failure (FileNotFoundException, QuotaExceededException,
  /// FileIntegrityException, TimeoutException, etc.).
  Future<void> download({
    required String storageKey,
    int? expectedBytes,
    required void Function(double progress) onProgress,
  });
}

/// Production [FileDownloadService]: thin adapter over the SHARED REST
/// download engine ([RestDownloadEngine]) — the same progress-bearing
/// Range/resume implementation the mobile assistant's
/// [KernelMobileDownloadService] drives on its REST path.
///
/// Fault-isolated like the rest of the DI graph: construction touches no
/// collaborator, so the page renders pre-pairing (AC-T35-1 — nothing runs
/// on list load). The heavy collaborators resolve LAZILY per attempt via
/// [mobileDownloadDepsProvider] — while offline that throws a
/// [StateError], which [FileListNotifier._executeDownload] maps to a
/// retryable NETWORK_ERROR failure, never a crash.
class RestEngineFileDownloadService implements FileDownloadService {
  /// Creates the adapter.
  ///
  /// [resolveDeps] / [resolveCache] are invoked once per download attempt.
  RestEngineFileDownloadService({
    required RestDownloadDeps Function() resolveDeps,
    required DownloadCacheStore Function() resolveCache,
    Sha256Hasher hasher = const Sha256Hasher(),
    this.chunkBytes = 48 * 1024,
  })  : _resolveDeps = resolveDeps,
        _resolveCache = resolveCache,
        _hasher = hasher;

  final RestDownloadDeps Function() _resolveDeps;
  final DownloadCacheStore Function() _resolveCache;
  final Sha256Hasher _hasher;

  /// Raw bytes per REST Range page (mirrors the kernel downloader default).
  final int chunkBytes;

  @override
  Future<void> download({
    required String storageKey,
    int? expectedBytes,
    required void Function(double progress) onProgress,
  }) async {
    // Resolved lazily — throws offline → retryable failure upstream.
    final deps = _resolveDeps();
    final engine = RestDownloadEngine(
      http: deps.http,
      signer: deps.signer,
      keystore: deps.keystore,
      baseRestUri: deps.baseRestUri,
      hasher: _hasher,
      cache: _resolveCache(),
      chunkBytes: chunkBytes,
    );
    var lastEmitted = 0.0;
    await engine.download(
      storageKey: storageKey,
      expectedBytes: expectedBytes,
      // Real fractions only (received / total): ticks without a total from
      // the first page are indeterminate and stay unreported.
      onProgress: (received, total) {
        if (total == null || total <= 0) return;
        final fraction = (received / total).clamp(0.0, 1.0).toDouble();
        if (fraction == lastEmitted) return;
        lastEmitted = fraction;
        onProgress(fraction);
      },
    );
    // Completed (or cache hit) — always land on exactly 1.0.
    if (lastEmitted != 1.0) onProgress(1.0);
  }
}

/// Desktop `/files` download seam bound to the shared engine (lazy deps).
final fileDownloadServiceProvider = Provider<FileDownloadService>((ref) {
  return RestEngineFileDownloadService(
    resolveDeps: () {
      final deps = ref.read(mobileDownloadDepsProvider);
      return RestDownloadDeps(
        http: deps.http,
        signer: deps.signer,
        keystore: deps.keystore,
        baseRestUri: deps.baseRestUri,
      );
    },
    resolveCache: () => DownloadCacheStore(
      resolveBaseDir: () async =>
          await ref.read(mobileDownloadCacheBaseDirProvider)(),
    ),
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
  // Nullable + lazily assigned: the build re-runs when the ledger's store
  // slot fills (the Bug 7 live-feed dependency) — a late final would throw
  // LateInitializationError on the second pass. The controller survives
  // re-runs (??= keeps the live queue); dispose clears it.
  DownloadConcurrencyController? _concurrency;

  @override
  Future<FileListViewState> build() async {
    _concurrency ??= DownloadConcurrencyController(
      maxConcurrent: kMaxConcurrentDownloads,
      downloadFn: _executeDownload,
      onError: _onDownloadError,
    );
    ref.onDispose(() {
      _debounceTimer?.cancel();
      _concurrency?.dispose();
      _concurrency = null;
    });
    // Bug 7 (2026-10): live feed — a clip landing while the page is open (the
    // watcher's OWN upload, a received broadcast) joins the list in place; it
    // used to reach the chat page only, so an uploaded zip never showed up
    // here. The ledger has already persisted it, the merge is display-only.
    final ledger = ref.watch(clipLedgerProvider);
    final ledgerSub = ledger.stream.listen(_onLedgerClip);
    // T-14: favorite changes (local toggle, hub answer, remote change) and
    // removals follow every open surface in the same frame.
    final favSub = ledger.favorites.listen(_onFavoriteChanged);
    final rmSub = ledger.removals.listen(_onFavoriteRemoved);
    ref.onDispose(() {
      unawaited(ledgerSub.cancel());
      unawaited(favSub.cancel());
      unawaited(rmSub.cancel());
    });
    // B1 root fix: AWAIT the store (watch, not read). The rail mounts this
    // notifier before the T-37 bootstrap opens the store; awaiting the
    // ready seam keeps the state in AsyncLoading (skeleton, rail count 0)
    // until the store arrives, then the watch dependency re-runs this build
    // and the load succeeds on its own — no manual retry, no pinned error.
    await ref.watch(fileListStoreReadyProvider.future);
    return _load(FileListViewState.initial());
  }

  // -- Load ---------------------------------------------------------------

  /// Bug 7: file-class clips only — text/image clips belong to the chat
  /// list, never to this one. Merged newest-first (the store's getRecent
  /// order); download states ride along untouched.
  void _onLedgerClip(ClipLanded landed) {
    final item = landed.item;
    if (item.type != ClipItemType.fileSmall &&
        item.type != ClipItemType.fileLarge) {
      return;
    }
    final current = state.valueOrNull;
    if (current == null) return;
    final items = [...current.items];
    final idx = items.indexWhere((i) => i.dedupHash == item.dedupHash);
    if (idx >= 0) {
      items[idx] = item;
    } else {
      items.add(item);
    }
    items.sort((a, b) => b.serverTs.compareTo(a.serverTs));
    state = AsyncData(current.copyWith(items: items));
    logPipeline('files.ledger',
        'landed file clip ${item.dedupHash} (${item.type.name})');
  }

  /// T-14: a favorite changed anywhere — replace or insert the row in place.
  void _onFavoriteChanged(RecentItem updated) {
    final current = state.valueOrNull;
    if (current == null) return;
    final items = [...current.items];
    final idx = items.indexWhere((i) => i.dedupHash == updated.dedupHash);
    if (idx >= 0) {
      items[idx] = updated;
    } else {
      items.add(updated);
    }
    state = AsyncData(current.copyWith(items: items, clearError: true));
  }

  /// T-14: the row disappeared (local delete, remote delete, reconcile).
  void _onFavoriteRemoved(String dedupHash) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        items:
            current.items.where((i) => i.dedupHash != dedupHash).toList(),
      ),
    );
  }

  Future<FileListViewState> _load(FileListViewState prev) async {
    final store = ref.read(fileListLocalStoreProvider);
    try {
      // T-14 / P0-5: 全部收藏 + 最近未收藏 —— 收藏不再被挤出窗口。Stores
      // without the capability keep the old window (test fakes).
      final List<RecentItem> items;
      if (store is FavoriteStore) {
        items = await (store as FavoriteStore)
            .getRecentWithFavorites(unpinnedLimit: kFileListLoadLimit);
      } else {
        items = await store.getRecent(kFileListLoadLimit);
      }
      logPipeline(
          'files.load', '${items.length} file item(s) from local store');
      return FileListViewState(
        items: items,
        query: prev.query,
        filter: prev.filter,
        isOffline: prev.isOffline,
        isLoading: false,
        focusKey: prev.focusKey,
      );
    } catch (e, st) {
      // UI shows only "本地数据读取失败"; the cause must be on the log.
      logPipelineError('files.load', e, st);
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
    state = await AsyncValue.guard(
        () => _load(prev ?? const FileListViewState(items: [])));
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

  /// Sets the sidebar category (方案 B: 全部内容 / 图片 / 文本 / 文件 /
  /// 已收藏). Immediate — the sidebar badge counts recompute with it.
  void setCategory(FileCategoryNav category) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(category: category));
    }
  }

  /// Sets the list order (方案 B: 最新 / 最旧 / 大小).
  void setSort(FileSortMode sort) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(sort: sort));
    }
  }

  /// Switches the middle pane between the table and the thumbnail grid.
  void setView(FileViewMode view) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(view: view));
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

  /// Whether [dedupHash] names a clip whose content rides in the payload (a
  /// text clip) — such a clip has no hub blob, so a transfer is meaningless.
  bool _isInlineClip(String dedupHash) {
    final current = state.valueOrNull;
    if (current == null) return false;
    for (final item in current.items) {
      if (item.dedupHash == dedupHash) return item.type == ClipItemType.text;
    }
    return false;
  }

  /// The blob size declared by the clip metadata for [dedupHash], used as
  /// the download's independent upper bound (null = payload carries no size).
  int? _declaredSizeFor(String dedupHash) {
    final current = state.valueOrNull;
    if (current == null) return null;
    for (final item in current.items) {
      if (item.dedupHash == dedupHash) {
        final size = FileMetadata.decodePayload(item.payload)?.size;
        if (size != null && size > 0) return size;
        return null;
      }
    }
    return null;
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

    // A text clip travels inline (its payload IS the content) — the hub holds
    // no blob under its dedupHash, so a transfer could only ever fail, and the
    // failed badge then rendered on a clip that is fully local already.
    if (_isInlineClip(dedupHash)) return;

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
    _concurrency!.enqueue(
      storageKey,
      onProgress: (progress) {
        _updateDownloadState(
            dedupHash, FileDownloadState.downloading(progress));
      },
    );
  }

  /// Cancels a queued download (AC-T24-2).
  void cancelDownload(String dedupHash) {
    final storageKey = _storageKeyFor(dedupHash);
    if (storageKey != null) {
      _concurrency!.cancel(storageKey);
    }
    _updateDownloadState(dedupHash, FileDownloadState.notDownloaded());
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
        expectedBytes: _declaredSizeFor(dedupHash),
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
    final direct =
        current.items.where((i) => i.dedupHash == storageKey).firstOrNull;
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

  /// Toggles the pinned flag on a file item through the hub PIN message
  /// T-14: favorites are local-first — ToggleFavorite persists
  /// pinned + pending in one row write (offline-safe), every surface follows
  /// through the ledger stream, and the outbox flush carries the frame when
  /// a session is up.
  Future<void> togglePin(RecentItem item) async {
    final updated =
        await ref.read(fileListToggleFavoriteProvider).toggle(item);
    if (updated == null) return;

    final current = state.valueOrNull;
    if (current != null) {
      final newItems = current.items.map((i) {
        return i.dedupHash == updated.dedupHash ? updated : i;
      }).toList();
      state = AsyncData(current.copyWith(items: newItems, clearError: true));
    }
    unawaited(_flushOutbox());
  }


  /// Deletes a file item from store and state, and sends the hub DELETE
  /// envelope (#8).
  ///
  /// The local delete stays optimistic: the envelope is fire-and-forget and
  /// a channel failure (offline / unpaired) keeps the local deletion while
  /// the remote record survives — the same fail-fast semantics the PIN use
  /// case applies to control messages.
  Future<void> delete(RecentItem item) async {
    final store = ref.read(fileListLocalStoreProvider);
    // T-13: local-first with an outbox-capable store — the row and the
    // queued delete land in one transaction, the ledger tells the other
    // surfaces, and the flush carries the frame. Without the capability
    // the old immediate delete stands (test fakes).
    final removed =
        await ref.read(fileListRemoveItemProvider).deleteLocally(item);
    if (!removed) {
      await store.delete(item.dedupHash);
    }

    final current = state.valueOrNull;
    if (current != null) {
      final newItems =
          current.items.where((i) => i.dedupHash != item.dedupHash).toList();
      state = AsyncData(current.copyWith(items: newItems, clearError: true));
    }
    if (removed) {
      // Files page has no undo window: the delete is final — flush now.
      unawaited(_flushOutbox());
    }
  }

  /// Fire-and-forget flush; a graph without the outbox (bare tests,
  /// unpaired startup) must not crash the delete.
  Future<void> _flushOutbox() async {
    try {
      await ref.read(outboxSyncProvider).flush();
    } on Object {
      // Outbox not wired — the queued delete waits for the next flush.
    }
  }
}

/// The file list notifier provider consumed by [FileListPage].
final fileListNotifierProvider =
    AsyncNotifierProvider<FileListNotifier, FileListViewState>(
  FileListNotifier.new,
);
