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
    test('fixture suite covers all 20 MessageType', () {
      final seen = <MessageType>{};
      for (final raw in contractFixtures.values) {
        seen.add(codec.decode(raw).type);
      }
      expect(seen, hasLength(20));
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
}
