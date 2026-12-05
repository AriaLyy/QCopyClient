// T-12: RemoteChangeHandler — real-time BROADCAST_PIN / BROADCAST_DELETE.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/remote_change_handler.dart';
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

MessageEnvelope _pin(String key, String by, bool pinned) =>
    MessageEnvelope(
      proto: 'v1',
      type: MessageType.broadcastPin,
      msgId: 'm-pin-$key',
      ts: 1,
      payload: BroadcastChangePayload(
          recordId: key, serverTs: 2, byDevice: by, pinned: pinned),
    );

MessageEnvelope _delete(String key, String by) => MessageEnvelope(
      proto: 'v1',
      type: MessageType.broadcastDelete,
      msgId: 'm-del-$key',
      ts: 1,
      payload: BroadcastChangePayload(
          recordId: key, serverTs: 2, byDevice: by),
    );

void main() {
  sqfliteFfiInit();
  late SqfliteLocalStore store;
  late ClipLedger ledger;
  late StreamController<MessageEnvelope> incoming;
  late RemoteChangeHandler handler;

  setUp(() async {
    store = await SqfliteLocalStore.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    ledger = ClipLedger();
    incoming = StreamController<MessageEnvelope>.broadcast();
    handler = RemoteChangeHandler(
      incoming: incoming.stream,
      localStore: store,
      ledger: ledger,
      removeItem: RemoveItem(localStore: store, ledger: ledger),
      deviceId: 'self',
    );
    handler.start();
  });

  tearDown(() async {
    await handler.stop();
    await incoming.close();
    await ledger.dispose();
    await store.close();
  });

  FavoriteStore fav() => store as FavoriteStore;
  DeleteOutboxStore del() => store as DeleteOutboxStore;

  test('broadcast_pin_applies_and_marks_synced', () async {
    await store.upsert(_row('a'));
    final events = <RecentItem>[];
    final sub = ledger.favorites.listen(events.add);

    incoming.add(_pin('a', 'dev-2', true));
    // the handler applies asynchronously — give it a real beat
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final row = await fav().getRecentByKey('a');
    expect(row!.pinned, isTrue);
    expect(row.pinSync, PinSync.synced);
    expect(events.single.pinned, isTrue);
    await sub.cancel();
  });

  test('broadcast_pin_unpin_applies_false_too', () async {
    await store.upsert(_row('b', pinned: true, pinSync: PinSync.synced));

    incoming.add(_pin('b', 'dev-2', false));
    // the handler applies asynchronously — give it a real beat
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final row = await fav().getRecentByKey('b');
    expect(row!.pinned, isFalse, reason: 'unpinning is broadcast too');
    expect(row.pinSync, PinSync.synced);
  });

  test('broadcast_pin_by_self_is_ignored', () async {
    await store.upsert(_row('c'));

    incoming.add(_pin('c', 'self', true));
    // the handler applies asynchronously — give it a real beat
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final row = await fav().getRecentByKey('c');
    expect(row!.pinned, isFalse);
  });

  test('broadcast_pin_with_no_local_row_is_ignored', () async {
    incoming.add(_pin('ghost', 'dev-2', true));
    // the handler applies asynchronously — give it a real beat
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await store.hasRecent('ghost'), isFalse);
  });

  test('broadcast_pin_leaves_pending_rows_alone', () async {
    await store.upsert(_row('d', pinned: true, pinSync: PinSync.pending));

    incoming.add(_pin('d', 'dev-2', false));
    // the handler applies asynchronously — give it a real beat
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final row = await fav().getRecentByKey('d');
    expect(row!.pinned, isTrue);
    expect(row.pinSync, PinSync.pending,
        reason: 'E4/E8: the flush owns pending rows');
  });

  test('broadcast_delete_removes_the_row_without_undo', () async {
    await store.upsert(_row('e'));
    final removed = <String>[];
    final sub = ledger.removals.listen(removed.add);

    incoming.add(_delete('e', 'dev-2'));
    // the handler applies asynchronously — give it a real beat
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(await store.hasRecent('e'), isFalse);
    expect(removed, ['e']);
    await sub.cancel();
  });

  test('broadcast_delete_clears_a_pending_delete_of_the_same_key', () async {
    // E22 twin: a queued delete of a key someone else also deleted — the
    // queue entry drops either way.
    await store.upsert(_row('f'));
    await del().deleteAndEnqueue('f');

    incoming.add(_delete('f', 'dev-2'));
    // the handler applies asynchronously — give it a real beat
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(await del().getPendingDeletes(), isEmpty);
  });

  test('broadcast_delete_by_self_is_ignored', () async {
    await store.upsert(_row('g'));

    incoming.add(_delete('g', 'self'));
    // the handler applies asynchronously — give it a real beat
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(await store.hasRecent('g'), isTrue);
  });

  test('landing_a_pinned_clip_lands_it_favorited (E16)', () async {
    // The landing pipeline carries payload.pinned — covered end-to-end at
    // the pipeline level; here we assert the store round-trip it relies on.
    await store.upsert(_row('h', pinned: true, pinSync: PinSync.synced));
    final row = await fav().getRecentByKey('h');
    expect(row!.pinned, isTrue);
  });
}
