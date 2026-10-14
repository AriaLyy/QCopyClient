// T-F09: OfflineQueue snapshot/restore — a killed process must not lose the
// queued PUSH_CLIP backlog.
//
// Seam under test: the optional persistence seams (loadSnapshot/saveSnapshot)
// wired to the kernel [LocalStore] snapshot slot. Covers:
// - enqueue → new instance restore preserves order and content
// - drain removes the drained entries from the persisted snapshot
// - a corrupt snapshot degrades to an empty backlog (fail-open)
// - failed saves never break the queue contract (memory stays authoritative)
import 'dart:async';
import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

void main() {
  // FFI driver for pure-Dart SQLite on the host VM.
  sqfliteFfiInit();

  PushClipPayload payload({required int clientTs, String text = 'msg'}) {
    return PushClipPayload(
      type: ClipType.text,
      body: ClipBody(text: '$text-$clientTs'),
      sourceDevice: 'device-A',
      sourceApp: 'com.qcopy.desktop',
      clientTs: clientTs,
      dedupHash: 'hash-$clientTs',
    );
  }

  group('OfflineQueue persistence (T-F09) — via kernel LocalStore', () {
    late SqfliteLocalStore store;

    setUp(() async {
      store = await SqfliteLocalStore.open(
        dbPath: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
    });

    tearDown(() => store.close());

    OfflineQueue wiredQueue() => OfflineQueue(
          loadSnapshot: store.getQueueSnapshot,
          saveSnapshot: store.setQueueSnapshot,
        );

    test(
        'enqueue → new instance restore preserves order and content '
        '(killed-process recovery)', () async {
      final first = wiredQueue();
      // Deliberately out of client_ts order: the snapshot preserves the
      // insertion order; BR-T07 ascending order stays drain's business.
      first.enqueue(payload(clientTs: 3000));
      first.enqueue(payload(clientTs: 1000));
      first.enqueue(payload(clientTs: 2000));
      // Let the best-effort saves land before "killing" the process.
      await Future<void>.delayed(Duration.zero);

      // ── process killed; a fresh queue rehydrates from the same store ──
      final second = wiredQueue();
      expect(second.isEmpty, isTrue, reason: 'fresh instance starts empty');
      await second.restore();

      expect(second.length, 3);
      expect(
        second.pending.map((p) => p.clientTs).toList(),
        [3000, 1000, 2000],
        reason: 'insertion order is preserved by the snapshot',
      );
      expect(second.pending.map((p) => p.dedupHash).toList(),
          ['hash-3000', 'hash-1000', 'hash-2000']);
      final bodies = second.pending.map((p) => p.body.text).toList();
      expect(bodies, ['msg-3000', 'msg-1000', 'msg-2000'],
          reason: 'content survives the JSON round trip');
    });

    test('drain removes the drained entries from the persisted snapshot',
        () async {
      final queue = wiredQueue();
      queue.enqueue(payload(clientTs: 1000));
      queue.enqueue(payload(clientTs: 2000));
      queue.enqueue(payload(clientTs: 3000));
      await Future<void>.delayed(Duration.zero);

      // Middle payload fails → stays queued; the other two are drained.
      final result = await queue.drain(
        push: (p) async {
          if (p.clientTs == 2000) throw PushClipException(code: 'QUOTA_EXCEEDED');
          return PushClipResult(
              accepted: true, duplicate: false, serverTs: 9999);
        },
      );

      expect(result.drained, hasLength(2));
      await Future<void>.delayed(Duration.zero);

      // A fresh instance must NOT see the drained entries again (the hub
      // already has them — a replayed backlog would double-send).
      final afterRestart = wiredQueue();
      await afterRestart.restore();
      expect(afterRestart.pending.single.clientTs, 2000);
    });

    test('clear empties the persisted snapshot too', () async {
      final queue = wiredQueue();
      queue.enqueue(payload(clientTs: 1000));
      await Future<void>.delayed(Duration.zero);

      queue.clear();
      await Future<void>.delayed(Duration.zero);

      final fresh = wiredQueue();
      await fresh.restore();
      expect(fresh.isEmpty, isTrue);
    });

    test('a corrupt snapshot degrades to an empty backlog', () async {
      await store.setQueueSnapshot('not-json{{{');
      final queue = wiredQueue();

      await queue.restore();

      expect(queue.isEmpty, isTrue);
      // And the queue keeps working: the next mutation overwrites the blob.
      queue.enqueue(payload(clientTs: 1000));
      await Future<void>.delayed(Duration.zero);
      final fresh = wiredQueue();
      await fresh.restore();
      expect(fresh.length, 1);
    });

    test('a JSON array of non-payload shapes degrades to empty', () async {
      await store.setQueueSnapshot(jsonEncode([{'bogus': true}, 42]));
      final queue = wiredQueue();

      await queue.restore();

      expect(queue.isEmpty, isTrue);
    });

    test('restore is idempotent and keeps entries enqueued mid-restore',
        () async {
      // Holder-based store double so the test controls exactly which blob
      // the loader returns (a real store would see the mid-restore send's
      // own persist overwrite it).
      final holder = <String?>[null];
      Future<void> save(String? json) async => holder[0] = json;
      final first = OfflineQueue(
        loadSnapshot: () async => holder[0],
        saveSnapshot: save,
      );
      first.enqueue(payload(clientTs: 1000));
      first.enqueue(payload(clientTs: 2000));
      final frozen = holder[0]!; // the killed-process blob

      var loads = 0;
      late final OfflineQueue queue;
      queue = OfflineQueue(
        loadSnapshot: () async {
          loads++;
          if (loads == 1) {
            // A send lands while the restore is loading (e.g. the watcher
            // fired during session start): already persisted, and it must
            // survive the rehydration.
            queue.enqueue(payload(clientTs: 3000));
          }
          return frozen;
        },
        saveSnapshot: save,
      );

      await queue.restore();
      await queue.restore(); // a repeated restore must not duplicate

      expect(queue.pending.map((p) => p.clientTs).toSet(), {1000, 2000, 3000});
      expect(queue.length, 3,
          reason: 'merge dedupes by (dedup_hash, client_ts) identity');
    });

    test('a store read failure degrades to an empty backlog', () async {
      final queue = OfflineQueue(
        loadSnapshot: () async => throw StateError('store locked'),
        saveSnapshot: store.setQueueSnapshot,
      );

      await queue.restore();

      expect(queue.isEmpty, isTrue);
    });

    test('a save failure never breaks enqueue/drain (best-effort)', () async {
      final queue = OfflineQueue(
        loadSnapshot: store.getQueueSnapshot,
        saveSnapshot: (json) async => throw StateError('disk full'),
      );

      queue.enqueue(payload(clientTs: 1000));
      final result = await queue.drain(
        push: (p) async =>
            PushClipResult(accepted: true, duplicate: false, serverTs: 1),
      );

      expect(result.drained, hasLength(1));
      expect(queue.isEmpty, isTrue);
    });

    test('a queue without seams stays memory-only (API compatible)', () async {
      final queue = OfflineQueue();
      queue.enqueue(payload(clientTs: 1000));
      await queue.restore(); // no-op without a loader

      expect(queue.length, 1);
      expect(
        await store.getQueueSnapshot(),
        isNull,
        reason: 'nothing leaked into the store behind its back',
      );
    });
  });
}
