// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'control_payloads.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PinPayload _$PinPayloadFromJson(Map<String, dynamic> json) => PinPayload(
      recordId: json['record_id'] as String,
      pinned: json['pinned'] as bool,
    );

Map<String, dynamic> _$PinPayloadToJson(PinPayload instance) =>
    <String, dynamic>{
      'record_id': instance.recordId,
      'pinned': instance.pinned,
    };

DeletePayload _$DeletePayloadFromJson(Map<String, dynamic> json) =>
    DeletePayload(
      recordId: json['record_id'] as String,
    );

Map<String, dynamic> _$DeletePayloadToJson(DeletePayload instance) =>
    <String, dynamic>{
      'record_id': instance.recordId,
    };

BroadcastChangePayload _$BroadcastChangePayloadFromJson(
        Map<String, dynamic> json) =>
    BroadcastChangePayload(
      recordId: json['record_id'] as String,
      serverTs: (json['server_ts'] as num).toInt(),
      byDevice: json['by_device'] as String,
      pinned: json['pinned'] as bool?,
    );

Map<String, dynamic> _$BroadcastChangePayloadToJson(
        BroadcastChangePayload instance) =>
    <String, dynamic>{
      'record_id': instance.recordId,
      if (instance.pinned case final value?) 'pinned': value,
      'server_ts': instance.serverTs,
      'by_device': instance.byDevice,
    };

PingPongPayload _$PingPongPayloadFromJson(Map<String, dynamic> json) =>
    PingPongPayload();

Map<String, dynamic> _$PingPongPayloadToJson(PingPongPayload instance) =>
    <String, dynamic>{};

KickedPayload _$KickedPayloadFromJson(Map<String, dynamic> json) =>
    KickedPayload(
      reason: json['reason'] as String,
    );

Map<String, dynamic> _$KickedPayloadToJson(KickedPayload instance) =>
    <String, dynamic>{
      'reason': instance.reason,
    };
