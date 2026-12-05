/// Local-first favorite toggling (favorites iteration, T-9).
///
/// The pre-iteration flow (PinItem) sent the hub `PIN` first and mirrored
/// locally only on success, so an offline toggle surfaced as an error and
/// nothing was queued. The favorites contract reverses the order:
///
///   1. ONE row write lands the desired state AND the pending marker
///      atomically (PRD §8 E10) — the state the user asked for is visible
///      immediately, offline or not;
///   2. the ledger's favorites stream notifies every open surface;
///   3. the outbox flush (T-10) sends `PIN{record_id: content key}` later.
///
/// There is deliberately NO transport seam in this class: an offline device
/// cannot fail a favorite (PRD P0-2). Sending is OutboxSync's job, applying
/// hub answers is its bookkeeping.
///
/// State transitions (architecture §3.2, `pinned`, `pinSync`):
///   favorite:   any -> (true, pending)             — the hub must hear about it
///   unfavorite: (true, localOnly) -> (false, none) — the hub has no record,
///                                                   nothing to send
///   unfavorite: otherwise -> (false, pending)      — the hub must hear the
///                                                   unpin too
library;

import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Applies one favorite toggle locally and marks it pending for the outbox.
class ToggleFavorite {
  /// Creates the use case over the local store and the ledger funnel.
  ToggleFavorite({required LocalStore localStore, required ClipLedger ledger})
    : _store = localStore,
      _ledger = ledger;

  final LocalStore _store;
  final ClipLedger _ledger;

  /// How many cached rows the fallback lookup scans when the store lacks the
  /// point-lookup capability (bounded so a huge cache cannot turn one toggle
  /// into a table scan) — the same bound the previous flow used.
  static const int kLookupLimit = 200;

  /// Toggles [item]'s favorite state: persists the new state in one row
  /// write, notifies the ledger, and returns the persisted row. Returns null
  /// when the row vanished locally (deleted concurrently) — nothing to
  /// favorite then, and no event either.
  Future<RecentItem?> toggle(RecentItem item) async {
    final current = await _loadCurrent(item.dedupHash);
    if (current == null) return null;

    final updated = current.copyWith(
      pinned: !current.pinned,
      pinSync: _syncAfter(current),
    );
    await _store.upsert(updated);
    // One pipeline line, key and state only — never the content body (P1-3).
    logPipeline(
      'fav.local',
      'key=${updated.dedupHash} '
      'pinned=${updated.pinned} sync=${updated.pinSync.name}',
    );
    _ledger.emitFavorite(updated);
    return updated;
  }

  /// Unfavorite of a local-only favorite has nothing to tell the hub; every
  /// other change goes to the outbox.
  PinSync _syncAfter(RecentItem current) {
    if (current.pinned) {
      // Unfavorite.
      return current.pinSync == PinSync.localOnly
          ? PinSync.none
          : PinSync.pending;
    }
    // Favorite — the hub always needs to hear about a new favorite.
    return PinSync.pending;
  }

  /// The row as it exists NOW (a concurrent delete must not be resurrected).
  /// Uses the point lookup when the store offers it, else the bounded scan
  /// the previous flow used.
  Future<RecentItem?> _loadCurrent(String dedupHash) async {
    if (_store is FavoriteStore) {
      return (_store as FavoriteStore).getRecentByKey(dedupHash);
    }
    final recent = await _store.getRecent(kLookupLimit);
    for (final row in recent) {
      if (row.dedupHash == dedupHash) return row;
    }
    return null;
  }
}
