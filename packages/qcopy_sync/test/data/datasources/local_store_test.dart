// Unit tests for LocalStore (T-15 / AC-T15-1 + AC-T15-2).
//
// Covers cursor persistence (AC-T15-1) and recent-item upsert/getRecent/delete
// (AC-T15-2) using an in-memory sqflite_common_ffi database.

// Schema v3 (favorites iteration, T-8) adds the favorite sync state, the
// pending-delete outbox and the delete cursor.
import 'dart:io';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

void main() {
  // FFI driver is required for pure-Dart (non-Flutter) SQLite on desktop.
  sqfliteFfiInit();

  late SqfliteLocalStore store;

  setUp(() async {
    store = await SqfliteLocalStore.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
  });

  tearDown(() async {
    await store.close();
  });

  group('AC-T15-1 cursor persistence', () {
    test('getCursor returns null when cursor has never been set', () async {
      final cursor = await store.getCursor();
      expect(cursor, isNull);
    });

    test('setCursor then getCursor returns the same server_ts', () async {
      const serverTs = 1722672000000; // arbitrary unix ms
      await store.setCursor(serverTs);
      expect(await store.getCursor(), serverTs);
    });

    test('setCursor overwrites the previous value', () async {
      await store.setCursor(1000);
      await store.setCursor(2000);
      expect(await store.getCursor(), 2000);
    });
  });

  group('AC-T15-2 recent items', () {
    RecentItem textItem({
      required String hash,
      required int serverTs,
      String payload = 'hello',
    }) {
      return RecentItem(
        dedupHash: hash,
        type: ClipItemType.text,
        payload: payload,
        serverTs: serverTs,
        clientTs: serverTs,
        sourceDevice: 'dev-1',
        sourceApp: 'test-app',
        pinned: false,
      );
    }

    test('upsert a new item then getRecent returns it', () async {
      final item = textItem(hash: 'aaa', serverTs: 1000);
      await store.upsert(item);

      final recent = await store.getRecent(10);
      expect(recent, hasLength(1));
      expect(recent.first.dedupHash, 'aaa');
      expect(recent.first.payload, 'hello');
    });

    test('getRecent returns items ordered by server_ts DESC', () async {
      await store.upsert(textItem(hash: 'old', serverTs: 1000));
      await store.upsert(textItem(hash: 'new', serverTs: 3000));
      await store.upsert(textItem(hash: 'mid', serverTs: 2000));

      final recent = await store.getRecent(10);
      expect(recent.map((e) => e.dedupHash).toList(), ['new', 'mid', 'old']);
    });

    test('upsert with an existing dedup_hash updates the record', () async {
      await store.upsert(textItem(hash: 'dup', serverTs: 1000, payload: 'v1'));
      await store.upsert(textItem(hash: 'dup', serverTs: 2000, payload: 'v2'));

      final recent = await store.getRecent(10);
      expect(recent, hasLength(1));
      expect(recent.first.payload, 'v2');
      expect(recent.first.serverTs, 2000);
    });

    test('getRecent respects the limit', () async {
      for (var i = 0; i < 5; i++) {
        await store.upsert(textItem(hash: 'h$i', serverTs: 1000 + i));
      }

      final recent = await store.getRecent(3);
      expect(recent, hasLength(3));
      // newest three by server_ts desc
      expect(recent.map((e) => e.dedupHash).toList(), ['h4', 'h3', 'h2']);
    });

    test('getRecent on an empty store returns an empty list', () async {
      expect(await store.getRecent(10), isEmpty);
    });

    test('delete removes the item identified by dedup_hash', () async {
      await store.upsert(textItem(hash: 'keep', serverTs: 1000));
      await store.upsert(textItem(hash: 'gone', serverTs: 2000));

      await store.delete('gone');

      final recent = await store.getRecent(10);
      expect(recent, hasLength(1));
      expect(recent.first.dedupHash, 'keep');
    });

    test('delete a non-existent key is a no-op', () async {
      await store.upsert(textItem(hash: 'keep', serverTs: 1000));
      await store.delete('does-not-exist');

      expect(await store.getRecent(10), hasLength(1));
    });
  });

  group('T-F09 queue snapshot slot', () {
    test('getQueueSnapshot returns null when nothing was persisted', () async {
      expect(await store.getQueueSnapshot(), isNull);
    });

    test('setQueueSnapshot then getQueueSnapshot round-trips the blob',
        () async {
      await store.setQueueSnapshot('[{"type":"text"}]');

      expect(await store.getQueueSnapshot(), '[{"type":"text"}]');
    });

    test('setQueueSnapshot overwrites the previous blob', () async {
      await store.setQueueSnapshot('[1]');
      await store.setQueueSnapshot('[1,2]');

      expect(await store.getQueueSnapshot(), '[1,2]');
    });

    test('setQueueSnapshot(null) clears the slot', () async {
      await store.setQueueSnapshot('[1]');

      await store.setQueueSnapshot(null);

      expect(await store.getQueueSnapshot(), isNull);
    });
  });

  group('§2.6 RecentLookupStore.hasRecent', () {
    RecentItem item(String hash, {int serverTs = 1000}) => RecentItem(
          dedupHash: hash,
          type: ClipItemType.text,
          payload: 'x',
          serverTs: serverTs,
          clientTs: serverTs,
        );

    test('an unknown hash is not recent', () async {
      expect(await store.hasRecent('nope'), isFalse);
    });

    test('true after upsert, false again after delete', () async {
      await store.upsert(item('seen'));
      expect(await store.hasRecent('seen'), isTrue);

      await store.delete('seen');
      expect(await store.hasRecent('seen'), isFalse);
    });
  });


  group('T-8 schema v3 · favorites and the delete outbox', () {
    RecentItem item(
      String hash, {
      int serverTs = 1000,
      bool pinned = false,
      PinSync pinSync = PinSync.none,
    }) =>
        RecentItem(
          dedupHash: hash,
          type: ClipItemType.text,
          payload: 'x-$hash',
          serverTs: serverTs,
          clientTs: serverTs,
          pinned: pinned,
          pinSync: pinSync,
        );

    // A file-backed store is the only way to prove persistence: an in-memory
    // database is gone once closed.
    late Directory dir;
    late String dbPath;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('qcopy-t8-');
      dbPath = '${dir.path}${Platform.pathSeparator}store.db';
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    Future<SqfliteLocalStore> openFile() =>
        SqfliteLocalStore.open(dbPath: dbPath, factory: databaseFactoryFfi);

    test('getRecentWithFavorites_keeps_favorites_beyond_the_unpinned_window',
        () async {
      await store.upsert(item('fav', serverTs: 1, pinned: true));
      for (var i = 0; i < 300; i++) {
        await store.upsert(item('new-$i', serverTs: 1000 + i));
      }

      final visible = await store.getRecentWithFavorites(unpinnedLimit: 200);

      final favorites = visible.where((e) => e.pinned).toList();
      expect(favorites.map((e) => e.dedupHash), ['fav']);
      expect(visible, hasLength(201));
      // The plain window is what dropped it before.
      expect(
        (await store.getRecent(200)).map((e) => e.dedupHash),
        isNot(contains('fav')),
      );
    });

    test('getRecentWithFavorites_caps_favorites_and_keeps_the_rest_stored',
        () async {
      for (var i = 0; i < 1001; i++) {
        await store.upsert(item('fav-$i', serverTs: i, pinned: true));
      }
      await store.upsert(item('plain', serverTs: 5000));

      final visible = await store.getRecentWithFavorites(unpinnedLimit: 200);

      final favorites = visible.where((e) => e.pinned).toList();
      expect(favorites, hasLength(kFavoriteLoadLimit));
      // The newest 1000 load; the oldest one stays stored, not lost.
      expect(favorites.map((e) => e.dedupHash), isNot(contains('fav-0')));
      expect(await store.getPinnedKeys(), hasLength(1001));
      expect(visible.map((e) => e.dedupHash).first, 'plain');
    });

    test('getRecentWithFavorites_returns_unpinned_newest_first', () async {
      await store.upsert(item('fav', serverTs: 100, pinned: true));
      await store.upsert(item('a', serverTs: 5000));
      await store.upsert(item('b', serverTs: 3000));
      await store.upsert(item('c', serverTs: 9000));

      final visible = await store.getRecentWithFavorites(unpinnedLimit: 2);

      // Unpinned part = newest two; the whole list is ordered by server_ts.
      expect(visible.map((e) => e.dedupHash).toList(), ['c', 'a', 'fav']);
      expect(
        (await store.getRecentWithFavorites(unpinnedLimit: 10))
            .map((e) => e.dedupHash)
            .toList(),
        ['c', 'a', 'b', 'fav'],
      );
    });

    test('pinned_and_pending_survive_reopen', () async {
      var fileStore = await openFile();
      await fileStore.upsert(item('fav', pinned: true, pinSync: PinSync.pending));
      await fileStore.close();

      fileStore = await openFile();
      final row = await fileStore.getRecentByKey('fav');

      expect(row, isNotNull);
      expect(row!.pinned, isTrue);
      expect(row.pinSync, PinSync.pending);
      expect(await fileStore.getPendingFavorites(), hasLength(1));
      await fileStore.close();
    });

    test('upgrade_from_v2_adds_pin_sync_defaulting_to_none', () async {
      // Laid out exactly as the previous release's v2 schema did.
      final v2 = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE cursor ('
              'id INTEGER PRIMARY KEY, server_ts INTEGER NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE recent_items ('
              'dedup_hash TEXT PRIMARY KEY, type TEXT NOT NULL, payload TEXT, '
              'server_ts INTEGER NOT NULL, client_ts INTEGER NOT NULL, '
              'source_device TEXT, source_app TEXT, '
              'pinned INTEGER NOT NULL DEFAULT 0)',
            );
            await db.execute(
              'CREATE INDEX idx_recent_server_ts ON recent_items (server_ts DESC)',
            );
            await db.execute(
              'CREATE TABLE queue_snapshot (id INTEGER PRIMARY KEY, json TEXT)',
            );
          },
        ),
      );
      await v2.insert('cursor', {'id': 0, 'server_ts': 777});
      await v2.insert('recent_items', {
        'dedup_hash': 'old',
        'type': 'text',
        'payload': 'kept',
        'server_ts': 500,
        'client_ts': 400,
        'pinned': 1,
      });
      await v2.close();

      final upgraded = await openFile();

      // Existing rows and the sync cursor are untouched; no backfill.
      expect(await upgraded.getCursor(), 777);
      expect(await upgraded.getDeletedCursor(), 0);
      final row = await upgraded.getRecentByKey('old');
      expect(row!.payload, 'kept');
      expect(row.pinned, isTrue);
      expect(row.pinSync, PinSync.none);
      expect(await upgraded.getPendingFavorites(), isEmpty);
      await upgraded.close();
    });

    test('delete_and_enqueue_survive_reopen', () async {
      var fileStore = await openFile();
      await fileStore.upsert(item('gone', serverTs: 2000));
      await fileStore.upsert(item('keep', serverTs: 1000));
      await fileStore.deleteAndEnqueue('gone');
      await fileStore.close();

      fileStore = await openFile();

      expect(await fileStore.getPendingDeletes(), ['gone']);
      expect(await fileStore.hasRecent('gone'), isFalse);
      expect(await fileStore.hasRecent('keep'), isTrue);
      await fileStore.close();
    });

    test('restore_and_dequeue_reverts_both', () async {
      final fav = item('fav', pinned: true, pinSync: PinSync.pending);
      await store.upsert(fav);
      await store.deleteAndEnqueue('gone-too');
      await store.deleteAndEnqueue('fav');
      expect(await store.getPendingDeletes(), ['gone-too', 'fav']);

      await store.restoreAndDequeue(fav);

      expect(await store.getPendingDeletes(), ['gone-too']);
      final row = await store.getRecentByKey('fav');
      expect(row, isNotNull);
      expect(row!.pinned, isTrue);
      expect(row.pinSync, PinSync.pending);
    });

    test('getPendingFavorites_returns_pending_rows_oldest_first', () async {
      await store.upsert(item('late', serverTs: 3000, pinned: true, pinSync: PinSync.pending));
      await store.upsert(item('early', serverTs: 1000, pinSync: PinSync.pending));
      await store.upsert(item('unpin', serverTs: 2000, pinSync: PinSync.pending));
      // Neither queued nor pending: out of the outbox.
      await store.upsert(item('synced', serverTs: 4000, pinned: true, pinSync: PinSync.synced));
      await store.upsert(item('local', serverTs: 5000, pinned: true, pinSync: PinSync.localOnly));
      await store.upsert(item('plain', serverTs: 6000));

      final pending = await store.getPendingFavorites();

      expect(pending.map((e) => e.dedupHash).toList(), ['early', 'unpin', 'late']);
      expect(pending.map((e) => e.pinned).toList(), [false, false, true]);
    });

    test('getPinnedKeys_lists_every_favorite_without_a_cap', () async {
      await store.upsert(item('fav', pinned: true, pinSync: PinSync.pending));
      await store.upsert(item('plain'));

      expect(await store.getPinnedKeys(), ['fav']);
    });

    test('getRecentByKey_returns_null_for_an_unknown_key', () async {
      expect(await store.getRecentByKey('nope'), isNull);

      final fav = item('fav', pinned: true, pinSync: PinSync.synced);
      await store.upsert(fav);
      expect(await store.getRecentByKey('fav'), fav);
    });

    test('getRecentByKeys_returns_only_the_keys_that_exist', () async {
      await store.upsert(item('a', serverTs: 3));
      await store.upsert(item('b', serverTs: 1));
      await store.upsert(item('c', serverTs: 2));

      final rows = await store.getRecentByKeys(['c', 'missing', 'a']);

      expect(rows.map((e) => e.dedupHash).toSet(), {'a', 'c'});
    });

    test('getRecentByKeys_handles_more_keys_than_sqlite_allows_at_once',
        () async {
      final keys = [for (var i = 0; i < 1200; i++) 'k$i'];
      for (final key in keys) {
        await store.upsert(item(key));
      }

      final rows = await store.getRecentByKeys(keys);

      expect(rows, hasLength(1200));
      expect(await store.getRecentByKeys(const []), isEmpty);
    });

    test('setPinSync_updates_the_row_and_is_a_no_op_for_a_missing_row',
        () async {
      await store.upsert(item('fav', pinned: true, pinSync: PinSync.pending));

      await store.setPinSync('fav', PinSync.synced);

      expect((await store.getRecentByKey('fav'))!.pinSync, PinSync.synced);
      await store.setPinSync('missing', PinSync.pending);
      expect(await store.getPendingFavorites(), isEmpty);
    });

    test('removeRemote_deletes_the_row_and_its_pending_delete', () async {
      await store.upsert(item('a', serverTs: 1));
      await store.upsert(item('b', serverTs: 2));
      await store.deleteAndEnqueue('b');

      expect(await store.removeRemote('a'), isTrue);
      expect(await store.hasRecent('a'), isFalse);

      // A row already gone, but still queued: nothing deleted, yet dequeued.
      expect(await store.removeRemote('b'), isFalse);
      expect(await store.getPendingDeletes(), isEmpty);

      expect(await store.removeRemote('never-there'), isFalse);
    });

    test('deleteAndEnqueue_queues_in_arrival_order', () async {
      await store.upsert(item('a'));
      await store.deleteAndEnqueue('a');
      await store.deleteAndEnqueue('b');
      await store.deleteAndEnqueue('c');

      expect(await store.getPendingDeletes(), ['a', 'b', 'c']);
    });

    test('deletedCursor_round_trips_and_survives_sync_cursor_advances',
        () async {
      expect(await store.getDeletedCursor(), 0);

      await store.setDeletedCursor(1700000000123);
      expect(await store.getDeletedCursor(), 1700000000123);
      // Set before any sync cursor ever existed: the cursor row comes into
      // being with server_ts 0, which every caller already treats as "never
      // synced" (getCursor() ?? 0).
      expect(await store.getCursor(), 0);

      await store.setCursor(1700000000456);
      expect(await store.getCursor(), 1700000000456);
      expect(await store.getDeletedCursor(), 1700000000123);

      await store.setDeletedCursor(1700000000789);
      expect(await store.getCursor(), 1700000000456);
    });

    test('upsert_replaces_the_whole_row_including_pin_sync', () async {
      await store.upsert(item('fav', pinned: true, pinSync: PinSync.pending));

      // The row is replaced as a whole: a caller that re-lands the same key
      // without carrying pinSync resets it, so callers must carry it.
      await store.upsert(item('fav', serverTs: 2000, pinned: true));

      final row = await store.getRecentByKey('fav');
      expect(row!.serverTs, 2000);
      expect(row.pinSync, PinSync.none);
    });

    test('dequeue_drops_only_the_queue_entry_and_never_touches_rows', () async {
      // T-10: a row that re-landed (E5) survives the flush confirmation of
      // its old delete.
      await store.upsert(item('gone', serverTs: 3));
      await store.deleteAndEnqueue('gone');
      await store.dequeue('gone');
      expect(await store.getPendingDeletes(), isEmpty);

      await store.deleteAndEnqueue('fresh');
      // …the user re-copies the content and it lands again (E5):
      await store.upsert(item('fresh', serverTs: 4));
      await store.dequeue('fresh');
      expect(await store.getRecentByKey('fresh'), isNotNull,
          reason: 'dequeue never touches rows');
    });
  });

  // 2026-12 用户报告「新复制的内容被静默拦截」: 同文已在库里时,再复制
  // 不推送也不落地,行按 server_ts 排序永远停在老位置 —— 用户视角就是
  // 「复制失效」。契约: RecentTouchStore 只抬 client_ts(server_ts 保持
  // 中枢权威),getRecent 按 MAX(server_ts, client_ts) 排 —— 再复制的旧行
  // 浮到最前,收到/推送的行排序不变。
  group('2026-12 同文再复制提到最新 (RecentTouchStore)', () {
    RecentItem textItem({
      required String hash,
      required int serverTs,
      String payload = 'hello',
    }) {
      return RecentItem(
        dedupHash: hash,
        type: ClipItemType.text,
        payload: payload,
        serverTs: serverTs,
        clientTs: serverTs,
        sourceDevice: 'dev-1',
        sourceApp: 'test-app',
        pinned: false,
      );
    }

    test('touchRecent bumps client_ts and returns the row', () async {
      await store.upsert(textItem(hash: 'bbb', serverTs: 1000));

      final touched = await store.touchRecent('bbb', 9999);

      expect(touched, isNotNull);
      expect(touched!.clientTs, 9999);
      expect(touched.serverTs, 1000,
          reason: 'server_ts 保持中枢权威 —— 只抬本地 client_ts');
    });

    test('touchRecent on a missing hash returns null', () async {
      expect(await store.touchRecent('nope', 9999), isNull);
    });

    test('a re-copied old row floats to the top of getRecent', () async {
      await store.upsert(textItem(hash: 'old', serverTs: 1000));
      await store.upsert(textItem(hash: 'new', serverTs: 2000));

      await store.touchRecent('old', 3000);

      final rows = await store.getRecent(10);
      expect(rows.map((r) => r.dedupHash).toList(), ['old', 'new'],
          reason: '再复制的旧行必须浮到最前 —— 这是用户复制行为可见性的本体');
    });

    test('rows without a touch keep the server_ts order', () async {
      await store.upsert(textItem(hash: 'a', serverTs: 3000, payload: 'a'));
      await store.upsert(textItem(hash: 'b', serverTs: 1000, payload: 'b'));
      await store.upsert(textItem(hash: 'c', serverTs: 2000, payload: 'c'));

      final rows = await store.getRecent(10);
      expect(rows.map((r) => r.dedupHash).toList(), ['a', 'c', 'b'],
          reason: '无 touch 的行排序完全不变');
    });
  });

  // 2026-12-06 19:37 用户报告「远端发一条,本地变两条」(双气泡实证:
  // 入站行 key=0f736a79…、回显行 key=70d26d19…,同文异 key)。hub 端
  // dedup_hash 是组合摘要 sha256(device|client_ts|content),与客户端
  // 内容 hash sha256(content) 不同命名空间 —— 捕获管线按内容 hash 点查
  // 永远落空,反环守卫必然漏。内容原文是唯一跨命名空间稳定的落地证据,
  // 门控契约: 同文异 key 的已落地行必须能按 payload 原文查到。
  group('2026-12 hub 异 key 落地免疫 (RecentTextLookupStore)', () {
    RecentItem textItem(String hash, String payload, {int serverTs = 1000}) {
      return RecentItem(
        dedupHash: hash,
        type: ClipItemType.text,
        payload: payload,
        serverTs: serverTs,
        clientTs: serverTs,
        sourceDevice: 'dev-1',
        sourceApp: 'test-app',
      );
    }

    test('a row landed under a foreign (hub composite) key is found by '
        'content', () async {
      await store.upsert(
          textItem('0f736a79ffffffffffffffffffffffffffffffff', '不不不',
              serverTs: 5000));

      final hit = await store.findRecentByText('不不不');

      expect(hit, isNotNull,
          reason: '入站行以 hub 组合 hash 落库,按内容原文必须查得到');
      expect(hit!.dedupHash, '0f736a79ffffffffffffffffffffffffffffffff');
    });

    test('absent content answers null', () async {
      expect(await store.findRecentByText('absent'), isNull);
    });

    test('only text rows match — file metadata payload never collides',
        () async {
      await store.upsert(RecentItem(
        dedupHash: 'file-row',
        type: ClipItemType.fileSmall,
        payload: 'report.pdf',
        serverTs: 1000,
        clientTs: 1000,
      ));

      expect(await store.findRecentByText('report.pdf'), isNull,
          reason: '文件行的 payload 是元数据,不得被内容查询误命中');
    });

    test('among same-content rows the display-newest wins '
        '(MAX(server_ts, client_ts))', () async {
      await store.upsert(textItem('old-row', '同文', serverTs: 1000));
      await store.upsert(textItem('new-row', '同文', serverTs: 2000));

      await store.touchRecent('old-row', 3000);
      final hit = await store.findRecentByText('同文');

      expect(hit!.dedupHash, 'old-row',
          reason: '排序与 getRecent 的 MAX(server_ts, client_ts) 一致 —— '
              '返回的就是列表顶上那行,touch 抬行后回到它');
    });
  });
}
