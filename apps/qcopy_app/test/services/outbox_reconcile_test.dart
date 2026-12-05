// T-11: reconcile contract tests.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/outbox_sync.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The scripted hub for reconciliation: replies to FAVORITES_QUERY with a
/// configurable snapshot, records DELETE frames.
class _ScriptedHub implements ControlTransport {
  MessageEnvelope? reply; // one-shot
  final sentFrames = <MessageEnvelope>[];
  bool online = true;

  void enqueueSnapshot({
    required List<String> pinned,
    required List<String> missing,
    required List<String> deleted,
    required int deletedCursor,
    int ts = 42,
  }) {
    reply = MessageEnvelope(
      proto: 'v1',
      type: MessageType.favoritesSnapshot,
      msgId: 'hub-snap',
      ts: ts,
      payload: FavoritesSnapshotPayload(
        pinned: pinned,
        missing: missing,
        deleted: deleted
            .map((k) => DeletedKeyPayload(recordId: k, deletedAt: 1))
            .toList(),
        deletedCursor: deletedCursor,
      ),
    );
  }

  void enqueueError(String code, {int ts = 42}) {
    reply = MessageEnvelope(
      proto: 'v1',
      type: MessageType.error,
      msgId: 'hub-err',
      ts: ts,
      payload: ErrorPayload(code: code, reason: 'test', fatal: false),
    );
  }

  /// When set, every PIN request is answered with an accepted ack that
  /// echoes the request ts (a live hub confirming the flush).
  bool pinAck = false;

  @override
  bool get isOnline => online;

