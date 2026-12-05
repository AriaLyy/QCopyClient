// T-20 (D-F03 / US-T02 / US-T09): Riverpod providers for the history popup.
//
// qcopy_sync does not yet expose a `clipHistoryProvider` (legacy T-20-1).
// Until it does, this file bridges the popup to [LocalStore] (T-15) directly:
// the notifier loads recent items, applies local fuzzy search, and persists
// PIN / delete / select-and-copy mutations.
//
// DI seams:
//   [localStoreProvider]  — resolves the T-37 bootstrap store; tests override
//                           it with an in-memory fake.
//   [clipboardProvider]   — already declared in di/platform_providers.dart
//                           (T-17), reused here for writing selected items.
//
// This file imports flutter_riverpod (presentation layer dependency).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show SessionPinChannel;
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/domain/usecases/toggle_favorite.dart';
import 'package:qcopy_app/services/clip_ledger.dart' show ClipLanded;
import 'package:qcopy_sync/qcopy_sync.dart';

/// Maximum number of recent items loaded for browsing (spec §3.1 list).
const int kHistoryLoadLimit = 200;

/// Debounce window for search input before the filter is applied
/// (UI design §3.2 / design spec §8: 200 ms).
const Duration kSearchDebounce = Duration(milliseconds: 200);

// ---------------------------------------------------------------------------
// DI seam: LocalStore
// ---------------------------------------------------------------------------

/// The [LocalStore] backing the history popup.
///
/// Resolves through the T-37 bootstrap store ([syncLocalStoreProvider]) so
/// every surface reads one store. The default used to throw
/// `UnimplementedError` because nothing in the production [ProviderScope]
/// ever overrode it — that is what rendered 本地数据读取失败 on the desktop
/// landing page. Tests still override this provider with an in-memory fake.
///
/// Typed rethrow: the summary panel branches on [StoreUnavailableError]
/// (桌面端允许未配对 — pairing CTA instead of the cache-error copy).
final localStoreProvider = Provider<LocalStore>((ref) {
  try {
    return ref.watch(syncLocalStoreProvider);
  } on StateError {
    throw StoreUnavailableError(
      'QCopy: local store unavailable (unpaired or bootstrap open failed)',
      unpaired: true,
    );
  }
});

// ---------------------------------------------------------------------------
// DI seams: hub PIN / DELETE control messages (#8 / #9)
// ---------------------------------------------------------------------------

/// Outbound control channel for the popup's pin/delete sends, bound to the
/// live session's raw envelope send (same seam as the assistant page).
///
/// Resolving this while unpaired throws (progressive degradation, T-37) —
/// the notifier catches and keeps the mutation local.
final historyControlChannelProvider = Provider<PinChannel>((ref) {
  return SessionPinChannel(ref.watch(syncSessionProvider));
});

/// Hub DELETE envelope sender (#8: the popup used to delete locally only).
final historyDeleteItemProvider = Provider<DeleteItem>(
    (ref) => DeleteItem(channel: ref.watch(historyControlChannelProvider)));

/// T-14: local-first favorite toggle bound to THIS panel store slot.
final historyToggleFavoriteProvider = Provider<ToggleFavorite>((ref) =>
    ToggleFavorite(
      localStore: ref.watch(localStoreProvider),
      ledger: ref.watch(clipLedgerProvider),
    ));

/// T-13: local-first deletion bound to the same slot.
final historyRemoveItemProvider = Provider<RemoveItem>((ref) => RemoveItem(
      localStore: ref.watch(localStoreProvider),
      ledger: ref.watch(clipLedgerProvider),
    ));

// ---------------------------------------------------------------------------
// ClipHistoryNotifier
// ---------------------------------------------------------------------------

/// Live session-status snapshots for the popup, as an [AsyncValue] view over
/// the kernel [connectionStatusStreamProvider] (#20).
///
/// `main()` mounts `connectionStatusOverrides()`, so this resolves to the
/// live `MobileSyncSession.status` in production; while the session seam is
/// not loaded (unpaired / bootstrap pending) it degrades to AsyncError and
/// the popup keeps the flag unset (progressive degradation, T-37).
final historyConnectionStatusProvider = StreamProvider<ConnectionStatus>(
  (ref) => ref.watch(connectionStatusStreamProvider),
);

