// T-13 (T-F11) — QR URI parsing tests (AC-T13-3).
//
// Seam under test: [QrPayloadParser.parse], the public parser of the
// `qcopy://pair` URI scheme defined by protocol contract §7 / BR-P01.
// These tests pin the contract: valid same-LAN + cross-network payloads parse
// to the right fields; every malformed variant raises a typed exception.
//
// Anti-pattern guard: expected field values are hand-written literals drawn
// from the contract example, never recomputed by the parser.
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('QrPayloadParser', () {
    // Canonical valid same-LAN payload (contract §6.2 / BR-P01 example shape).
    const validSameLanUri =
        'qcopy://pair?host=192.168.1.10&port=9443&api_port=8443'
        '&pairing_id=01HXX-1234-5678-9abc&totp=435827'
        '&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1';

    test('parses every field of a valid same-LAN URI', () {
      final payload = QrPayloadParser.parse(validSameLanUri);
      expect(payload.host, '192.168.1.10');
      // `port` is the gateway the terminal dials; `api_port` is REST.
      expect(payload.port, 9443);
      expect(payload.apiPort, 8443);
      expect(payload.restPort, 8443);
      expect(payload.pairingId, '01HXX-1234-5678-9abc');
      expect(payload.totp, '435827');
      expect(payload.fp, 'a1b2c3d4e5f6a7b8');
      expect(payload.ttl, 300);
      expect(payload.proto, 'v1');
    });

    test('tolerates an absent totp (hub predating the code-in-QR scheme)', () {
      const uri = 'qcopy://pair?host=10.0.0.5&port=8443'
          '&pairing_id=abc&fp=a1b2c3d4e5f6a7b8&ttl=120&proto=v1';
      final payload = QrPayloadParser.parse(uri);
      expect(payload.totp, isNull);
      expect(payload.host, '10.0.0.5');
      expect(payload.ttl, 120);
    });

    test('restPort falls back to port when api_port is absent', () {
      const uri = 'qcopy://pair?host=10.0.0.5&port=9443'
          '&pairing_id=abc&fp=a1b2c3d4e5f6a7b8&ttl=120&proto=v1';
      final payload = QrPayloadParser.parse(uri);
      expect(payload.apiPort, isNull);
      expect(payload.restPort, 9443);
    });

    test("throws when api_port isn't a valid port number", () {
      const uri = 'qcopy://pair?host=10.0.0.5&port=9443&api_port=0'
          '&pairing_id=abc&fp=a1b2c3d4e5f6a7b8&ttl=120&proto=v1';
      expect(
        () => QrPayloadParser.parse(uri),
        throwsA(isA<QrPayloadParseException>().having(
          (e) => e.message,
          'message',
          contains('api_port'),
        )),
      );
    });

    test('never carries a seed: a totp_secret field is ignored', () {
      // Old payloads are simply read as "no code" — the seed is not a field
      // this client accepts any more, so it cannot leak into state.
      const uri = 'qcopy://pair?host=10.0.0.5&port=8443'
          '&pairing_id=abc&totp_secret=JBSWY3DPEHPK3PXP'
          '&fp=a1b2c3d4e5f6a7b8&ttl=120&proto=v1';
      expect(QrPayloadParser.parse(uri).totp, isNull);
    });

    group('rejects invalid input (AC-T13-3 illegal cases)', () {
      test("throws when totp isn't exactly 6 digits", () {
        const uri = 'qcopy://pair?host=h&port=8443&pairing_id=id'
            '&totp=12345a&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1';
        expect(
          () => QrPayloadParser.parse(uri),
          throwsA(isA<QrPayloadParseException>().having(
            (e) => e.message,
            'message',
            contains('6 digits'),
          )),
        );
      });

      test('throws when proto != v1', () {
        const uri = 'qcopy://pair?host=h&port=8443&pairing_id=id'
            '&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v2';
        expect(
          () => QrPayloadParser.parse(uri),
          throwsA(isA<QrPayloadParseException>()),
        );
      });

      test('throws when scheme is not qcopy', () {
        const uri = 'http://pair?host=h&port=8443&pairing_id=id'
            '&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1';
        expect(
          () => QrPayloadParser.parse(uri),
          throwsA(isA<QrPayloadParseException>()),
        );
      });

      test('throws when the host segment is not "pair"', () {
        const uri = 'qcopy://other?host=h&port=8443&pairing_id=id'
            '&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1';
        expect(
          () => QrPayloadParser.parse(uri),
          throwsA(isA<QrPayloadParseException>()),
        );
      });

      test('throws when a required field is missing (no port)', () {
        const uri = 'qcopy://pair?host=h&pairing_id=id'
            '&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1';
        expect(
          () => QrPayloadParser.parse(uri),
          throwsA(isA<QrPayloadParseException>()),
        );
      });

      test('throws when port is not an integer', () {
        const uri = 'qcopy://pair?host=h&port=notaport&pairing_id=id'
            '&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1';
        expect(
          () => QrPayloadParser.parse(uri),
          throwsA(isA<QrPayloadParseException>()),
        );
      });

      test('throws when port is out of the 1..65535 range', () {
        const uri = 'qcopy://pair?host=h&port=99999&pairing_id=id'
            '&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1';
        expect(
          () => QrPayloadParser.parse(uri),
          throwsA(isA<QrPayloadParseException>()),
        );
      });

      test('throws when ttl is not an integer', () {
        const uri = 'qcopy://pair?host=h&port=8443&pairing_id=id'
            '&fp=a1b2c3d4e5f6a7b8&ttl=forever&proto=v1';
        expect(
          () => QrPayloadParser.parse(uri),
          throwsA(isA<QrPayloadParseException>()),
        );
      });

      test('throws when fp is not 16 hex characters', () {
        const uri = 'qcopy://pair?host=h&port=8443&pairing_id=id'
            '&fp=short&ttl=300&proto=v1';
        expect(
          () => QrPayloadParser.parse(uri),
          throwsA(isA<QrPayloadParseException>()),
        );
      });

      test('throws on a completely malformed string', () {
        expect(
          () => QrPayloadParser.parse('not a uri at all'),
          throwsA(isA<QrPayloadParseException>()),
        );
      });
    });
  });

  group('QrPayload', () {
    test('exposes immutable fields incl. nullable totp', () {
      const withCode = QrPayload(
        host: '192.168.1.10',
        port: 9443,
        apiPort: 8443,
        pairingId: 'id',
        totp: '435827',
        fp: 'a1b2c3d4e5f6a7b8',
        ttl: 300,
        proto: 'v1',
      );
      expect(withCode.host, '192.168.1.10');
      expect(withCode.restPort, 8443);
      expect(withCode.totp, '435827');

      const withoutCode = QrPayload(
        host: '192.168.1.10',
        port: 9443,
        apiPort: null,
        pairingId: 'id',
        totp: null,
        fp: 'a1b2c3d4e5f6a7b8',
        ttl: 300,
        proto: 'v1',
      );
      expect(withoutCode.totp, isNull);
      expect(withoutCode.restPort, 9443); // falls back to the gateway port
    });

    test('masks the code in toString so logs cannot replay it', () {
      const payload = QrPayload(
        host: 'h',
        port: 9443,
        apiPort: 8443,
        pairingId: 'id',
        totp: '435827',
        fp: 'a1b2c3d4e5f6a7b8',
        ttl: 300,
        proto: 'v1',
      );
      expect(payload.toString(), isNot(contains('435827')));
      expect(payload.toString(), contains('totp: ***'));
    });
  });
}
