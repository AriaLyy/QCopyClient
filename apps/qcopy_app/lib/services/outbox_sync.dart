/// Outbox flush (favorites iteration, T-10): delivers the pending deletes
/// and favorites to the hub in order and applies each answer.
///
/// Ordering (protocol addendum §5 rule 7 / PRD E9): the offline CONTENT
/// queue drains first (the session's own backlog step); THIS class then
/// sends pending DELETEs (queue order) before pending PINs (oldest first) —
/// both over one serial control channel, one frame at a time.
///
/// Every entry is claimed by the reply's echoed `record_id` (PRD AS-10):
/// an ACK carrying a different key answers some other request and is
/// discarded; PIN/DELETE are idempotent, so exactly one re-send replaces the
/// discarded round trip. An entry that stays unclaimed is not retried to
/// death — it remains pending for the next reconnect (E2).
///
/// Results are applied after an E5 re-read: the user may have toggled or
/// re-landed a row while the frame flew, and the newer local action wins.
///
/// There are no user-facing failures on this path — every outcome degrades
/// to "still pending" or a state change, with one `fav.flush` log line per
/// result (P1-3, never the content body).
library;

import 'dart:math';

import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart' show newControlMsgId;
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// DIP seam over the sync session for one control request → its reply.
///
/// The implementation sends the frame and returns the first reply claiming
/// the request ts (an ACK, or a non-fatal ERROR); null when offline or no
/// reply arrived within the budget. Tests inject a scripted fake.
abstract class ControlTransport {
  /// Whether a control frame can go out right now.
  bool get isOnline;

  /// Sends [envelope] and awaits its reply, or null on timeout / offline.
  Future<MessageEnvelope?> request(
    MessageEnvelope envelope, {
    required Duration timeout,
  });
}

/// Per-round counters for [OutboxSync.flush].
class OutboxFlushReport {
  /// Creates the report.
  const OutboxFlushReport({
    this.deletesSent = 0,
    this.deletesConfirmed = 0,
    this.favoritesSent = 0,
    this.favoritesConfirmed = 0,
    this.stopped = false,
  });

  /// DELETE frames sent this round.
  final int deletesSent;

  /// DELETEs confirmed (accepted, or NOT_FOUND — already gone hub-side).
  final int deletesConfirmed;

  /// PIN frames sent this round.
  final int favoritesSent;

  /// PINs whose result was applied locally (synced / localOnly / none).
  final int favoritesConfirmed;

  /// Whether the round stopped early (offline / unclaimed reply) and left
  /// the rest pending for the next reconnect.
  final bool stopped;

  @override
  String toString() =>
      'del $deletesConfirmed/$deletesSent, fav $favoritesConfirmed/'
      '$favoritesSent, stopped: $stopped';
}

/// Per-round counters for [OutboxSync.reconcile].
class OutboxReconcileReport {
  /// Creates the report.
  const OutboxReconcileReport({
    this.appliedFavorites = 0,
    this.appliedRemovals = 0,
    this.deletedCursor = 0,
    this.skipped = false,
  });

  /// Snapshot changes applied to local rows.
  final int appliedFavorites;

  /// Delete-stream entries that removed a local row.
  final int appliedRemovals;

  /// The cursor this snapshot covered.
  final int deletedCursor;

  /// Whether the round was skipped (error / timeout) — local state untouched.
  final bool skipped;
}

/// Sends the pending deletes and favorites to the hub, one by one.
class OutboxSync {
  /// Creates the outbox synchronizer.
  OutboxSync({
    required LocalStore localStore,
    required ClipLedger ledger,
    required ControlTransport transport,
    required RemoveItem removeItem,
    this.ackTimeout = const Duration(seconds: 5),
  })  : _store = localStore,
        _ledger = ledger,
        _transport = transport,
        _removeItem = removeItem;

  final LocalStore _store;
  final ClipLedger _ledger;
  final ControlTransport _transport;
  final RemoveItem _removeItem;
  final Random _random = Random.secure();

  /// Per-frame reply budget.
  final Duration ackTimeout;

  FavoriteStore? get _favoriteStore =>
      _store is FavoriteStore ? _store as FavoriteStore : null;