/// Manages the clip-history popup state (T-20).
///
/// Responsibilities:
///   * **load** — reads recent items from [LocalStore.getRecent].
///   * **search** — applies a local fuzzy query with a 200 ms debounce.
///   * **selectAndCopy** — writes the item payload to the system clipboard
///     via [ClipboardInterface] and bumps client_ts so the item moves to the
///     top of its section (UI design §3.2).
///   * **togglePin** — flips the pinned flag and persists.
///   * **delete** — removes the item from the store and state.
class ClipHistoryNotifier extends AsyncNotifier<ClipHistoryState> {
  Timer? _debounceTimer;
  String _pendingQuery = '';
  StreamSubscription<ClipLanded>? _ledgerSub;
  StreamSubscription<RecentItem>? _favSub;
  StreamSubscription<String>? _rmSub;

  @override
  Future<ClipHistoryState> build() async {
    ref.onDispose(() {
      _debounceTimer?.cancel();
      unawaited(_ledgerSub?.cancel());
      _ledgerSub = null;
      unawaited(_favSub?.cancel());
      _favSub = null;
      unawaited(_rmSub?.cancel());
      _rmSub = null;
    });
    _observeConnectionStatus();
    // The notifier is a process-lifetime singleton (non-autoDispose): the
    // panel mounts/unmounts per summon but this build runs ONCE. Without a
    // ledger subscription every summon after the first shows the first-load
    // snapshot — offline copies only reach the store and stayed invisible
    // (2026-11-28 用户报告: 离线复制后历史面板看不到最新条目).
    _favSub = ref.watch(clipLedgerProvider).favorites.listen((_) {
      unawaited(reloadQuietly());
    });
    _rmSub = ref.watch(clipLedgerProvider).removals.listen((_) {
      unawaited(reloadQuietly());
    });
    _ledgerSub = ref.watch(clipLedgerProvider).stream.listen((_) {
      unawaited(reloadQuietly());
    });
    final loaded = await _load(null);
    // A snapshot that arrived while the store read was in flight was dropped
    // by setOffline (state still AsyncLoading) — fold the live snapshot in so
    // the offline bar is right from the first paint (#20).
    final live = _offlineOf(ref.read(historyConnectionStatusProvider));
    if (live == loaded.isOffline) return loaded;
    return loaded.copyWith(isOffline: live);
  }

  /// Silent re-read for BOTH freshness triggers (ledger landings and the
  /// panel's per-summon mount): no [AsyncLoading] intermediate, so the strip
  /// never flashes a skeleton. A failed read (unpaired / broken store) keeps
  /// the current state — the panel already renders its error / unpaired
  /// branch from it, and overwriting it with a fresh error would only re-fade.
  Future<void> reloadQuietly() async {
    final loaded = await AsyncValue.guard(() => _load(state.valueOrNull));
    if (loaded.hasValue) state = loaded;
  }

  /// #20: mirrors the live session status into [ClipHistoryState.isOffline].
  ///
  /// `setOffline` used to have no caller, so the offline bar never showed.
  /// Subscribes via ref.listen — deliberately NOT a watch, so reconnect
  /// backoff ticks must not re-run the load (no skeleton flash). A missing
  /// snapshot (AsyncLoading/AsyncError while the session seam is not loaded)
  /// counts as NOT offline: only a real status decides.
  void _observeConnectionStatus() {
    ref.listen(historyConnectionStatusProvider, (_, next) {
      setOffline(_offlineOf(next));
    });
  }

  /// Maps a status snapshot onto the offline flag (non-online = offline,
  /// same rule as the assistant input bar: needsPairing / reconnecting are
  /// both "no authenticated channel").
  bool _offlineOf(AsyncValue<ConnectionStatus> snapshot) {
    final status = snapshot.valueOrNull;
    return status != null && status.state != ConnectionState.online;
  }

