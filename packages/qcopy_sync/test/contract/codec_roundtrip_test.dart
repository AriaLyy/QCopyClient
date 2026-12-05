// AC-T02-4: Cross-stack contract fixture roundtrip.
//
// Each fixture in [contractFixtures] is the canonical hub-side wire JSON
// (independent source of truth, authored from 协议契约 v1 §2.1/§2.3/§2.4/§2.5).
// The Flutter codec must decode it and re-encode it byte-for-byte identical.
//
// Contract source: 协议契约 v1 §9 跨栈共用.
import 'package:test/test.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'contract_fixtures.dart';

void main() {
  late JsonMessageCodec codec;

  setUp(() {
    codec = JsonMessageCodec();
  });

  group('AC-T02-4 cross-stack fixture decode -> encode byte-identical', () {
    test('fixture suite covers all 22 MessageType', () {
      final seen = <MessageType>{};
      for (final raw in contractFixtures.values) {
        seen.add(codec.decode(raw).type);
      }
      expect(seen, hasLength(22));
      expect(seen, containsAll(MessageType.values));
    });

    for (final entry in contractFixtures.entries) {
      test('fixture "${entry.key}" roundtrips byte-identical', () {
        final raw = entry.value;
        final decoded = codec.decode(raw);
        final reencoded = codec.encode(decoded);
        expect(reencoded, raw, reason: 'fixture ${entry.key} not byte-identical');
      });
    }
  });

  // Protocol addendum "favorites" (2026-12): fields the hub started to emit.
  // A PIN / DELETE is answered with the echoed content key (PRD AS-10), and a
  // pin change is broadcast with its new value.
  group('favorites addendum', () {
    const key =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

    test('ack_payload_parses_record_id_and_reason', () {
      const raw =
          '{"proto":"v1","type":"ACK","msg_id":"66666666-7777-4888-8999-aaaaaaaaaaaa","ts":1690000000016,'
          '"payload":{"server_ts":0,"record_id":"$key","accepted":false,"code":"NOT_FOUND","reason":"no live record"}}';

      final ack = codec.decode(raw).payload as AckPayload;
      expect(ack.accepted, isFalse);
      expect(ack.code, 'NOT_FOUND');
      expect(ack.recordId, key);
      expect(ack.reason, 'no live record');
      expect(codec.encode(codec.decode(raw)), raw);
    });

    test('ack without record_id / reason decodes them as null', () {
      final ack = codec.decode(contractFixtures['ACK_dup']!).payload as AckPayload;
      expect(ack.recordId, isNull);
      expect(ack.reason, isNull);
    });

    test('broadcast_delete_roundtrip', () {
      const raw =
          '{"proto":"v1","type":"BROADCAST_DELETE","msg_id":"55555555-6666-4777-8888-999999999999","ts":1690000000019,'
          '"payload":{"record_id":"$key","server_ts":1690000000019,"by_device":"dev-03"}}';

      final env = codec.decode(raw);
      expect(env.type, MessageType.broadcastDelete);
      final change = env.payload as BroadcastChangePayload;
      expect(change.recordId, key);
      expect(change.serverTs, 1690000000019);
      expect(change.byDevice, 'dev-03');
      expect(change.pinned, isNull);
      expect(codec.encode(env), raw);
    });

    test('broadcast_pin_keeps_pinned', () {
      // Unpinning is broadcast too, so `false` must survive as well as `true`.
      for (final pinned in const [true, false]) {
        final raw =
            '{"proto":"v1","type":"BROADCAST_PIN","msg_id":"44444444-5555-4666-8777-888888888888","ts":1690000000018,'
            '"payload":{"record_id":"$key","pinned":$pinned,"server_ts":1690000000018,"by_device":"dev-03"}}';

        final change = codec.decode(raw).payload as BroadcastChangePayload;
        expect(change.pinned, pinned);
        expect(change.recordId, key);
        expect(codec.encode(codec.decode(raw)), raw);
      }

      // A frame from before the addendum carries no `pinned` at all.
      final legacy =
          codec.decode(contractFixtures['BROADCAST_PIN']!).payload
              as BroadcastChangePayload;
      expect(legacy.pinned, isNull);
    });

    // Reconciliation frames (addendum §4.7 / §4.8), AC-T7-1.
    test('favorites_query_roundtrip', () {
      final raw = contractFixtures['FAVORITES_QUERY']!;
      final env = codec.decode(raw);
      expect(env.type, MessageType.favoritesQuery);
      final query = env.payload as FavoritesQueryPayload;
      expect(query.keys, hasLength(1));
      expect(query.deletedSince, 1690000000019);
      expect(codec.encode(env), raw);

      // A first reconciliation has no delete cursor yet: the key is absent.
      final first = codec.decode(
        '{"proto":"v1","type":"FAVORITES_QUERY","msg_id":"bbbbbbbb-7777-4888-8999-bbbbbbbbbbbb",'
        '"ts":1690000000025,"payload":{"keys":[]}}',
      ).payload as FavoritesQueryPayload;
      expect(first.keys, isEmpty);
      expect(first.deletedSince, isNull);
    });

    test('favorites_snapshot_roundtrip', () {
      final raw = contractFixtures['FAVORITES_SNAPSHOT']!;
      final env = codec.decode(raw);
      expect(env.type, MessageType.favoritesSnapshot);
      final snapshot = env.payload as FavoritesSnapshotPayload;
      expect(snapshot.pinned, hasLength(1));
      expect(snapshot.missing, hasLength(1));
      expect(snapshot.deleted.single.recordId,
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
      expect(snapshot.deleted.single.deletedAt, 1690000000019);
      expect(snapshot.deletedCursor, 1690000000019);
      expect(codec.encode(env), raw);
    });
  });
}