  DeleteOutboxStore? get _deleteOutbox =>
      _store is DeleteOutboxStore ? _store as DeleteOutboxStore : null;

  /// Flushes the outbox: deletes first (queue order), then favorites
  /// (oldest first). Stops at the first unclaimable reply or an offline
  /// transport; the rest stays pending (E2). Idempotent: entries confirmed
  /// in an earlier round are simply not pending anymore.
  Future<OutboxFlushReport> flush() async {
    var r = const OutboxFlushReport();

    // ---- deletes first (AC-24, E9) ----
    final deletes = _deleteOutbox;
    if (deletes != null) {
      for (final key in await deletes.getPendingDeletes()) {
        if (!_transport.isOnline) {
          return _stop(r, 'offline before DELETE');
        }
        final envelope = _controlEnvelope(
          MessageType.delete,
          DeletePayload(recordId: key),
        );
        final ack = await _claimReply(envelope, key);
        if (ack == null) {
          return _stop(r, 'no claimable reply for DELETE key=$key');
        }
        final confirmed = _confirmedOrNotFound(ack.payload, key);
        if (confirmed) {
          // E5: only drop the queue entry if the key is STILL queued — a
          // re-landed row (user re-copied meanwhile) must survive.
          if ((await deletes.getPendingDeletes()).contains(key)) {
            await deletes.dequeue(key);
          }
          logPipeline(
            'fav.flush',
            'DELETE key=$key accepted=${ack.payload is AckPayload && (ack.payload as AckPayload).accepted} '
                'code=${_codeOf(ack.payload)} -> dequeued',
          );
        } else {
          // Any other ERROR keeps the entry pending (rule 11).
          logPipeline(
            'fav.flush',
            'DELETE key=$key kept pending (code=${_codeOf(ack.payload)})',
          );
        }
        r = OutboxFlushReport(
          deletesSent: r.deletesSent + 1,
          deletesConfirmed: r.deletesConfirmed + (confirmed ? 1 : 0),
          favoritesSent: r.favoritesSent,
          favoritesConfirmed: r.favoritesConfirmed,
        );
      }
    }

    // ---- then favorites (oldest first) ----
    final favorites = _favoriteStore;
    if (favorites != null) {
      for (final row in await favorites.getPendingFavorites()) {
        if (!_transport.isOnline) {
          return _stop(r, 'offline before PIN');
        }
        final envelope = _controlEnvelope(
          MessageType.pin,
          PinPayload(recordId: row.dedupHash, pinned: row.pinned),
        );
        final ack = await _claimReply(envelope, row.dedupHash);
        if (ack == null) {
          return _stop(r, 'no claimable reply for PIN key=${row.dedupHash}');
        }
        final applied = await _applyFavoriteAnswer(row, ack);
        r = OutboxFlushReport(
          deletesSent: r.deletesSent,
          deletesConfirmed: r.deletesConfirmed,
          favoritesSent: r.favoritesSent + 1,
          favoritesConfirmed: r.favoritesConfirmed + (applied ? 1 : 0),
        );
      }
    }
    logPipeline('fav.flush', 'round done: del ${r.deletesConfirmed}/${r.deletesSent}, '
        'fav ${r.favoritesConfirmed}/${r.favoritesSent}');
    return r;
  }

  /// Reconnect hook — the session calls it after the offline CONTENT backlog
  /// has drained (E9): flush first (deletes then favorites), THEN reconcile
  /// against the hub snapshot. The order is fixed by E9/AC-10: pending
  /// entries win over the snapshot (last-arrival-wins, AS-3).
  Future<void> onOnline() async {
    await flush();
    await reconcile();
  }

