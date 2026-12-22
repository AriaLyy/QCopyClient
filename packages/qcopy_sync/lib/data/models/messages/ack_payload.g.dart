// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ack_payload.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AckPayload _$AckPayloadFromJson(Map<String, dynamic> json) => AckPayload(
      serverTs: (json['server_ts'] as num).toInt(),
      accepted: json['accepted'] as bool,
      storageKey: json['storage_key'] as String?,
      recordId: json['record_id'] as String?,
      code: json['code'] as String?,
      reason: json['reason'] as String?,
    );

Map<String, dynamic> _$AckPayloadToJson(AckPayload instance) =>
    <String, dynamic>{
      'server_ts': instance.serverTs,
      if (instance.storageKey case final value?) 'storage_key': value,
      if (instance.recordId case final value?) 'record_id': value,
      'accepted': instance.accepted,
      if (instance.code case final value?) 'code': value,
      if (instance.reason case final value?) 'reason': value,
    };
