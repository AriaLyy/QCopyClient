// T-20 (D-F03 / US-T02 / US-T09): Immutable state for the clip-history
// popup notifier.
//
// The popup shows two sections: Pinned items and Recent items. Both are
// derived from the full [items] list by filtering on the active [query] and
// the [RecentItem.pinned] flag. Items are ordered by client_ts DESC so that
// selecting an item (which bumps client_ts) moves it to the top of its
// section (UI design §3.2 / §3.4).
//
// This file is pure Dart (zero Flutter dependency) so it can be unit-tested
// without a widget harness.
library;

import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Immutable view-state for the history popup (T-20).
class ClipHistoryState {
  /// All items loaded from [LocalStore.getRecent], before filtering.
  final List<RecentItem> items;

  /// Active search query (empty string = no filter).
  final String query;

  /// Whether the connection is offline (UI shows the offline bar).
  final bool isOffline;

  /// Whether data is being (re)loaded from the store.
  final bool isLoading;

  /// Load failure — kept TYPED ([StoreUnavailableError] carries the
  /// unpaired flag the summary panel branches on); null when healthy.
  final Object? error;

  /// Creates a state snapshot.
  ClipHistoryState({
    required this.items,
    this.query = '',
    this.isOffline = false,
    this.isLoading = false,
    this.error,
  });

  /// Initial empty state.
  factory ClipHistoryState.initial() => ClipHistoryState(
        items: const [],
        isLoading: true,
      );

  // -- Computed views -----------------------------------------------------

  /// Items matching the active [query], ordered by client_ts DESC.
  ///
  /// Local fuzzy match: case-insensitive substring on payload text,
  /// source-app, or source-device. An empty query returns all items.
  ///
  /// Resolved once per snapshot, on its first read: the derived sections,
  /// the empty-state probes and the summary panel all read it, and a page
  /// that rebuilds without a new snapshot must not filter again
  /// (2026-12-20: every read re-lowercased each clip's whole payload).
  List<RecentItem> get filteredItems => _filtered;

  /// Pinned items after filtering, ordered by client_ts DESC.
  List<RecentItem> get pinnedItems =>
      filteredItems.where((i) => i.pinned).toList();

  /// Non-pinned items after filtering, ordered by client_ts DESC.
  List<RecentItem> get recentItems =>
      filteredItems.where((i) => !i.pinned).toList();

  /// True when there are zero items in the store at all.
  bool get isEmpty => items.isEmpty;

  /// True when items exist but the query filters every one out.
  bool get hasNoResults => items.isNotEmpty && _filtered.isEmpty;

  /// [filteredItems], resolved once per snapshot.
  late final List<RecentItem> _filtered = _matchAll();

  List<RecentItem> _matchAll() {
    final q = query.trim().toLowerCase();
    final matched = q.isEmpty
        ? List<RecentItem>.of(items)
        : items.where((item) => _matches(item, q)).toList();
    matched.sort((a, b) => b.clientTs.compareTo(a.clientTs));
    return matched;
  }

  /// Copy with partial overrides (immutable update).
  ClipHistoryState copyWith({
    List<RecentItem>? items,
    String? query,
    bool? isOffline,
    bool? isLoading,
    Object? error,
    bool clearError = false,
  }) {
    return ClipHistoryState(
      items: items ?? this.items,
      query: query ?? this.query,
      isOffline: isOffline ?? this.isOffline,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }

  // -- Fuzzy match helper -------------------------------------------------

  /// Tests whether [item] matches the lowercased query [q].
  ///
  /// Searches across payload text, source-app, and source-device so users
  /// can find clips by content or origin (UI design §3.2 search).
  static bool _matches(RecentItem item, String q) {
    if (clipSearchHaystack(item).contains(q)) return true;
    final app = item.sourceApp?.toLowerCase() ?? '';
    if (app.contains(q)) return true;
    final device = item.sourceDevice?.toLowerCase() ?? '';
    if (device.contains(q)) return true;
    return false;
  }
}
