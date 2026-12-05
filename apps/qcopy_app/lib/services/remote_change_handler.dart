/// Real-time handling of hub-side favorite/delete changes (favorites
/// iteration, T-12): subscribes to the session's incoming stream and lands
/// BROADCAST_PIN / BROADCAST_DELETE on the local store.
///
/// Rules (protocol addendum §5 rules 9 / 12):
/// - `by_device` is THIS device → ignore (the hub never echoes to the
///   source anyway; a manual loop-back must not double-apply);
/// - BROADCAST_PIN: local row exists and is not pending → apply `pinned`
///   and mark synced; no local row → ignore (the clip will land with its
///   favorite state when it arrives — E16);
/// - BROADCAST_DELETE: local row exists → local-first delete via
///   RemoveItem.applyRemote (hard-delete + clear the queued delete; no
///   undo); no local row → ignore.
///
/// `record_id` is the content key on both frames. Pure dispatch — every
/// mutation goes through ToggleFavorite's store/ledger path (DIP).
library;

import 'dart:async';

import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Subscribes to [incoming] and applies remote favorite/delete changes.
class RemoteChangeHandler {
  /// Creates the handler over the app store's ledger and local store.
  RemoteChangeHandler({
    required Stream<MessageEnvelope> incoming,
    required LocalStore localStore,
    required ClipLedger ledger,
    required RemoveItem removeItem,
    required String deviceId,
  })  : _incoming = incoming,
        _store = localStore,
        _ledger = ledger,
        _removeItem = removeItem,
        _deviceId = deviceId;

  final Stream<MessageEnvelope> _incoming;
  final LocalStore _store;
  final ClipLedger _ledger;
  final RemoveItem _removeItem;
  final String _deviceId;
  StreamSubscription<MessageEnvelope>? _sub;

  FavoriteStore? get _favoriteStore =>
      _store is FavoriteStore ? _store as FavoriteStore : null;

  /// Starts listening. Idempotent: a second call is a no-op.
  void start() {
    if (_sub != null) return;
    _sub = _incoming.listen(_onInbound, onError: (Object _) {
      // The stream dies with the transport; the session reconnects.
    });
  }

  /// Stops listening.
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  void _onInbound(MessageEnvelope msg) {
    switch (msg.type) {
      case MessageType.broadcastPin:
        unawaited(_onPin(msg.payload as BroadcastChangePayload));
        break;
      case MessageType.broadcastDelete:
        unawaited(_onDelete(msg.payload as BroadcastChangePayload));
        break;
      default:
        break;
    }
  }

  Future<void> _onPin(BroadcastChangePayload payload) async {
    if (payload.byDevice == _deviceId) {
      logPipeline('fav.broadcast',
          'PIN key=${payload.recordId} by=self — ignored');
      return;
    }
    final favorites = _favoriteStore;
    if (favorites == null) return;
    final row = await favorites.getRecentByKey(payload.recordId);
    if (row == null || row.pinSync == PinSync.pending) {
      logPipeline('fav.broadcast',
          'PIN key=${payload.recordId} row=${row == null ? 'absent' : 'pending'} — ignored');
      return;
    }
    final updated = row.copyWith(
      pinned: payload.pinned,
      pinSync: PinSync.synced,
    );
    await _store.upsert(updated);
    logPipeline('fav.broadcast',
        'PIN key=${payload.recordId} pinned=${payload.pinned} -> synced');
    _ledger.emitFavorite(updated);
  }

  Future<void> _onDelete(BroadcastChangePayload payload) async {
    if (payload.byDevice == _deviceId) {
      logPipeline(
          'fav.broadcast', 'DELETE key=${payload.recordId} by=self — ignored');
      return;
    }
    final removed = await _removeItem.applyRemote(payload.recordId);
    logPipeline('fav.broadcast',
        'DELETE key=${payload.recordId} removed=$removed');
  }
}
