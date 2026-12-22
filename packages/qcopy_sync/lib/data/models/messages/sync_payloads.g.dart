// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_payloads.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SyncPayload _$SyncPayloadFromJson(Map<String, dynamic> json) => SyncPayload(
      lastCursor: (json['last_cursor'] as num).toInt(),
      limit: (json['limit'] as num?)?.toInt(),
    );

Map<String, dynamic> _$SyncPayloadToJson(SyncPayload instance) =>
    <String, dynamic>{
      'last_cursor': instance.lastCursor,
      if (instance.limit case final value?) 'limit': value,
    };

SyncBatchPayload _$SyncBatchPayloadFromJson(Map<String, dynamic> json) =>
    SyncBatchPayload(
      records: (json['records'] as List<dynamic>)
          .map((e) => e as Map<String, dynamic>)
          .toList(),
      hasMore: json['has_more'] as bool,
      nextCursor: (json['next_cursor'] as num).toInt(),
    );

Map<String, dynamic> _$SyncBatchPayloadToJson(SyncBatchPayload instance) =>
    <String, dynamic>{
      'records': instance.records,
      'has_more': instance.hasMore,
      'next_cursor': instance.nextCursor,
    };
