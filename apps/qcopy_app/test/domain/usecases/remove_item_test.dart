// T-13 contract tests: RemoveItem — local-first deletion with undo.
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

RecentItem _row(
  String hash, {
  int serverTs = 1_000,
  bool pinned = false,
  PinSync pinSync = PinSync.none,
}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: 'text:x',
      serverTs: serverTs,
      clientTs: serverTs,
      pinned: pinned,
      pinSync: pinSync,
    );

void main() {
  sqfliteFfiInit();
  late SqfliteLocalStore store;
  late ClipLedger ledger;
  late RemoveItem removeItem;

  setUp(() async {
    store = await SqfliteLocalStore.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    ledger = ClipLedger();
    removeItem = RemoveItem(localStore: store, ledger: ledger);
  });

  tearDown(() async {
    await ledger.dispose();
    await store.close();
  });

  DeleteOutboxStore del() => store as DeleteOutboxStore;
  FavoriteStore fav() => store as FavoriteStore;

  test('delete_locally_queues_the_item_key', () async {
    // AC-T13-1: the delete stands locally AND reaches the hub — the key
    // enters the outbox in the SAME transaction as the row delete.
    await store.upsert(_row('k1'));

    final ok = await removeItem.deleteLocally(_row('k1'));

    expect(ok, isTrue);
    expect(await store.hasRecent('k1'), isFalse, reason: 'row hard-deleted');
    expect(await del().getPendingDeletes(), ['k1'],
        reason: 'the hub still holds this record — the delete goes out');
  });

  test('remove_announces_on_the_ledger_removals_stream', () async {
    await store.upsert(_row('k2'));
    final events = <String>[];
    final sub = ledger.removals.listen(events.add);

    await removeItem.deleteLocally(_row('k2'));
    await Future<void>.delayed(Duration.zero);

    expect(events, ['k2']);
    await sub.cancel();
  });

  test('undo_restores_the_row_and_withdraws_the_pending_delete', () async {
    // AC-T13-4 / E23: undo inside the window reinstates BOTH atomically —
    // the delete never reaches the hub.
    final row = _row('k3', pinned: true, pinSync: PinSync.pending);
    await store.upsert(row);
    await removeItem.deleteLocally(row);
    expect(await del().getPendingDeletes(), ['k3']);

    final ok = await removeItem.undo(row);
    expect(ok, isTrue);

    expect(await del().getPendingDeletes(), isEmpty);
    final restored = await fav().getRecentByKey('k3');
    expect(restored, isNotNull);
    expect(restored!.pinned, isTrue,
        reason: 'an undone delete of a favorite is still a favorite');
    expect(restored.pinSync, PinSync.pending);
  });

  // 2026-12 用户报告「删除完成后,点击撤销,无法进行撤销」: restoreAndDequeue
  // 只把行写回存储,已打开页面的内存列表靠 ledger 事件驱动 —— 删除走
  // removals 事件把行摘掉,撤销却不发任何事件,页面的列表永远停在已删状态
  // (库和待发队列都是对的,用户看到的却是「撤销无效」)。
  // 门控契约: undo 必须在 ledger 流上广播恢复(复用 record 的落地事件)。
  test('undo_announces_the_reinstatement_on_the_ledger_stream', () async {
    await store.upsert(_row('k6'));
    await removeItem.deleteLocally(_row('k6'));

    final landed = <ClipLanded>[];
    final sub = ledger.stream.listen(landed.add);

    final ok = await removeItem.undo(_row('k6'));
    expect(ok, isTrue);
    await Future<void>.delayed(Duration.zero);

    expect(landed, hasLength(1),
        reason: 'undo 必须广播恢复事件 —— 否则所有开放面的列表停在已删状态');
    expect(landed.single.item.dedupHash, 'k6');
    expect(landed.single.item.payload, contains('text:x'));
    await sub.cancel();
  });

  test('applyRemote_deletes_the_row_and_clears_a_queued_delete', () async {
    await store.upsert(_row('k4'));
    await store.upsert(_row('k5'));
    await del().deleteAndEnqueue('k5');

    expect(await removeItem.applyRemote('k4'), isTrue);
    expect(await store.hasRecent('k4'), isFalse);
    expect(await removeItem.applyRemote('k5'), isFalse,
        reason: 'the row was already gone locally');
    expect(await del().getPendingDeletes(), isEmpty,
        reason: 'the queued delete of k5 is dropped either way');

    expect(await removeItem.applyRemote('never-there'), isFalse);
  });

  test('deleting_a_pending_favorite_leaves_nothing_to_send', () async {
    // AC-T13-3 / E11 (use-case half): the pending favorite dies WITH the
    // row — no orphaned favorite to flush after the delete.
    await store.upsert(_row('k6', pinned: true, pinSync: PinSync.pending));
    expect(await fav().getPendingFavorites(), hasLength(1));

    await removeItem.deleteLocally(_row('k6'));

    expect(await fav().getPendingFavorites(), isEmpty,
        reason: 'no orphaned favorite survives the row delete');
    expect(await del().getPendingDeletes(), ['k6']);
  });

  test('a_store_without_the_outbox_capability_reports_false', () async {
    final ok = await RemoveItem(localStore: _PlainStore(), ledger: ledger)
        .deleteLocally(_row('x'));
    expect(ok, isFalse, reason: 'the caller keeps its old immediate delete');
  });
}

/// A LocalStore with no FavoriteStore/DeleteOutboxStore capability.
class _PlainStore implements LocalStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
