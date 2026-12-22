// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'favorites_payloads.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

FavoritesQueryPayload _$FavoritesQueryPayloadFromJson(
        Map<String, dynamic> json) =>
    FavoritesQueryPayload(
      keys: (json['keys'] as List<dynamic>).map((e) => e as String).toList(),
      deletedSince: (json['deleted_since'] as num?)?.toInt(),
    );

Map<String, dynamic> _$FavoritesQueryPayloadToJson(
        FavoritesQueryPayload instance) =>
    <String, dynamic>{
      'keys': instance.keys,
      if (instance.deletedSince case final value?) 'deleted_since': value,
    };

FavoritesSnapshotPayload _$FavoritesSnapshotPayloadFromJson(
        Map<String, dynamic> json) =>
    FavoritesSnapshotPayload(
      pinned:
          (json['pinned'] as List<dynamic>).map((e) => e as String).toList(),
      missing:
          (json['missing'] as List<dynamic>).map((e) => e as String).toList(),
      deleted: (json['deleted'] as List<dynamic>)
          .map((e) => DeletedKeyPayload.fromJson(e as Map<String, dynamic>))
          .toList(),
      deletedCursor: (json['deleted_cursor'] as num).toInt(),
    );

Map<String, dynamic> _$FavoritesSnapshotPayloadToJson(
        FavoritesSnapshotPayload instance) =>
    <String, dynamic>{
      'pinned': instance.pinned,
      'missing': instance.missing,
      'deleted': instance.deleted.map((e) => e.toJson()).toList(),
      'deleted_cursor': instance.deletedCursor,
    };

DeletedKeyPayload _$DeletedKeyPayloadFromJson(Map<String, dynamic> json) =>
    DeletedKeyPayload(
      recordId: json['record_id'] as String,
      deletedAt: (json['deleted_at'] as num).toInt(),
    );

Map<String, dynamic> _$DeletedKeyPayloadToJson(DeletedKeyPayload instance) =>
    <String, dynamic>{
      'record_id': instance.recordId,
      'deleted_at': instance.deletedAt,
    };
