import 'package:json_annotation/json_annotation.dart';

import 'message_payload.dart';

part 'control_payloads.g.dart';

/// PIN payload (C → S). Contract §2.3.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class PinPayload extends MessagePayload {
  const PinPayload({required this.recordId, required this.pinned});

  @JsonKey(name: 'record_id')
  final String recordId;

  final bool pinned;

  factory PinPayload.fromJson(Map<String, dynamic> json) =>
      _$PinPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$PinPayloadToJson(this);
}

/// DELETE payload (C → S). Contract §2.3 (soft delete).
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class DeletePayload extends MessagePayload {
  const DeletePayload({required this.recordId});

  @JsonKey(name: 'record_id')
  final String recordId;

  factory DeletePayload.fromJson(Map<String, dynamic> json) =>
      _$DeletePayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$DeletePayloadToJson(this);
}

/// BROADCAST_PIN / BROADCAST_DELETE payload (S → C). Contract §2.3.
///
/// Both broadcasts share the shape `{record_id, server_ts, by_device}`, so a
/// single class is reused; only BROADCAST_PIN adds `pinned`.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class BroadcastChangePayload extends MessagePayload {
  const BroadcastChangePayload({
    required this.recordId,
    required this.serverTs,
    required this.byDevice,
    this.pinned,
  });

  @JsonKey(name: 'record_id')
  final String recordId;

  /// New favorite state. Carried by BROADCAST_PIN only; absent on
  /// BROADCAST_DELETE and on frames from before the protocol addendum.
  final bool? pinned;

  @JsonKey(name: 'server_ts')
  final int serverTs;

  @JsonKey(name: 'by_device')
  final String byDevice;

  factory BroadcastChangePayload.fromJson(Map<String, dynamic> json) =>
      _$BroadcastChangePayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$BroadcastChangePayloadToJson(this);
}

/// PING / PONG payload (C ↔ S). Contract §2.3 (30s heartbeat, empty body).
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class PingPongPayload extends MessagePayload {
  const PingPongPayload();

  factory PingPongPayload.fromJson(Map<String, dynamic> json) =>
      _$PingPongPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$PingPongPayloadToJson(this);
}

/// KICKED payload (S → C). Contract §2.3 (device revocation).
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class KickedPayload extends MessagePayload {
  const KickedPayload({required this.reason});

  final String reason;

  factory KickedPayload.fromJson(Map<String, dynamic> json) =>
      _$KickedPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$KickedPayloadToJson(this);
}
