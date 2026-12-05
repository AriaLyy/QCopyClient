// T-10 RED/GREEN: outbox flush contract tests (AC-T10-1..9, minus the
// session-ordering one which lives in sync_session_test.dart).
//
// The store is the REAL kernel store (in-memory sqlite); the hub is a
// scripted fake transport whose replies are claimed by ts and record_id.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/outbox_sync.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The scripted hub: replies are queued per send and claimed by ts +
/// record_id, exactly like the real session seam.
class _FakeHub implements ControlTransport {
  final replies = <MessageEnvelope?>[];
  final sentFrames = <MessageEnvelope>[];
  bool online = true;
  int _seq = 0;

  void enqueueAck(
    int ts, {
    required bool accepted,
    String? recordId,
    String? code,
  }) =>
      replies.add(MessageEnvelope(
        proto: 'v1',
        type: MessageType.ack,
        msgId: 'hub-${_seq++}',
        ts: ts,
        payload: AckPayload(
          serverTs: 0,
          accepted: accepted,
          code: code,
          recordId: recordId,
        ),
      ));

  void enqueueError(int ts, String code) =>
      replies.add(MessageEnvelope(
        proto: 'v1',
        type: MessageType.error,
        msgId: 'hub-${_seq++}',
        ts: ts,
        payload: ErrorPayload(code: code, reason: 'test', fatal: false),
      ));

  @override
  bool get isOnline => online;

  /// Hook for tests that must act while the frame is in flight (E5).
  Future<void> Function()? onRequest;

  @override
  Future<MessageEnvelope?> request(
    MessageEnvelope envelope, {
    required Duration timeout,
  }) async {
    await onRequest?.call();
    sentFrames.add(envelope);
    if (replies.isEmpty) return null;
    return replies.removeAt(0);
  }
}

RecentItem _row(
  String hash, {
  int serverTs = 1_000,
  bool pinned = false,
  PinSync pinSync = PinSync.none,
  String payload = 'text:x',
}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: payload,
      serverTs: serverTs,
      clientTs: serverTs,
      pinned: pinned,
      pinSync: pinSync,
    );

