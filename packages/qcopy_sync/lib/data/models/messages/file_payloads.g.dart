// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'file_payloads.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DownloadRange _$DownloadRangeFromJson(Map<String, dynamic> json) =>
    DownloadRange(
      start: (json['start'] as num).toInt(),
      end: (json['end'] as num).toInt(),
    );

Map<String, dynamic> _$DownloadRangeToJson(DownloadRange instance) =>
    <String, dynamic>{
      'start': instance.start,
      'end': instance.end,
    };

DownloadFilePayload _$DownloadFilePayloadFromJson(Map<String, dynamic> json) =>
    DownloadFilePayload(
      storageKey: json['storage_key'] as String,
      range: json['range'] == null
          ? null
          : DownloadRange.fromJson(json['range'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$DownloadFilePayloadToJson(
        DownloadFilePayload instance) =>
    <String, dynamic>{
      'storage_key': instance.storageKey,
      if (instance.range?.toJson() case final value?) 'range': value,
    };

FileChunkPayload _$FileChunkPayloadFromJson(Map<String, dynamic> json) =>
    FileChunkPayload(
      storageKey: json['storage_key'] as String,
      seq: (json['seq'] as num).toInt(),
      totalSeq: (json['total_seq'] as num).toInt(),
      dataBase64: json['data_base64'] as String,
      eof: json['eof'] as bool,
    );

Map<String, dynamic> _$FileChunkPayloadToJson(FileChunkPayload instance) =>
    <String, dynamic>{
      'storage_key': instance.storageKey,
      'seq': instance.seq,
      'total_seq': instance.totalSeq,
      'data_base64': instance.dataBase64,
      'eof': instance.eof,
    };
