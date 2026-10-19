// Unit tests for LocalStore (T-15 / AC-T15-1 + AC-T15-2).
//
// Covers cursor persistence (AC-T15-1) and recent-item upsert/getRecent/delete
// (AC-T15-2) using an in-memory sqflite_common_ffi database.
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
}
