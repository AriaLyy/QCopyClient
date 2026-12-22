// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'error_payload.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ErrorPayload _$ErrorPayloadFromJson(Map<String, dynamic> json) => ErrorPayload(
      code: json['code'] as String,
      reason: json['reason'] as String,
      fatal: json['fatal'] as bool,
    );

Map<String, dynamic> _$ErrorPayloadToJson(ErrorPayload instance) =>
    <String, dynamic>{
      'code': instance.code,
      'reason': instance.reason,
      'fatal': instance.fatal,
    };