  @override
  Future<MessageEnvelope?> request(
    MessageEnvelope envelope, {
    required Duration timeout,
  }) async {
    sentFrames.add(envelope);
    if (envelope.type == MessageType.favoritesQuery) {
      final r = reply;
      reply = null;
      return r;
    }
    if (pinAck && envelope.type == MessageType.pin) {
      return MessageEnvelope(
        proto: 'v1',
        type: MessageType.ack,
        msgId: 'hub-ack',
        ts: envelope.ts,
        payload: AckPayload(
            serverTs: 0, accepted: true, recordId: envelope.payload is PinPayload ? (envelope.payload as PinPayload).recordId : null),
      );
    }
    return null;
  }
}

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
  late _ScriptedHub hub;
  late OutboxSync outbox;

  setUp(() async {
    store = await SqfliteLocalStore.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    ledger = ClipLedger();
    hub = _ScriptedHub();
    outbox = OutboxSync(
      localStore: store,
      ledger: ledger,
      transport: hub,
      removeItem: RemoveItem(localStore: store, ledger: ledger),
      ackTimeout: const Duration(milliseconds: 200),
    );
  });

  tearDown(() async {
    await ledger.dispose();
    await store.close();
  });

  FavoriteStore fav() => store as FavoriteStore;
  DeleteOutboxStore del() => store as DeleteOutboxStore;

  test('reconcile_applies_pinned_and_unpinned_from_the_snapshot', () async {
    // AC-8: a (unpin → none), b (stays synced, no-op), c (new favorite).
    await store.upsert(_row('a', pinned: true, pinSync: PinSync.synced));
    await store.upsert(_row('b', pinned: true, pinSync: PinSync.synced));
    await store.upsert(_row('c'));
    final events = <RecentItem>[];
    final sub = ledger.favorites.listen(events.add);

    hub.enqueueSnapshot(
      pinned: ['b', 'c'], // the hub's full favorite set
      missing: [],
      deleted: [],
      deletedCursor: 0,
    );

    final report = await outbox.reconcile();

    expect(report.skipped, isFalse);
    expect((await fav().getRecentByKey('a'))!.pinned, isFalse,
        reason: 'unpinned elsewhere — the local favorite clears');
    expect((await fav().getRecentByKey('a'))!.pinSync, PinSync.none);
    expect((await fav().getRecentByKey('b'))!.pinSync, PinSync.synced,
        reason: 'unchanged rows are not rewritten');
    expect((await fav().getRecentByKey('c'))!.pinned, isTrue);
    expect((await fav().getRecentByKey('c'))!.pinSync, PinSync.synced);
    expect(events.map((e) => e.dedupHash).toSet(), {'a', 'c'});
    await sub.cancel();
  });

  test('reconcile_favorites_an_item_another_device_favorited', () async {
    await store.upsert(_row('d'));
    hub.enqueueSnapshot(
      pinned: ['d'],
      missing: [],
      deleted: [],
      deletedCursor: 0,
    );

    await outbox.reconcile();

    final row = await fav().getRecentByKey('d');
    expect(row!.pinned, isTrue);
    expect(row.pinSync, PinSync.synced);
  });

  test('reconcile_keeps_local_only_favorites', () async {
    // E7: NOT_FOUND → localOnly; a later reconcile must NOT clear it.
    await store.upsert(_row('e', pinned: true, pinSync: PinSync.localOnly));
    hub.enqueueSnapshot(
      pinned: [],
      missing: ['e'],
      deleted: [],
      deletedCursor: 0,
    );

    await outbox.reconcile();

    final row = await fav().getRecentByKey('e');
    expect(row!.pinned, isTrue, reason: 'local-only survives reconcile');
    expect(row.pinSync, PinSync.localOnly);
  });

  test('reconcile_never_touches_pending_rows', () async {
    // E8: the flush owns pending rows.
    await store.upsert(_row('p', pinned: true, pinSync: PinSync.pending));
    hub.enqueueSnapshot(
      pinned: [],
      missing: [],
      deleted: [],
      deletedCursor: 0,
    );

    await outbox.reconcile();

    final row = await fav().getRecentByKey('p');
    expect(row!.pinned, isTrue);
    expect(row.pinSync, PinSync.pending,
        reason: 'the snapshot must not overwrite a pending state');
  });

  test('reconcile_skips_on_schema_invalid_and_keeps_local_state', () async {
    await store.upsert(_row('f', pinned: true, pinSync: PinSync.localOnly));
    hub.enqueueError('SCHEMA_INVALID');

    final report = await outbox.reconcile();

    expect(report.skipped, isTrue, reason: 'AC-18');
    final row = await fav().getRecentByKey('f');
    expect(row!.pinned, isTrue);
    expect(row.pinSync, PinSync.localOnly,
        reason: 'E15: local state untouched');
    expect(hub.sentFrames.single.type, MessageType.favoritesQuery);
  });

  test('reconcile_skips_on_timeout', () async {
    await store.upsert(_row('g', pinned: true, pinSync: PinSync.synced));
    // No reply queued → request returns null after the (short) budget.

    final report = await outbox.reconcile();

    expect(report.skipped, isTrue);
    expect((await fav().getRecentByKey('g'))!.pinSync, PinSync.synced);
  });

  test('reconcile_failure_leaves_local_state_untouched_and_retries_next',
      () async {
    await store.upsert(_row('h', pinned: true, pinSync: PinSync.localOnly));
    hub.enqueueError('INTERNAL');
    await outbox.reconcile();

    // Next reconnect: a snapshot now arrives — the retry applies it.
    hub.enqueueSnapshot(
      pinned: [],
      missing: ['h'],
      deleted: [],
      deletedCursor: 0,
    );
    await outbox.reconcile();

    expect((await fav().getRecentByKey('h'))!.pinSync, PinSync.localOnly);
  });

  test('reconcile_applies_the_delete_stream_and_saves_the_cursor', () async {
    // AC-25 / E17: the offline device removes at reconcile time.
    await store.upsert(_row('gone'));
    hub.enqueueSnapshot(
      pinned: [],
      missing: [],
      deleted: ['gone'],
      deletedCursor: 1700000000456,
    );

    final report = await outbox.reconcile();

    expect(await store.hasRecent('gone'), isFalse,
        reason: 'the delete stream removed the row');
    expect(report.appliedRemovals, 1);
    expect(await del().getDeletedCursor(), 1700000000456);
  });

  test('onOnline_flushes_before_reconcile_and_leaves_pending_untouched',
      () async {
    // AC-10 / E9: flush first, then reconcile. A has a pending favorite X;
    // the snapshot says X is NOT pinned (B unpinned meanwhile) — the flush
    // re-pins it and the reconcile must not undo the flush result.
    await store.upsert(_row('x', serverTs: 1, pinned: true, pinSync: PinSync.pending));
    // Flush will claim X's PIN…
    hub.pinAck = true;
    // The scripted snapshot reflects the hub AFTER the flush: X is pinned
    // there now (a real hub's snapshot is captured post-flush).
    hub.enqueueSnapshot(
      pinned: ['x'],
      missing: [],
      deleted: [],
      deletedCursor: 0,
    );

    await outbox.onOnline();

    final frames = hub.sentFrames;
    final flushIndex = frames.indexWhere((f) => f.type == MessageType.pin);
    final queryIndex = frames.indexWhere((f) => f.type == MessageType.favoritesQuery);
    expect(flushIndex, greaterThanOrEqualTo(0));
    expect(queryIndex, greaterThan(flushIndex),
        reason: 'E9: flush (deletes→favorites) strictly before reconcile');

    final row = await fav().getRecentByKey('x');
    expect(row!.pinned, isTrue);
    expect(row.pinSync, PinSync.synced,
        reason: 'AC-10: the flush result stands (last arrival wins)');
    expect(await fav().getPendingFavorites(), isEmpty);
  });
}