void main() {
  sqfliteFfiInit();
  late SqfliteLocalStore store;
  late ClipLedger ledger;
  late _FakeHub hub;
  late OutboxSync outbox;

  setUp(() async {
    store = await SqfliteLocalStore.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    ledger = ClipLedger();
    hub = _FakeHub();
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

  // Local getters are not a thing in Dart — helper closures instead.
  FavoriteStore fav() => store as FavoriteStore;
  DeleteOutboxStore del() => store as DeleteOutboxStore;

  test('flush_delivers_every_pending_change_and_marks_synced', () async {
    // Offline: 2 favorites set + 1 cancelled (three pending rows).
    await fav().setPinSync('a', PinSync.pending);
    await store.upsert(_row('a', serverTs: 1, pinned: true, pinSync: PinSync.pending));
    await store.upsert(_row('b', serverTs: 2, pinned: true, pinSync: PinSync.pending));
    await store.upsert(_row('c', serverTs: 3, pinned: false, pinSync: PinSync.pending));
    hub.enqueueAck(1, accepted: true, recordId: 'a');
    hub.enqueueAck(2, accepted: true, recordId: 'b');
    hub.enqueueAck(3, accepted: true, recordId: 'c');

    final report = await outbox.flush();

    expect(hub.sentFrames, hasLength(3));
    expect(hub.sentFrames.every((f) => f.type == MessageType.pin), isTrue);
    expect(report.favoritesConfirmed, 3);
    expect(report.stopped, isFalse);
    expect(await fav().getPendingFavorites(), isEmpty);
    expect((await fav().getRecentByKey('a'))!.pinSync, PinSync.synced);
    // The unpin row collapses to none.
    expect((await fav().getRecentByKey('c'))!.pinSync, PinSync.none);
  });

  test('flush_sends_pin_with_the_item_key', () async {
    await store.upsert(_row('k', pinned: true, pinSync: PinSync.pending));
    hub.enqueueAck(0, accepted: true, recordId: 'k');

    await outbox.flush();

    final frame = hub.sentFrames.single;
    expect(frame.type, MessageType.pin);
    final payload = frame.payload as PinPayload;
    expect(payload.recordId, 'k', reason: 'the content key, not a hub UUID');
    expect(payload.pinned, isTrue);
  });

  test('not_found_keeps_the_favorite_as_local_only', () async {
    await store.upsert(_row('gone', pinned: true, pinSync: PinSync.pending));
    hub.enqueueAck(0, accepted: false, code: 'NOT_FOUND', recordId: 'gone');

    final report = await outbox.flush();

    final row = await fav().getRecentByKey('gone');
    expect(row!.pinned, isTrue, reason: 'the favorite stays');
    expect(row.pinSync, PinSync.localOnly);
    expect(await fav().getPendingFavorites(), isEmpty);
    expect(report.favoritesConfirmed, 1);
  });

  test('flush_stops_on_timeout_and_leaves_the_rest_pending', () async {
    await store.upsert(_row('x', serverTs: 1, pinned: true, pinSync: PinSync.pending));
    await store.upsert(_row('y', serverTs: 2, pinned: true, pinSync: PinSync.pending));
    hub.enqueueAck(0, accepted: true, recordId: 'x');
    // No reply for the second frame — the round stops there.

    final report = await outbox.flush();

    expect(hub.sentFrames, hasLength(2));
    expect(report.favoritesConfirmed, 1);
    expect(report.stopped, isTrue);
    final pending = await fav().getPendingFavorites();
    expect(pending.map((r) => r.dedupHash), ['y']);
  });

  test('flush_is_idempotent', () async {
    await store.upsert(_row('idem', pinned: true, pinSync: PinSync.pending));
    hub.enqueueAck(0, accepted: true, recordId: 'idem');

    final first = await outbox.flush();
    final second = await outbox.flush();

    expect(first.favoritesConfirmed, 1);
    expect(second.favoritesSent, 0, reason: 'nothing pending anymore');
    expect(hub.sentFrames, hasLength(1));
  });

  test('revoked_device_keeps_pending_until_repaired', () async {
    await store.upsert(_row('z', pinned: true, pinSync: PinSync.pending));
    hub.online = false;

    final report = await outbox.flush();

    expect(report.stopped, isTrue);
    expect(hub.sentFrames, isEmpty);
    expect((await fav().getRecentByKey('z'))!.pinSync, PinSync.pending,
        reason: 'E6: both the favorite and the pending entry survive');
    expect(await fav().getPendingFavorites(), hasLength(1));
  });

  test('flush_delivers_pending_deletes_before_favorites', () async {
    await store.upsert(_row('d1', serverTs: 1));
    await store.upsert(_row('f1', serverTs: 2, pinned: true, pinSync: PinSync.pending));
    await del().deleteAndEnqueue('d1');
    hub.enqueueAck(0, accepted: true, recordId: 'd1');
    hub.enqueueAck(0, accepted: true, recordId: 'f1');

    final report = await outbox.flush();

    expect(hub.sentFrames.first.type, MessageType.delete,
        reason: 'deletes go first (E9)');
    expect(hub.sentFrames.last.type, MessageType.pin);
    expect((hub.sentFrames.first.payload as DeletePayload).recordId, 'd1');
    expect(report.deletesConfirmed, 1);
    expect(report.favoritesConfirmed, 1);
  });

  test('not_found_drops_the_pending_delete', () async {
    await store.upsert(_row('already', serverTs: 1));
    await del().deleteAndEnqueue('already');
    hub.enqueueAck(0, accepted: false, code: 'NOT_FOUND', recordId: 'already');

    final report = await outbox.flush();

    expect(report.deletesConfirmed, 1,
        reason: 'NOT_FOUND on a delete is a confirmation (rule 11)');
    expect(await del().getPendingDeletes(), isEmpty);
  });

  test('flush_ignores_an_ack_that_echoes_another_key', () async {
    await store.upsert(_row('mine', pinned: true, pinSync: PinSync.pending));
    // A favorite's ack for ANOTHER key lands first; the resend gets ours.
    hub.enqueueAck(0, accepted: true, recordId: 'someone-else');
    hub.enqueueAck(0, accepted: true, recordId: 'mine');

    final report = await outbox.flush();

    // The foreign ack was discarded (no local apply), the resend claimed.
    expect(hub.sentFrames, hasLength(2), reason: 'one idempotent resend');
    expect((await fav().getRecentByKey('mine'))!.pinSync, PinSync.synced);
    expect(report.favoritesConfirmed, 1);
  });

  test(
    'e5_discards_an_answer_for_a_row_that_moved_on',
    () async {
    await store.upsert(_row('fast', pinned: true, pinSync: PinSync.pending));
    hub.enqueueAck(0, accepted: true, recordId: 'fast');

    // The user toggles again WHILE the frame flies: the row reads
    // (false, pending) by the time the hub answers.
    hub.onRequest = () => store.upsert(
      _row('fast', serverTs: 1, pinned: false, pinSync: PinSync.pending),
    );
    final events = <RecentItem>[];
    final sub = ledger.favorites.listen(events.add);

    await outbox.flush();
    await Future<void>.delayed(Duration.zero);

    final row = await fav().getRecentByKey('fast');
    expect(row!.pinned, isFalse);
    expect(row.pinSync, PinSync.pending,
        reason: 'the newer local state stays pending and wins');
    expect(events, isEmpty, reason: 'no ledger event for a discarded answer');
    await sub.cancel();
  },
  );

  test('logs_each_flush_result_without_content', () async {
    await store.upsert(_row('logged', serverTs: 1, payload: 'text:SECRET-BODY'));
    await store.upsert(
      _row('logged2', serverTs: 2, pinned: true, pinSync: PinSync.pending),
    );
    await del().deleteAndEnqueue('logged');
    hub.enqueueAck(0, accepted: true, recordId: 'logged');
    hub.enqueueAck(0, accepted: true, recordId: 'logged2');

    final logs = <String>[];
    await runZoned<Future<OutboxFlushReport>>(
      () => outbox.flush(),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => logs.add(line),
      ),
    );

    final favLogs = logs.where((l) => l.contains('[qcopy][fav.flush]'));
    expect(favLogs, isNotEmpty);
    expect(favLogs.join('\n').contains('SECRET-BODY'), isFalse,
        reason: 'P1-3: no content body in the log');
    expect(favLogs.join('\n').contains('DELETE key=logged'), isTrue);
    expect(favLogs.join('\n').contains('PIN key=logged2'), isTrue);
  });
}
