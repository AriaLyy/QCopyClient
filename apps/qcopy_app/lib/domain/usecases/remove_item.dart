/// Local-first deletion (favorites iteration, T-13) — the symmetric twin of
/// [ToggleFavorite].
///
/// The OLD flow was "hard-delete locally + send one DELETE frame" with no
/// queue: an offline delete left the hub holding the record (and other
/// devices showing it). The favorites contract makes deletion symmetric with
/// favoriting (PRD P0-8):
///
///   1. ONE transaction hard-deletes the row AND queues the delete in the
///      outbox ([DeleteOutboxStore.deleteAndEnqueue]) — a kill between the
///      two leaves neither (E24);
///   2. the ledger's removals stream tells every open surface;
///   3. the undo window reinstates BOTH atomically
///      ([DeleteOutboxStore.restoreAndDequeue], E23);
///   4. when the window expires the caller triggers the outbox flush — the
///      queued key rides the same serial channel as favorites.
///
/// Remote deletions (BROADCAST_DELETE, reconcile deletes) come through
/// [applyRemote]: delete the local row if any, drop a queued delete of the
/// same key either way, never resurrect anything. No undo.
///
/// Pure Dart; collaborators injected.
library;

import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Applies deletions locally first and keeps them removable.
class RemoveItem {
  /// Creates the use case over the local store and the ledger funnel.
  RemoveItem({required LocalStore localStore, required ClipLedger ledger})
    : _store = localStore,
      _ledger = ledger;

  final LocalStore _store;
  final ClipLedger _ledger;

  DeleteOutboxStore? get _deleteOutbox =>
      _store is DeleteOutboxStore ? _store as DeleteOutboxStore : null;

  /// Local delete: in one transaction hard-delete the row and queue the
  /// key; announce the removal. Returns false when the store lacks the
  /// outbox capability (bare fakes) — the caller then keeps its old
  /// immediate-delete behaviour.
  Future<bool> deleteLocally(RecentItem item) async {
    final outbox = _deleteOutbox;
    if (outbox == null) return false;
    await outbox.deleteAndEnqueue(item.dedupHash);
    // One pipeline line, key only — never the content body (P1-3).
    logPipeline('fav.local', 'delete key=${item.dedupHash} queued');
    _ledger.emitRemoval(item.dedupHash);
    return true;
  }

  /// Undo inside the window: reinstate the row and withdraw the queued
  /// delete — atomically, so the delete cannot reach the hub (E23).
  /// Returns false when the store lacks the outbox capability (the caller
  /// keeps its old plain-restore behaviour).
  Future<bool> undo(RecentItem item) async {
    final outbox = _deleteOutbox;
    if (outbox == null) return false;
    await outbox.restoreAndDequeue(item);
    logPipeline('fav.local', 'undo key=${item.dedupHash}');
    // 2026-12 用户报告「点击撤销无法撤销」: restoreAndDequeue 只写回存储,
    // 而删除走 emitRemoval 把行从每个开放面的内存列表里摘掉了 —— 撤销不
    // 广播,页面就永远停在已删状态(库和待发队列都对,用户看到的却是
    // 「撤销无效」)。record 复用落地事件把行送回每个面:upsert 幂等、
    // E22 的 dequeue 幂等,不改变 restoreAndDequeue 已完成的原子语义。
    await _ledger.record(item);
    return true;
  }

  /// A delete that happened elsewhere (BROADCAST_DELETE, reconcile): remove
  /// the local row if any, drop the queued delete of the key either way.
  /// Announce only when something actually disappeared. Returns whether a
  /// row was removed.
  Future<bool> applyRemote(String dedupHash) async {
    final outbox = _deleteOutbox;
    if (outbox == null) return false;
    final removed = await outbox.removeRemote(dedupHash);
    if (removed) {
      logPipeline('fav.local', 'remote delete key=$dedupHash applied');
      _ledger.emitRemoval(dedupHash);
    }
    return removed;
  }
}
