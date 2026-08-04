// T-09 RED: contract tests for LwwMerger (LWW merge + pinned TTL exemption).
// Tech spec §3.5 / contract §2.3.
//
// Seam under test: the public `LwwMerger.merge` and `LwwMerger.evictExpired`
// contracts. Records are opaque JSON maps (as delivered by SYNC_BATCH); the
// merger only inspects the `server_ts` and `pinned` wire fields.
//
// Covers:
// - AC-T09-1a: LWW by server_ts — higher server_ts wins regardless of order.
// - AC-T09-1b: equal server_ts — incoming wins (last write).
// - AC-T09-1c: pinned records survive TTL eviction.
// - Edge cases: boundary, empty list, missing fields.
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('LwwMerger', () {
    const merger = LwwMerger();

    // ── AC-T09-1a: higher server_ts wins (LWW) ──────────────────────────

    test(
      'AC-T09-1: higher server_ts wins when incoming is newer',
      () {
        final existing = _record(serverTs: 1000, recordId: 'r1');
        final incoming = _record(serverTs: 2000, recordId: 'r1');

        final winner = merger.merge(existing, incoming);

        expect(winner['server_ts'], 2000);
        expect(winner['record_id'], 'r1');
      },
    );

    test(
      'AC-T09-1: higher server_ts wins even when existing is newer '
      '(order-independence of the winner)',
      () {
        final newer = _record(serverTs: 2000, recordId: 'r1');
        final older = _record(serverTs: 1000, recordId: 'r1');

        // Swap argument order — winner must still be the 2000 one.
        final winner = merger.merge(newer, older);

        expect(winner['server_ts'], 2000);
      },
    );

    // ── AC-T09-1b: equal server_ts — incoming wins ──────────────────────

    test(
      'AC-T09-1: equal server_ts — incoming record wins (last write)',
      () {
        final existing = _record(
          serverTs: 1000,
          recordId: 'r1',
          text: 'old-content',
        );
        final incoming = _record(
          serverTs: 1000,
          recordId: 'r1',
          text: 'new-content',
        );

        final winner = merger.merge(existing, incoming);

        expect(winner['server_ts'], 1000);
        expect((winner['payload'] as Map)['text'], 'new-content');
      },
    );

    // ── AC-T09-1c: pinned records survive TTL ───────────────────────────

    test(
      'AC-T09-1: pinned records survive TTL eviction even when expired',
      () {
        final records = <Map<String, dynamic>>[
          _record(serverTs: 100, recordId: 'r-expired', pinned: false),
          _record(serverTs: 100, recordId: 'r-pinned', pinned: true),
          _record(serverTs: 5000, recordId: 'r-fresh', pinned: false),
        ];

        final survivors = merger.evictExpired(records, cutoffTs: 1000);

        expect(survivors, hasLength(2));
        final survivorIds =
            survivors.map((r) => r['record_id'] as String).toSet();
        expect(survivorIds, contains('r-pinned'));
        expect(survivorIds, contains('r-fresh'));
        expect(survivorIds, isNot(contains('r-expired')));
      },
    );

    test(
      'AC-T09-1: all pinned records kept regardless of age',
      () {
        final records = <Map<String, dynamic>>[
          _record(serverTs: 1, recordId: 'p1', pinned: true),
          _record(serverTs: 2, recordId: 'p2', pinned: true),
          _record(serverTs: 3, recordId: 'p3', pinned: true),
        ];

        final survivors = merger.evictExpired(records, cutoffTs: 999999);

        expect(survivors, hasLength(3));
      },
    );

    // ── Edge cases ──────────────────────────────────────────────────────

    test('boundary: server_ts == cutoff is kept (not strictly expired)', () {
      final records = <Map<String, dynamic>>[
        _record(serverTs: 1000, recordId: 'r1', pinned: false),
      ];

      final survivors = merger.evictExpired(records, cutoffTs: 1000);

      expect(survivors, hasLength(1));
    });

    test('boundary: server_ts == cutoff - 1 is evicted (unpinned)', () {
      final records = <Map<String, dynamic>>[
        _record(serverTs: 999, recordId: 'r1', pinned: false),
      ];

      final survivors = merger.evictExpired(records, cutoffTs: 1000);

      expect(survivors, isEmpty);
    });

    test('empty records list yields empty survivors', () {
      expect(merger.evictExpired([], cutoffTs: 1000), isEmpty);
    });

    test('record without pinned field defaults to unpinned (evictable)', () {
      final records = <Map<String, dynamic>>[
        {'record_id': 'r1', 'server_ts': 100}, // no 'pinned' key
      ];

      final survivors = merger.evictExpired(records, cutoffTs: 1000);

      expect(survivors, isEmpty);
    });

    test('record without server_ts defaults to 0 (oldest, loses merge)', () {
      final existing = {'record_id': 'r1', 'server_ts': 500};
      // No server_ts — should default to 0 and lose.
      final incoming = {'record_id': 'r1'};

      final winner = merger.merge(existing, incoming);

      expect(winner['server_ts'], 500);
    });

    test('merge returns the same instance identity as the winner', () {
      final existing = _record(serverTs: 1000, recordId: 'r1');
      final incoming = _record(serverTs: 2000, recordId: 'r1');

      final winner = merger.merge(existing, incoming);

      // The winner map should be identical to the newer record (no copy).
      expect(identical(winner, incoming), isTrue);
    });
  });
}

/// Builds an opaque record map matching the SYNC_BATCH record shape.
Map<String, dynamic> _record({
  required int serverTs,
  required String recordId,
  bool pinned = false,
  String? text,
}) {
  return <String, dynamic>{
    'record_id': recordId,
    'server_ts': serverTs,
    'pinned': pinned,
    'payload': <String, dynamic>{
      'text': text ?? 'content-$recordId',
    },
  };
}
