// DioPairingTransport tests against a real local HTTP server — the wire shape
// (paths, snake_case fields, hex pubkey, error body mapping) is exactly what
// the hub handler in QCopy/hub/crates/api/src/routes/pairing.rs defines, so
// these tests pin the client to that contract instead of to a mock's opinion.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/dio_pairing_transport.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Captures the request the transport sent, for wire-shape assertions.
class _Capture {
  String? path;
  Map<String, dynamic>? body;
}

Future<HttpServer> _serve(
  _Capture capture, {
  required int status,
  required Map<String, dynamic> body,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    capture.path = request.uri.path;
    capture.body =
        jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>;
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await request.response.close();
  });
  return server;
}

DioPairingTransport _transport(HttpServer server) =>
    DioPairingTransport(hostPort: '${server.address.address}:${server.port}');

const _helloOk = {
  'server_id': 'a1b2c3d4e5f6a7b8',
  'server_fingerprint': 'deadbeefcafe0001',
  'proto_version': 'v1',
  'server_pubkey_spake2': 'AAEC',
};

void main() {
  group('hello', () {
    test('posts pairing_id and maps the hub snake_case response', () async {
      final capture = _Capture();
      final server = await _serve(capture, status: 200, body: _helloOk);
      addTearDown(server.close);

      final response = await _transport(server)
          .hello(const PairingHelloRequest(pairingId: '30A2D951'));

      expect(capture.path, '/api/pairing/hello');
      expect(capture.body, {'pairing_id': '30A2D951'});
      expect(response.serverId, 'a1b2c3d4e5f6a7b8');
      expect(response.serverFingerprint, 'deadbeefcafe0001');
      expect(response.protoVersion, 'v1');
      expect(response.serverPubkeySpake2Base64, 'AAEC');
    });

    test('carries the hub error code and status through', () async {
      final server = await _serve(
        _Capture(),
        status: 404,
        body: const {
          'code': 'NOT_FOUND',
          'reason': 'pairing session not found: DEADBEEF',
        },
      );
      addTearDown(server.close);

      await expectLater(
        _transport(server).hello(const PairingHelloRequest(pairingId: 'X')),
        throwsA(isA<PairingHttpException>()
            .having((e) => e.statusCode, 'statusCode', 404)
            .having((e) => e.code, 'code', 'NOT_FOUND')),
      );
    });

    test('rejects a response that omits a required field', () async {
      final server = await _serve(_Capture(), status: 200, body: const {
        'server_id': 'a1b2c3d4e5f6a7b8',
        'proto_version': 'v1',
        'server_pubkey_spake2': 'AAEC',
      });
      addTearDown(server.close);

      await expectLater(
        _transport(server).hello(const PairingHelloRequest(pairingId: 'X')),
        throwsA(isA<PairingHttpException>().having(
          (e) => e.reason,
          'reason',
          contains('server_fingerprint'),
        )),
      );
    });
  });

  group('complete', () {
    test('sends the ed25519 pubkey as hex and no nonce field', () async {
      final capture = _Capture();
      final server = await _serve(capture, status: 200, body: const {
        'device_id': 'dev-0001',
        'server_cert_pem': '-----BEGIN CERTIFICATE-----',
        'server_signature': 'sig',
        'paired_at': 1690000000000,
      });
      addTearDown(server.close);

      final ed25519Pubkey = List<int>.generate(32, (i) => i);
      final response = await _transport(server).complete(
        PairingCompleteRequest(
          pairingId: '30A2D951',
          clientPubkeySpake2Base64: 'AAEC',
          clientEd25519PubkeyHex:
              ed25519Pubkey.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
          deviceName: 'MacBook',
          platform: 'macos',
          encryptedPayloadBase64: 'BAAFAA==',
        ),
      );

      expect(capture.path, '/api/pairing/complete');
      expect(
        capture.body!['client_ed25519_pubkey'],
        '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f',
      );
      expect(capture.body!.containsKey('nonce'), isFalse);
      expect(capture.body!['encrypted_payload'], 'BAAFAA==');
      expect(capture.body!['device_name'], 'MacBook');
      expect(response.deviceId, 'dev-0001');
      expect(response.pairedAt, 1690000000000);
    });
  });
}
