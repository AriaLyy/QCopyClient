import 'package:json_annotation/json_annotation.dart';

import 'clip_body.dart';
import 'message_payload.dart';

part 'broadcast_clip_payload.g.dart';

/// BROADCAST_CLIP payload (S → C). Contract §2.3.
///
/// Same shape as PUSH_CLIP plus `server_ts` and `record_id`; never sent back
/// to the source device (BR-M04).
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class BroadcastClipPayload extends MessagePayload {
  const BroadcastClipPayload({
    required this.type,
    required this.body,
    required this.sourceDevice,
    required this.sourceApp,
    required this.clientTs,
    required this.serverTs,
    required this.recordId,
    this.dedupHash,
    this.pinned = false,
  });

  final ClipType type;

  @JsonKey(name: 'payload')
  final ClipBody body;

  @JsonKey(name: 'source_device')
  final String sourceDevice;

  @JsonKey(name: 'source_app')
  final String sourceApp;

  @JsonKey(name: 'client_ts')
  final int clientTs;

  @JsonKey(name: 'dedup_hash')
  final String? dedupHash;

  @JsonKey(name: 'server_ts')
  final int serverTs;

  @JsonKey(name: 'record_id')
  final String recordId;

  /// Whether the hub has this clip favorited (protocol addendum §4.5). A clip
  /// that arrives already pinned must land pinned.
  final bool pinned;

  factory BroadcastClipPayload.fromJson(Map<String, dynamic> json) =>
      _$BroadcastClipPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$BroadcastClipPayloadToJson(this);
}
