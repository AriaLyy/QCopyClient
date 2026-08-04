import 'package:json_annotation/json_annotation.dart';

import 'message_payload.dart';

part 'auth_payloads.g.dart';

/// AUTH payload (C → S, handshake step 1). Contract §2.3 / §3.1.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class AuthPayload extends MessagePayload {
  const AuthPayload({required this.deviceId, required this.clientChallenge});

  @JsonKey(name: 'device_id')
  final String deviceId;

  /// 32-byte random hex.
  @JsonKey(name: 'client_challenge')
  final String clientChallenge;

  factory AuthPayload.fromJson(Map<String, dynamic> json) =>
      _$AuthPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$AuthPayloadToJson(this);
}

/// AUTH_CHALLENGE payload (S → C, handshake step 2). Contract §2.3 / §3.1.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class AuthChallengePayload extends MessagePayload {
  const AuthChallengePayload({
    required this.serverChallenge,
    required this.serverCertPem,
    required this.ts,
    required this.nonce,
  });

  /// 32-byte hex; 30s validity.
  @JsonKey(name: 'server_challenge')
  final String serverChallenge;

  @JsonKey(name: 'server_cert_pem')
  final String serverCertPem;

  final int ts;

  final String nonce;

  factory AuthChallengePayload.fromJson(Map<String, dynamic> json) =>
      _$AuthChallengePayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$AuthChallengePayloadToJson(this);
}

/// AUTH_PROOF payload (C → S, handshake step 3). Contract §2.3 / §3.1.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class AuthProofPayload extends MessagePayload {
  const AuthProofPayload({required this.signature});

  /// ed25519_sign(server_challenge, device_privkey), base64.
  final String signature;

  factory AuthProofPayload.fromJson(Map<String, dynamic> json) =>
      _$AuthProofPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$AuthProofPayloadToJson(this);
}

/// AUTH_OK payload (S → C). Contract §2.3 / §3.1.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class AuthOkPayload extends MessagePayload {
  const AuthOkPayload({required this.deviceId, required this.serverTs});

  @JsonKey(name: 'device_id')
  final String deviceId;

  @JsonKey(name: 'server_ts')
  final int serverTs;

  factory AuthOkPayload.fromJson(Map<String, dynamic> json) =>
      _$AuthOkPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$AuthOkPayloadToJson(this);
}

/// AUTH_FAIL payload (S → C). Contract §2.3 / §3.1 / §5.3.
///
/// Non-fatal: the connection stays open for retry (until IP rate-limit).
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class AuthFailPayload extends MessagePayload {
  const AuthFailPayload({required this.code, required this.reason});

  final String code;

  final String reason;

  factory AuthFailPayload.fromJson(Map<String, dynamic> json) =>
      _$AuthFailPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$AuthFailPayloadToJson(this);
}
