// JsonMessageCodec general behaviour: normal path, input validation,
// business exceptions and boundary conditions.
//
// These complement the AC-specific suites and cover the engineer-protocol
// mandatory categories: normal / input-validation / business-exception / boundary.
import 'dart:convert';
import 'package:test/test.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  late JsonMessageCodec codec;

  setUp(() {
    codec = JsonMessageCodec();
  });

  MessageEnvelope pingEnvelope({String msgId = 'm1'}) => MessageEnvelope(
        proto: 'v1',
        type: MessageType.ping,
        msgId: msgId,
        ts: 1690000000000,
        payload: PingPongPayload(),
      );

  group('normal path', () {
    test('encode produces a JSON document with contract field order', () {
      final raw = codec.encode(pingEnvelope());
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      // Contract §2.1 field order: proto, type, msg_id, ts, payload.
      expect(decoded.keys.toList(), ['proto', 'type', 'msg_id', 'ts', 'payload']);
    });

    test('decode then encode is stable for an ERROR payload', () {
      final env = MessageEnvelope(
        proto: 'v1',
        type: MessageType.error,
        msgId: 'e1',
        ts: 1690000000000,
        payload: ErrorPayload(code: 'BLOCKED', reason: 'rate limited', fatal: true),
      );
      final encoded1 = codec.encode(env);
      final encoded2 = codec.encode(codec.decode(encoded1));
      expect(encoded2, encoded1);
    });
  });

  group('input validation', () {
    test('decode empty string throws FormatException', () {
      expect(() => codec.decode(''), throwsA(isA<FormatException>()));
    });

    test('decode malformed JSON throws FormatException', () {
      expect(
        () => codec.decode('{not json'),
        throwsA(isA<FormatException>()),
      );
    });

    test('decode non-object JSON throws FormatException', () {
      expect(
        () => codec.decode('"just a string"'),
        throwsA(isA<FormatException>()),
      );
    });

    test('decode JSON missing type field throws FormatException', () {
      final raw = '{"proto":"v1","msg_id":"m1","ts":1690000000000,"payload":{}}';
      expect(() => codec.decode(raw), throwsA(isA<FormatException>()));
    });

    test('decode unknown MessageType throws FormatException', () {
      final raw =
          '{"proto":"v1","type":"NOT_A_REAL_TYPE","msg_id":"m1","ts":1690000000000,"payload":{}}';
      expect(() => codec.decode(raw), throwsA(isA<FormatException>()));
    });
  });

  group('business exceptions', () {
    test('proto mismatch takes priority over missing payload typing', () {
      // Unknown type AND wrong proto: proto guard fires first (contract §1.2).
      final raw =
          '{"proto":"v3","type":"UNKNOWN","msg_id":"m1","ts":1690000000000,"payload":{}}';
      expect(
        () => codec.decode(raw),
        throwsA(isA<ProtoMismatchException>()),
      );
    });
  });

  group('boundary conditions', () {
    test('empty payload (PING {}) roundtrips byte-identical', () {
      final encoded1 = codec.encode(pingEnvelope());
      final encoded2 = codec.encode(codec.decode(encoded1));
      expect(encoded2, encoded1);
      // PING payload must serialize as an empty object, not omitted.
      expect(encoded1, contains('"payload":{}'));
    });

    test('msg_id with UUID v4 shape survives roundtrip', () {
      final id = '550e8400-e29b-41d4-a716-446655440000';
      final env = pingEnvelope(msgId: id);
      final decoded = codec.decode(codec.encode(env));
      expect(decoded.msgId, id);
    });

    test('large ts (13-digit unix_ms) survives roundtrip', () {
      final env = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pong,
        msgId: 'p1',
        ts: 9999999999999,
        payload: PingPongPayload(),
      );
      final decoded = codec.decode(codec.encode(env));
      expect(decoded.ts, 9999999999999);
    });
  });
}
