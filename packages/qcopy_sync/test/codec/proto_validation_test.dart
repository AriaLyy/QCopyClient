// AC-T02-3: proto != "v1" must throw ProtoMismatchException on decode.
//
// Contract source: 协议契约 v1 §1.2 (proto field) / §5.2 (PROTO_MISMATCH).
import 'package:test/test.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  late JsonMessageCodec codec;

  setUp(() {
    codec = JsonMessageCodec();
  });

  group('AC-T02-3 proto validation', () {
    test('proto == "v1" decodes successfully', () {
      final raw = '{"proto":"v1","type":"PING","msg_id":"m1","ts":1690000000000,"payload":{}}';
      final env = codec.decode(raw);
      expect(env.proto, 'v1');
      expect(env.type, MessageType.ping);
    });

    test('proto == "v2" throws ProtoMismatchException', () {
      final raw = '{"proto":"v2","type":"PING","msg_id":"m1","ts":1690000000000,"payload":{}}';
      expect(
        () => codec.decode(raw),
        throwsA(isA<ProtoMismatchException>()),
      );
    });

    test('proto == "v0" throws ProtoMismatchException', () {
      final raw = '{"proto":"v0","type":"PING","msg_id":"m1","ts":1690000000000,"payload":{}}';
      expect(
        () => codec.decode(raw),
        throwsA(isA<ProtoMismatchException>()),
      );
    });

    test('ProtoMismatchException surfaces the offending proto value', () {
      final raw = '{"proto":"v9","type":"PING","msg_id":"m1","ts":1690000000000,"payload":{}}';
      late ProtoMismatchException caught;
      try {
        codec.decode(raw);
        fail('should have thrown');
      } on ProtoMismatchException catch (e) {
        caught = e;
      }
      expect(caught.received, 'v9');
      expect(caught.expected, 'v1');
    });

    test('missing proto field throws ProtoMismatchException', () {
      final raw = '{"type":"PING","msg_id":"m1","ts":1690000000000,"payload":{}}';
      expect(
        () => codec.decode(raw),
        throwsA(isA<ProtoMismatchException>()),
      );
    });
  });
}
