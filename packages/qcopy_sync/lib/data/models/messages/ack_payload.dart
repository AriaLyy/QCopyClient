import 'package:json_annotation/json_annotation.dart';

import 'message_payload.dart';

part 'ack_payload.g.dart';

/// ACK payload (S → C). Contract §2.3 / §2.5.
///
/// `accepted=false` carries a business `code` (e.g. DUP_PUSH, QUOTA_EXCEEDED,
/// SCHEMA_INVALID). `storage_key` is present on successful persistence.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class AckPayload extends MessagePayload {
  const AckPayload({
    required this.serverTs,
    required this.accepted,
    this.storageKey,
    this.code,
  });

  @JsonKey(name: 'server_ts')
  final int serverTs;

  /// Present when the clip was persisted (content-addressed key).
  @JsonKey(name: 'storage_key')
  final String? storageKey;

  final bool accepted;

  /// Business code when `accepted=false` (contract §2.5).
  final String? code;

  factory AckPayload.fromJson(Map<String, dynamic> json) =>
      _$AckPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$AckPayloadToJson(this);
}
