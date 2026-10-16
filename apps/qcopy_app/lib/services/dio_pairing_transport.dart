// Production PairingTransport: the hub's unauthenticated pairing REST
// (`POST /api/pairing/hello` / `POST /api/pairing/complete`).
//
// Plain HTTP on purpose. The hub exposes this surface from axum on its
// `api_port` with no TLS terminator; the TLS/WSS story only exists for the
// post-pairing sync channel, which pins the certificate PEM that `complete`
// hands back. Pairing confidentiality does not ride on this channel either:
// SPAKE2 is a PAKE, so an on-path attacker cannot derive the AEAD key without
// the 6-digit dashboard code the user reads in.
//
// Field names follow the hub handlers in
// QCopy/hub/crates/api/src/routes/pairing.rs — snake_case on the wire, and the
// hub answers errors with `{code, reason}`, which maps onto
// [PairingHttpException] one-for-one.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// [PairingTransport] over the hub REST pairing endpoints for one `host:port`.
class DioPairingTransport implements PairingTransport {
  /// Creates a transport dialing [hostPort] (`host:port`, already validated by
  /// the pairing UI). Pass [dio] to reuse a client — or to inject one in
  /// tests.
  DioPairingTransport({required this.hostPort, Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 30),
              responseType: ResponseType.json,
            ));

  /// Hub address of the pairing target.
  final String hostPort;

  final Dio _dio;

  static const String _helloPath = '/api/pairing/hello';
  static const String _completePath = '/api/pairing/complete';

  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) async {
    final data = await _post(_helloPath, {'pairing_id': request.pairingId});
    return PairingHelloResponse(
      serverId: _requiredField(data, 'server_id'),
      serverFingerprint: _requiredField(data, 'server_fingerprint'),
      protoVersion: _requiredField(data, 'proto_version'),
      serverPubkeySpake2Base64: _requiredField(data, 'server_pubkey_spake2'),
    );
  }

  @override
  Future<PairingCompleteResponse> complete(
    PairingCompleteRequest request,
  ) async {
    final data = await _post(_completePath, {
      'pairing_id': request.pairingId,
      'client_pubkey_spake2': request.clientPubkeySpake2Base64,
      // The hub reads this field as hex (`client_ed25519_pubkey_hex` in
      // pairing.rs) while the kernel DTO carries base64.
      'client_ed25519_pubkey': _hex(
        base64Decode(request.clientEd25519PubkeyBase64),
      ),
      'device_name': request.deviceName,
      'platform': request.platform,
      // `nonce` is deliberately absent: the hub takes the nonce inside the
      // AEAD payload, not as a sibling field.
      'encrypted_payload': request.encryptedPayloadBase64,
    });
    return PairingCompleteResponse(
      deviceId: _requiredField(data, 'device_id'),
      serverCertPem: _requiredField(data, 'server_cert_pem'),
      serverSignature: _requiredField(data, 'server_signature'),
      pairedAt: _requiredIntField(data, 'paired_at'),
    );
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        _hubUri(path).toString(),
        data: body,
      );
    } on DioException catch (e) {
      if (e.response == null) rethrow;
      throw _httpError(e.response!);
    }

    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw PairingHttpException(
        statusCode: response.statusCode ?? 0,
        code: 'SCHEMA_INVALID',
        reason: '$path: expected a JSON object body',
      );
    }
    return data;
  }

  /// Non-2xx → the hub's `{code, reason}` pair.
  PairingHttpException _httpError(Response<dynamic> response) {
    final body = response.data;
    final isPairingBody = body is Map;
    return PairingHttpException(
      statusCode: response.statusCode ?? 0,
      code: isPairingBody ? body['code'] as String? : null,
      reason: isPairingBody
          ? '${body['reason']}'
          : 'unexpected ${response.statusCode} body: $body',
    );
  }

  Uri _hubUri(String path) {
    final trimmed = hostPort.trim();
    final colon = trimmed.lastIndexOf(':');
    var host = colon < 0 ? trimmed : trimmed.substring(0, colon);
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    return Uri(
      scheme: 'http',
      host: host,
      port: colon < 0 ? null : int.tryParse(trimmed.substring(colon + 1)),
      path: path,
    );
  }

  static String _requiredField(Map<String, dynamic> data, String field) {
    final value = data[field];
    if (value is String && value.isNotEmpty) return value;
    throw PairingHttpException(
      statusCode: 0,
      code: 'SCHEMA_INVALID',
      reason: 'pairing response is missing "$field"',
    );
  }

  static int _requiredIntField(Map<String, dynamic> data, String field) {
    final value = data[field];
    if (value is int) return value;
    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw PairingHttpException(
      statusCode: 0,
      code: 'SCHEMA_INVALID',
      reason: 'pairing response is missing "$field"',
    );
  }

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
