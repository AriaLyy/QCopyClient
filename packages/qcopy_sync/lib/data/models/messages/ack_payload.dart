import 'package:json_annotation/json_annotation.dart';

import 'message_payload.dart';

part 'ack_payload.g.dart';

/// ACK payload (S → C). Contract §2.3 / §2.5.
///
/// `accepted=false` carries a business `code` (e.g. DUP_PUSH, QUOTA_EXCEEDED,
/// SCHEMA_INVALID, NOT_FOUND). `storage_key` is present on successful
/// persistence.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class AckPayload extends MessagePayload {
  const AckPayload({
    required this.serverTs,
    required this.accepted,
    this.storageKey,
    this.recordId,
    this.code,
    this.reason,
  });

  @JsonKey(name: 'server_ts')
  final int serverTs;

  /// Present when the clip was persisted (content-addressed key).
  @JsonKey(name: 'storage_key')
  final String? storageKey;

  /// Echoed by the hub: the record UUID on a push reply, the content key on a
  /// PIN / DELETE reply (protocol addendum §4.4). Absent on replies from
  /// before the addendum.
  @JsonKey(name: 'record_id')
  final String? recordId;

  final bool accepted;

  /// Business code when `accepted=false` (contract §2.5).
  final String? code;

  /// Human-readable explanation; for logging only.
  final String? reason;

  factory AckPayload.fromJson(Map<String, dynamic> json) =>
      _$AckPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$AckPayloadToJson(this);
}
