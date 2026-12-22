// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'broadcast_clip_payload.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BroadcastClipPayload _$BroadcastClipPayloadFromJson(
        Map<String, dynamic> json) =>
    BroadcastClipPayload(
      type: $enumDecode(_$ClipTypeEnumMap, json['type']),
      body: ClipBody.fromJson(json['payload'] as Map<String, dynamic>),
      sourceDevice: json['source_device'] as String,
      sourceApp: json['source_app'] as String,
      clientTs: (json['client_ts'] as num).toInt(),
      serverTs: (json['server_ts'] as num).toInt(),
      recordId: json['record_id'] as String,
      dedupHash: json['dedup_hash'] as String?,
      pinned: json['pinned'] as bool? ?? false,
    );

Map<String, dynamic> _$BroadcastClipPayloadToJson(
        BroadcastClipPayload instance) =>
    <String, dynamic>{
      'type': _$ClipTypeEnumMap[instance.type]!,
      'payload': instance.body.toJson(),
      'source_device': instance.sourceDevice,
      'source_app': instance.sourceApp,
      'client_ts': instance.clientTs,
      if (instance.dedupHash case final value?) 'dedup_hash': value,
      'server_ts': instance.serverTs,
      'record_id': instance.recordId,
      'pinned': instance.pinned,
    };

const _$ClipTypeEnumMap = {
  ClipType.text: 'text',
  ClipType.image: 'image',
  ClipType.fileSmall: 'file_small',
  ClipType.fileLarge: 'file_large',
};
