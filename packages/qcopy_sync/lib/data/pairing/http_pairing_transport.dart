// Production [PairingTransport] over `dart:io` HTTP (pure Dart — keeps the
// qcopy_sync package SDK-only). Plain HTTP by design in v1: the pairing
// payloads are protected by SPAKE2+AEAD, and the hub's REST surface serves
// TLS at the deployment layer (contract v1.2.1 §1.1 注记).
library qcopy_sync.data.pairing.http_pairing_transport;

import 'dart:convert';
import 'dart:io';

import 'spake2_pairing.dart';

/// HTTP transport for `POST /api/pairing/hello|complete`.
///
/// The endpoint is runtime-supplied (mDNS `api_port` / manual host:port) via
/// [setEndpoint]; requests before [setEndpoint] throw [StateError].
class HttpPairingTransport implements PairingTransport {
  String? _host;
  int? _port;

  @override
  void setEndpoint(String host, int port) {
    _host = host;
    _port = port;
  }

  String get _base {
    final host = _host;
    final port = _port;
    if (host == null || host.isEmpty || port == null || port <= 0) {
      throw StateError('pairing transport endpoint not set');
    }
    return 'http://$host:$port';
  }

  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) async {
    final body = await _postJson('/api/pairing/hello', {
      'pairing_id': request.pairingId,
    });
    return PairingHelloResponse(
      serverId: body['server_id'] as String? ?? '',
      serverFingerprint: body['server_fingerprint'] as String? ?? '',
      protoVersion: body['proto_version'] as String? ?? 'v1',
      serverPubkeySpake2Base64: body['server_pubkey_spake2'] as String? ?? '',
    );
  }

  @override
  Future<PairingCompleteResponse> complete(PairingCompleteRequest request) async {
    final body = await _postJson('/api/pairing/complete', {
      'pairing_id': request.pairingId,
      'client_pubkey_spake2': request.clientPubkeySpake2Base64,
      'client_ed25519_pubkey': request.clientEd25519PubkeyHex,
      'device_name': request.deviceName,
      'platform': request.platform,
      'encrypted_payload': request.encryptedPayloadBase64,
    });
    return PairingCompleteResponse(
      deviceId: body['device_id'] as String? ?? '',
      serverCertPem: body['server_cert_pem'] as String? ?? '',
      serverSignature: body['server_signature'] as String? ?? '',
      pairedAt: (body['paired_at'] as num?)?.toInt() ?? 0,
    );
  }

  Future<Map<String, dynamic>> _postJson(String path, Map<String, dynamic> body) async {
    final client = HttpClient();
    try {
      final request = await client
          .postUrl(Uri.parse('$_base$path'))
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(body));
      final response = await request.close().timeout(const Duration(seconds: 10));
      final text = await response.transform(utf8.decoder).join();
      final Map<String, dynamic> decoded;
      try {
        decoded = jsonDecode(text) as Map<String, dynamic>;
      } on FormatException {
        throw PairingHttpException(
          statusCode: response.statusCode,
          code: null,
          reason: 'non-JSON response: ${text.substring(0, text.length.clamp(0, 120))}',
        );
      }
      if (response.statusCode >= 400) {
        throw PairingHttpException(
          statusCode: response.statusCode,
          code: decoded['code'] as String?,
          reason: decoded['reason'] as String? ?? decoded['message'] as String? ?? text,
        );
      }
      return decoded;
    } on PairingHttpException {
      rethrow;
    } catch (e) {
      throw PairingHttpException(
        statusCode: 0,
        code: null,
        reason: 'http error: $e',
      );
    } finally {
      client.close(force: true);
    }
  }
}
