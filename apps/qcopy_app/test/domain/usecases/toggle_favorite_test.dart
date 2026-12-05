// T-9 RED: contract tests for ToggleFavorite (local-first favorite toggling)
// and the ledger change streams.
//
// AC-T9-1 toggle_offline_applies_locally_and_marks_pending
// AC-T9-2 double_toggle_keeps_only_the_latest_state
// AC-T9-3 deleting_a_pending_favorite_leaves_nothing_to_send (shared w/ T-13)
// AC-T9-4 logs_local_apply_without_content
//
// The store under test is the REAL kernel store (in-memory sqlite) — the
// pending marker is a persisted column, so a fake would prove nothing.
import 'dart:async';

import 'package:qcopy_app/domain/usecases/toggle_favorite.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_test/flutter_test.dart';

RecentItem _textRow(
  String hash, {
  int serverTs = 1_000,
  bool pinned = false,
  PinSync pinSync = PinSync.none,
  String payload = 'text:hello',
}) => RecentItem(
  dedupHash: hash,
  type: ClipItemType.text,
  payload: payload,
  serverTs: serverTs,
  clientTs: serverTs,
  sourceDevice: 'dev-1',
  sourceApp: 'test',
  pinned: pinned,
  pinSync: pinSync,
);

void main() {
  sqfliteFfiInit();
  late SqfliteLocalStore store;
  late ClipLedger ledger;
  late ToggleFavorite toggle;

  setUp(() async {
    store = await SqfliteLocalStore.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    ledger = ClipLedger();
    toggle = ToggleFavorite(localStore: store, ledger: ledger);
  });

  tearDown(() async {
    await ledger.dispose();
    await store.close();
  });

  test('toggle_offline_applies_locally_and_marks_pending', () async {
    // The use case takes NO transport seam at all (see its constructor):
    // an offline toggle cannot fail structurally, and no hub frame can be
    // sent from here. PinItem is still wired for the notifiers until T-14;
    // ToggleFavorite must leave it completely untouched.
    await store.upsert(_textRow('k1'));

    final row = await toggle.toggle(_textRow('k1'));

    expect(row, isNotNull);
    expect(row!.pinned, isTrue);
    expect(row.pinSync, PinSync.pending);
    final stored = await (store as FavoriteStore).getRecentByKey('k1');
    expect(stored!.pinned, isTrue);
    expect(stored.pinSync, PinSync.pending);
  });

  test('toggle_offline_applies_locally_and_marks_pending emits on the ledger',
      () async {
    await store.upsert(_textRow('k1'));
    final events = <RecentItem>[];
    final sub = ledger.favorites.listen(events.add);

    await toggle.toggle(_textRow('k1'));
    await Future<void>.delayed(Duration.zero);

    expect(events, hasLength(1));
    expect(events.single.dedupHash, 'k1');
    expect(events.single.pinned, isTrue);
    expect(events.single.pinSync, PinSync.pending);
    await sub.cancel();
  });

  test('double_toggle_keeps_only_the_latest_state', () async {
    await store.upsert(_textRow('k2'));

    // Two rapid toggles: favorite, then unfavorite. The LAST state wins and
    // the outbox (pending rows) carries exactly one row — the record merges.
    final first = await toggle.toggle(_textRow('k2'));
    final second = await toggle.toggle(_textRow('k2'));

    expect(first!.pinned, isTrue);
    expect(second!.pinned, isFalse);
    final stored = await (store as FavoriteStore).getRecentByKey('k2');
    expect(stored!.pinned, isFalse);
    expect(stored.pinSync, PinSync.pending,
        reason: 'the unpin still has to reach the hub');
    expect(await (store as FavoriteStore).getPendingFavorites(), hasLength(1),
        reason: 'one record, one merged pending entry');

    // …and a third toggle re-favorites: back to (true, pending).
    final third = await toggle.toggle(_textRow('k2'));
    expect(third!.pinned, isTrue);
    expect(third.pinSync, PinSync.pending);
  });

  test('unfavoriting_a_local_only_favorite_has_nothing_to_send', () async {
    // AC-T2-4 downstream: NOT_FOUND made this row localOnly; the hub has no
    // record, so the unpin must end at (false, none), not queue a frame.
    await store.upsert(
      _textRow('k3', pinned: true, pinSync: PinSync.localOnly),
    );

    final row = await toggle.toggle(_textRow('k3'));

    expect(row!.pinned, isFalse);
    expect(row.pinSync, PinSync.none);
    expect(await (store as FavoriteStore).getPendingFavorites(), isEmpty);
  });

  test('deleting_a_pending_favorite_leaves_nothing_to_send', () async {
    // AC-T9-3 / E11 (the use-case-and-ledger half; the UI counters are
    // AC-T13-3's side). Rows hard-delete, so the pending marker dies with the
    // row — no orphaned favorite to flush.
    await store.upsert(_textRow('k4', pinned: true, pinSync: PinSync.pending));
    expect(await (store as FavoriteStore).getPendingFavorites(), hasLength(1));
    final removals = <String>[];
    final sub = ledger.removals.listen(removals.add);

    await store.delete('k4');
    ledger.emitRemoval('k4');
    await Future<void>.delayed(Duration.zero);

    expect(await (store as FavoriteStore).getPendingFavorites(), isEmpty);
    expect(removals, ['k4']);
    await sub.cancel();
  });

  test('toggle_returns_null_for_a_row_that_vanished', () async {
    // A concurrent delete must not resurrect the row.
    final row = await toggle.toggle(_textRow('gone'));
    expect(row, isNull);
    expect(await (store as FavoriteStore).getRecentByKey('gone'), isNull);
  });

  test('logs_local_apply_without_content', () async {
    await store.upsert(_textRow('k5', payload: 'text:SECRET-CONTENT'));

    final logs = <String>[];
    await runZoned<Future<void>>(
      () => toggle.toggle(_textRow('k5')),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => logs.add(line),
      ),
    );

    final favLogs = logs.where((l) => l.contains('[qcopy][fav.local]'));
    expect(favLogs, hasLength(1));
    expect(favLogs.single.contains('k5'), isTrue);
    expect(favLogs.single.contains('pinned=true'), isTrue);
    expect(favLogs.single.contains('sync=pending'), isTrue);
    expect(favLogs.single.contains('SECRET-CONTENT'), isFalse,
        reason: 'the content body never reaches the log');
  });
}
