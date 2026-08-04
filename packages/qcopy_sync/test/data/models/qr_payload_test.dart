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
        'qcopy://pair?host=192.168.1.10&port=8443'
        '&pairing_id=01HXX-1234-5678-9abc&totp_secret=JBSWY3DPEHPK3PXP'
        '&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1';

    test('parses every field of a valid same-LAN URI', () {
      final payload = QrPayloadParser.parse(validSameLanUri);
      expect(payload.host, '192.168.1.10');
      expect(payload.port, 8443);
      expect(payload.pairingId, '01HXX-1234-5678-9abc');
      expect(payload.totpSecret, 'JBSWY3DPEHPK3PXP');
      expect(payload.fp, 'a1b2c3d4e5f6a7b8');
      expect(payload.ttl, 300);
      expect(payload.proto, 'v1');
    });

    test('tolerates an absent totp_secret on the cross-network path', () {
      const uri = 'qcopy://pair?host=10.0.0.5&port=8443'
          '&pairing_id=abc&fp=a1b2c3d4e5f6a7b8&ttl=120&proto=v1';
      final payload = QrPayloadParser.parse(uri);
      expect(payload.totpSecret, isNull);
      expect(payload.host, '10.0.0.5');
      expect(payload.ttl, 120);
    });

    group('rejects invalid input (AC-T13-3 illegal cases)', () {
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
    test('exposes immutable fields incl. nullable totpSecret', () {
      const withSecret = QrPayload(
        host: '192.168.1.10',
        port: 8443,
        pairingId: 'id',
        totpSecret: 'SECRET',
        fp: 'a1b2c3d4e5f6a7b8',
        ttl: 300,
        proto: 'v1',
      );
      expect(withSecret.host, '192.168.1.10');
      expect(withSecret.totpSecret, 'SECRET');

      const withoutSecret = QrPayload(
        host: '192.168.1.10',
        port: 8443,
        pairingId: 'id',
        totpSecret: null,
        fp: 'a1b2c3d4e5f6a7b8',
        ttl: 300,
        proto: 'v1',
      );
      expect(withoutSecret.totpSecret, isNull);
    });
  });
}
