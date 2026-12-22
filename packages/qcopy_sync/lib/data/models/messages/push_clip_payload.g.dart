// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'push_clip_payload.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PushClipPayload _$PushClipPayloadFromJson(Map<String, dynamic> json) =>
    PushClipPayload(
      type: $enumDecode(_$ClipTypeEnumMap, json['type']),
      body: ClipBody.fromJson(json['payload'] as Map<String, dynamic>),
      sourceDevice: json['source_device'] as String,
      sourceApp: json['source_app'] as String,
      clientTs: (json['client_ts'] as num).toInt(),
      dedupHash: json['dedup_hash'] as String?,
    );

Map<String, dynamic> _$PushClipPayloadToJson(PushClipPayload instance) =>
    <String, dynamic>{
      'type': _$ClipTypeEnumMap[instance.type]!,
      'payload': instance.body.toJson(),
      'source_device': instance.sourceDevice,
      'source_app': instance.sourceApp,
      'client_ts': instance.clientTs,
      if (instance.dedupHash case final value?) 'dedup_hash': value,
    };

const _$ClipTypeEnumMap = {
  ClipType.text: 'text',
  ClipType.image: 'image',
  ClipType.fileSmall: 'file_small',
  ClipType.fileLarge: 'file_large',
};