  /// Reconciles with the hub (T-11): sends FAVORITES_QUERY{keys: 本地全部已
  /// 收藏, deleted_since: 游标}, applies the snapshot per contract §5 rule 8,
  /// hands the delete stream to RemoveItem.applyRemote (rule 14), and saves
  /// the new cursor. ERROR (incl. an old hub's unknown-type) or timeout →
  /// skip and log; local state untouched (AC-18, E15). Pending rows are
  /// never touched — the flush result owns them (E4/E8).
  Future<OutboxReconcileReport> reconcile() async {
    final favorites = _favoriteStore;
    if (favorites == null) {
      return const OutboxReconcileReport(skipped: true);
    }
    final keys = await favorites.getPinnedKeys();
    final deletedSince = await _deletedCursor();
    final envelope = _controlEnvelope(
      MessageType.favoritesQuery,
      FavoritesQueryPayload(keys: keys, deletedSince: deletedSince),
    );
    logPipeline('fav.reconcile',
        'query: pinned=${keys.length} cursor=$deletedSince');
    final reply = await _transport.request(envelope, timeout: ackTimeout);
    if (reply == null || reply.type == MessageType.error) {
      final code = reply != null && reply.payload is ErrorPayload
          ? (reply.payload as ErrorPayload).code
          : '-';
      logPipeline('fav.reconcile',
          'skipped (${reply == null ? 'timeout/offline' : 'ERROR $code'}) — local state untouched');
      return const OutboxReconcileReport(skipped: true);
    }
    if (reply.type != MessageType.favoritesSnapshot) {
      logPipeline('fav.reconcile',
          'skipped (unexpected ${reply.type.wireName}) — local state untouched');
      return const OutboxReconcileReport(skipped: true);
    }
    final snapshot = reply.payload as FavoritesSnapshotPayload;
    final pinned = snapshot.pinned.toSet();
    final missing = snapshot.missing.toSet();

    var appliedFavorites = 0;
    var appliedRemovals = 0;
    // The snapshot's pinned set covers rows this device HOLDS but never
    // queried (AC-9: another device favorited them while we were away).
    // Rule 8 skips keys with no local row.
    final candidates = <String>{...keys, ...pinned};
    for (final key in candidates) {
      // E5/E4/E8: a pending row is owned by the flush result, not the
      // snapshot — read the CURRENT row for every decision.
      final row = await favorites.getRecentByKey(key);
      if (row == null || row.pinSync == PinSync.pending) continue;
      if (pinned.contains(key)) {
        if (!row.pinned || row.pinSync != PinSync.synced) {
          final updated = row.copyWith(pinned: true, pinSync: PinSync.synced);
          await _store.upsert(updated);
          _ledger.emitFavorite(updated);
          appliedFavorites++;
        }
      } else if (missing.contains(key)) {
        // Hub has no live record — keep the favorite as local-only (E7):
        // reconcile never clears it.
        if (row.pinSync != PinSync.localOnly) {
          final updated =
              row.copyWith(pinned: true, pinSync: PinSync.localOnly);
          await _store.upsert(updated);
          _ledger.emitFavorite(updated);
          appliedFavorites++;
        }
      } else {
        // Hub holds the record unpinned — someone unfavorited it elsewhere.
        final updated = row.copyWith(pinned: false, pinSync: PinSync.none);
        await _store.upsert(updated);
        _ledger.emitFavorite(updated);
        appliedFavorites++;
      }
    }

    for (final d in snapshot.deleted) {
      final removed = await _removeItem.applyRemote(d.recordId);
      if (removed) appliedRemovals++;
    }
    await _setDeletedCursor(snapshot.deletedCursor);
    logPipeline('fav.reconcile',
        'applied: favorites=$appliedFavorites removals=$appliedRemovals '
        'cursor=${snapshot.deletedCursor}');
    return OutboxReconcileReport(
      appliedFavorites: appliedFavorites,
      appliedRemovals: appliedRemovals,
      deletedCursor: snapshot.deletedCursor,
    );
  }

  /// The delete cursor (DeleteOutboxStore capability; 0 without it).
  Future<int> _deletedCursor() async {
    final outbox = _deleteOutbox;
    return outbox == null ? 0 : outbox.getDeletedCursor();
  }

  /// Saves the delete cursor (no-op without the capability).
  Future<void> _setDeletedCursor(int value) async {
    await _deleteOutbox?.setDeletedCursor(value);
  }

  // ---- answer application ----

