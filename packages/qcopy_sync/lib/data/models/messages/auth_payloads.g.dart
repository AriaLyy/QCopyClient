// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'auth_payloads.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AuthPayload _$AuthPayloadFromJson(Map<String, dynamic> json) => AuthPayload(
      deviceId: json['device_id'] as String,
      clientChallenge: json['client_challenge'] as String,
    );

Map<String, dynamic> _$AuthPayloadToJson(AuthPayload instance) =>
    <String, dynamic>{
      'device_id': instance.deviceId,
      'client_challenge': instance.clientChallenge,
    };

AuthChallengePayload _$AuthChallengePayloadFromJson(
        Map<String, dynamic> json) =>
    AuthChallengePayload(
      serverChallenge: json['server_challenge'] as String,
      serverCertPem: json['server_cert_pem'] as String,
      ts: (json['ts'] as num).toInt(),
      nonce: json['nonce'] as String,
    );

Map<String, dynamic> _$AuthChallengePayloadToJson(
        AuthChallengePayload instance) =>
    <String, dynamic>{
      'server_challenge': instance.serverChallenge,
      'server_cert_pem': instance.serverCertPem,
      'ts': instance.ts,
      'nonce': instance.nonce,
    };

AuthProofPayload _$AuthProofPayloadFromJson(Map<String, dynamic> json) =>
    AuthProofPayload(
      signature: json['signature'] as String,
    );

Map<String, dynamic> _$AuthProofPayloadToJson(AuthProofPayload instance) =>
    <String, dynamic>{
      'signature': instance.signature,
    };

AuthOkPayload _$AuthOkPayloadFromJson(Map<String, dynamic> json) =>
    AuthOkPayload(
      deviceId: json['device_id'] as String,
      serverTs: (json['server_ts'] as num).toInt(),
    );

Map<String, dynamic> _$AuthOkPayloadToJson(AuthOkPayload instance) =>
    <String, dynamic>{
      'device_id': instance.deviceId,
      'server_ts': instance.serverTs,
    };

AuthFailPayload _$AuthFailPayloadFromJson(Map<String, dynamic> json) =>
    AuthFailPayload(
      code: json['code'] as String,
      reason: json['reason'] as String,
    );

Map<String, dynamic> _$AuthFailPayloadToJson(AuthFailPayload instance) =>
    <String, dynamic>{
      'code': instance.code,
      'reason': instance.reason,
    };
