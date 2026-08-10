// T-20 (D-F03 / US-T02 / US-T09): Riverpod providers for the history popup.
//
// qcopy_sync does not yet expose a `clipHistoryProvider` (legacy T-20-1).
// Until it does, this file bridges the popup to [LocalStore] (T-15) directly:
// the notifier loads recent items, applies local fuzzy search, and persists
// PIN / delete / select-and-copy mutations.
//
// DI seams:
//   [localStoreProvider]  — must be overridden with a real [SqfliteLocalStore]
//                           in production and a fake in tests.
//   [clipboardProvider]   — already declared in di/platform_providers.dart
//                           (T-17), reused here for writing selected items.
//
// This file imports flutter_riverpod (presentation layer dependency).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_desktop/di/platform_providers.dart';
import 'package:qcopy_desktop/presentation/pages/history_popup/history_popup_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Maximum number of recent items loaded for browsing (spec §3.1 list).
const int kHistoryLoadLimit = 200;

/// Debounce window for search input before the filter is applied
/// (UI design §3.2 / design spec §8: 200 ms).
const Duration kSearchDebounce = Duration(milliseconds: 200);

// ---------------------------------------------------------------------------
// DI seam: LocalStore
// ---------------------------------------------------------------------------

/// Provides the [LocalStore] used by the history popup.
///
/// This is an override point: production wires a [SqfliteLocalStore] (T-15)
/// opened at the app-support database path; tests override with an in-memory
/// fake. The default throws to catch missing wiring early.
final localStoreProvider = Provider<LocalStore>((ref) {
  throw UnimplementedError(
    'localStoreProvider must be overridden with a LocalStore implementation.',
  );
});

// ---------------------------------------------------------------------------
// ClipHistoryNotifier
// ---------------------------------------------------------------------------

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

  @override
  Future<ClipHistoryState> build() async {
    ref.onDispose(() {
      _debounceTimer?.cancel();
    });
    return _load(null);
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
    clipboard.writeText(item.payload ?? '');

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

  /// Toggles the pinned flag on [item] and persists the change.
  Future<void> togglePin(RecentItem item) async {
    final store = ref.read(localStoreProvider);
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

  /// Soft-deletes [item] from the store and removes it from state.
  Future<void> delete(RecentItem item) async {
    final store = ref.read(localStoreProvider);
    await store.delete(item.dedupHash);

    final current = state.valueOrNull;
    if (current != null) {
      final newItems = current.items
          .where((i) => i.dedupHash != item.dedupHash)
          .toList();
      state = AsyncData(current.copyWith(items: newItems, clearError: true));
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
      final items = await store.getRecent(kHistoryLoadLimit);
      return ClipHistoryState(
        items: items,
        query: prev?.query ?? '',
        isOffline: prev?.isOffline ?? false,
        isLoading: false,
      );
    } catch (e) {
      return ClipHistoryState(
        items: const [],
        query: prev?.query ?? '',
        isOffline: prev?.isOffline ?? false,
        isLoading: false,
        error: e.toString(),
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