  /// Applies a PIN answer to [sent]'s row: synced (favorite kept / unpin
  /// done), localOnly (NOT_FOUND or any other ERROR on a favorite), none
  /// (on an unpin). E5: the result is discarded when the row is no longer
  /// the pending state this frame was sent for. Emits the ledger event so
  /// every surface follows. Returns whether the answer was applied.
  Future<bool> _applyFavoriteAnswer(RecentItem sent, MessageEnvelope reply) async {
    final favorites = _favoriteStore;
    if (favorites == null) return false;
    final ack = reply.payload;
    final accepted = ack is AckPayload && ack.accepted;
    final isFavorite = sent.pinned;

    // NOT_FOUND or any other ERROR: a favorite becomes localOnly, an unpin
    // has nothing to tell the hub anymore (rules 4/5).
    final next = accepted
        ? (isFavorite ? PinSync.synced : PinSync.none)
        : (isFavorite ? PinSync.localOnly : PinSync.none);

    final current = await favorites.getRecentByKey(sent.dedupHash);
    if (current == null) {
      // Deleted meanwhile — the pending state died with the row (E11).
      return false;
    }
    if (current.pinSync != PinSync.pending || current.pinned != sent.pinned) {
      // The user toggled again while the frame flew (E5): the newer local
      // state stays pending and wins.
      logPipeline(
        'fav.flush',
        'PIN key=${sent.dedupHash} answer discarded (row moved on: pinned=${current.pinned} sync=${current.pinSync.name})',
      );
      return false;
    }
    final updated = current.copyWith(pinSync: next);
    await favorites.setPinSync(sent.dedupHash, next);
    logPipeline(
      'fav.flush',
      'PIN key=${sent.dedupHash} sent=${sent.pinned} -> sync=${next.name}',
    );
    _ledger.emitFavorite(updated);
    return true;
  }

  // ---- helpers ----

  OutboxFlushReport _stop(OutboxFlushReport report, String reason) {
    logPipeline('fav.flush', 'round stopped: $reason (del '
        '${report.deletesConfirmed}/${report.deletesSent}, fav '
        '${report.favoritesConfirmed}/${report.favoritesSent})');
    return OutboxFlushReport(
      deletesSent: report.deletesSent,
      deletesConfirmed: report.deletesConfirmed,
      favoritesSent: report.favoritesSent,
      favoritesConfirmed: report.favoritesConfirmed,
      stopped: true,
    );
  }

  MessageEnvelope _controlEnvelope(MessageType type, MessagePayload payload) {
    return MessageEnvelope(
      proto: 'v1',
      type: type,
      msgId: newControlMsgId(_random),
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: payload,
    );
  }

  /// Sends the frame and waits for the reply that claims it: ts must match,
  /// and a PIN/DELETE reply echoing a DIFFERENT record_id answers some other
  /// request — discarded (AS-10, rule 3). The frames are idempotent, so one
  /// re-send within the budget is safe; anything still unclaimed returns
  /// null (keep pending, E2).
  Future<MessageEnvelope?> _claimReply(
    MessageEnvelope envelope,
    String key,
  ) async {
    var reply = await _transport.request(envelope, timeout: ackTimeout);
    if (_claims(reply, key)) return reply;
    if (reply == null) {
      // Timeout / offline: not retried to death (E2) — the entry stays
      // pending for the next reconnect.
      return null;
    }
    // A foreign ack (a record_id answering some other request): PIN /
    // DELETE are idempotent, so exactly one re-send replaces the lost
    // round trip (rule 3).
    logPipeline(
      'fav.flush',
      'discarded a foreign ack for key=$key (${reply.type.wireName} '
          'ts=${reply.ts}) — resending once',
    );
    reply = await _transport.request(envelope, timeout: ackTimeout);
    if (_claims(reply, key)) return reply;
    return null;
  }

  static bool _claims(MessageEnvelope? reply, String key) {
    if (reply == null) return false;
    if (reply.type != MessageType.ack && reply.type != MessageType.error) {
      return false;
    }
    final recordId = reply.payload is AckPayload
        ? (reply.payload as AckPayload).recordId
        : null;
    return recordId == null || recordId == key;
  }

  /// accepted:true, or the benign NOT_FOUND answering OUR key.
  static bool _confirmedOrNotFound(MessagePayload payload, String key) {
    if (payload is! AckPayload) return false;
    if (payload.accepted) return true;
    return payload.code == 'NOT_FOUND' &&
        (payload.recordId == null || payload.recordId == key);
  }

  static String _codeOf(MessagePayload payload) =>
      payload is AckPayload ? (payload.code ?? '-') : '-';
}