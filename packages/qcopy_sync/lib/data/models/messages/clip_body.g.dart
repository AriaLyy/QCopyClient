// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'clip_body.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ClipBody _$ClipBodyFromJson(Map<String, dynamic> json) => ClipBody(
      text: json['text'] as String?,
      thumbnailB64: json['thumbnail_b64'] as String?,
      fullStorageKey: json['full_storage_key'] as String?,
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      filename: json['filename'] as String?,
      mime: json['mime'] as String?,
      size: (json['size'] as num?)?.toInt(),
      dataB64: json['data_b64'] as String?,
      storageKey: json['storage_key'] as String?,
    );

Map<String, dynamic> _$ClipBodyToJson(ClipBody instance) => <String, dynamic>{
      if (instance.text case final value?) 'text': value,
      if (instance.thumbnailB64 case final value?) 'thumbnail_b64': value,
      if (instance.fullStorageKey case final value?) 'full_storage_key': value,
      if (instance.width case final value?) 'width': value,
      if (instance.height case final value?) 'height': value,
      if (instance.filename case final value?) 'filename': value,
      if (instance.mime case final value?) 'mime': value,
      if (instance.size case final value?) 'size': value,
      if (instance.dataB64 case final value?) 'data_b64': value,
      if (instance.storageKey case final value?) 'storage_key': value,
    };