  /// (Re)loads recent items from the store, preserving the current query.
  Future<void> refresh() async {
    final prev = state.valueOrNull;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _load(prev));
  }

  /// Sets the search query, debounced by [kSearchDebounce].
  ///
  /// Each call resets the debounce timer; the filter is only applied when
  /// the user stops typing for 200 ms. This prevents per-keystroke list
  /// rebuilds (UI design §3.2 / spec §8).
  void setQuery(String query) {
    _pendingQuery = query;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(kSearchDebounce, () {
      _applyQuery(_pendingQuery);
    });
  }

  /// Clears the active search query immediately (no debounce).
  void clearSearch() {
    _debounceTimer?.cancel();
    _pendingQuery = '';
    _applyQuery('');
  }

  /// Selects [item], writes its payload to the clipboard, and bumps
  /// client_ts so it floats to the top of the recent/pinned section.
  ///
  /// Text items write their payload verbatim. Image/file items currently
  /// write a text placeholder (ClipboardInterface.writeText only accepts
  /// strings) — tracked as legacy T-20-2.
  Future<void> selectAndCopy(RecentItem item) async {
    final store = ref.read(localStoreProvider);
    final clipboard = ref.read(clipboardProvider);

    // Write to system clipboard.
    clipboard.writeText(clipDisplayLabel(item));

    // Bump client_ts and persist so the item moves to the top.
    final updated = item.copyWith(
      clientTs: DateTime.now().millisecondsSinceEpoch,
    );
    await store.upsert(updated);

    // Update state in-place (no full reload needed).
    final current = state.valueOrNull;
    if (current != null) {
      final newItems = current.items.map((i) {
        return i.dedupHash == updated.dedupHash ? updated : i;
      }).toList();
      state = AsyncData(current.copyWith(items: newItems, clearError: true));
    }
  }

  /// Toggles the pinned flag on [item] through the hub PIN message (#9),
  /// then persists the mirrored change locally.
  ///
  /// Hub-first ordering (same as the assistant's toggle): a channel failure
  /// aborts BEFORE the local write — a pin the hub never received must not
  /// surface as pinned locally. Unpaired / offline degrades to no-op.
  /// T-14: favorites are local-first — ToggleFavorite persists
  /// pinned + pending in one row write (offline-safe); the ledger streams
  /// refresh this panel, and the outbox flush carries the frame.
  Future<void> togglePin(RecentItem item) async {
    final updated = await ref.read(historyToggleFavoriteProvider).toggle(item);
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


  /// Soft-deletes [item] from the store, removes it from state, and sends
  /// the hub DELETE envelope (#8).
  ///
  /// The local delete stays optimistic: the envelope is fire-and-forget and
  /// a channel failure (offline / unpaired) keeps the local deletion while
  /// the remote record survives until the next successful attempt — the
  /// same fail-fast semantics the PIN use case applies to control messages.
  Future<void> delete(RecentItem item) async {
    final store = ref.read(localStoreProvider);
    // T-13: local-first with an outbox-capable store — the row and the
    // queued delete land in one transaction, the ledger tells the other
    // surfaces, and the flush carries the frame. Without the capability
    // the old immediate delete stands (test fakes).
    final removed =
        await ref.read(historyRemoveItemProvider).deleteLocally(item);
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
      // The popup has no undo window: the delete is final — flush now.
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

  /// Sets the offline flag (drives the offline bar in the UI).
  void setOffline(bool offline) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(isOffline: offline));
    }
  }

  // -- Internal helpers ---------------------------------------------------

  Future<ClipHistoryState> _load(ClipHistoryState? prev) async {
    final store = ref.read(localStoreProvider);
    try {
      // T-14 / P0-5: 全部收藏 + 最近未收藏。Stores without the capability
      // keep the old window (test fakes).
      final List<RecentItem> items;
      if (store is FavoriteStore) {
        items = await (store as FavoriteStore)
            .getRecentWithFavorites(unpinnedLimit: kHistoryLoadLimit);
      } else {
        items = await store.getRecent(kHistoryLoadLimit);
      }
      logPipeline('history.load', '${items.length} item(s) from local store');
      return ClipHistoryState(
        items: items,
        query: prev?.query ?? '',
        isOffline: prev?.isOffline ?? false,
        isLoading: false,
      );
    } catch (e, st) {
      // The UI only ever shows the fixed copy "本地数据读取失败"; the cause
      // has to reach the log or the report is undiagnosable. The error is
      // kept TYPED in the state so the panel can branch on unpaired.
      logPipelineError('history.load', e, st);
      return ClipHistoryState(
        items: const [],
        query: prev?.query ?? '',
        isOffline: prev?.isOffline ?? false,
        isLoading: false,
        error: e,
      );
    }
  }

  void _applyQuery(String query) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(query: query));
    }
  }
}

/// The clip-history notifier provider consumed by [HistoryPopupPage].
final clipHistoryNotifierProvider =
    AsyncNotifierProvider<ClipHistoryNotifier, ClipHistoryState>(
  ClipHistoryNotifier.new,
);
