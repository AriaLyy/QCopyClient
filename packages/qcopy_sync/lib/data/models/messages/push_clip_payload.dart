import 'package:json_annotation/json_annotation.dart';

import 'clip_body.dart';
import 'message_payload.dart';

part 'push_clip_payload.g.dart';

/// PUSH_CLIP payload (C → S). Contract §2.3 / §2.4.
///
/// Carries one of four clip variants via [type] + [body]; the body field set
/// is governed by §2.4 (text / image / file_small / file_large).
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class PushClipPayload extends MessagePayload {
  const PushClipPayload({
    required this.type,
    required this.body,
    required this.sourceDevice,
    required this.sourceApp,
    required this.clientTs,
    this.dedupHash,
  });

  final ClipType type;

  /// Nested clip content; serialized under the contract `payload` key.
  @JsonKey(name: 'payload')
  final ClipBody body;

  @JsonKey(name: 'source_device')
  final String sourceDevice;

  @JsonKey(name: 'source_app')
  final String sourceApp;

  @JsonKey(name: 'client_ts')
  final int clientTs;

  /// Optional sha256 of canonicalized payload (dedup hint).
  @JsonKey(name: 'dedup_hash')
  final String? dedupHash;

  factory PushClipPayload.fromJson(Map<String, dynamic> json) =>
      _$PushClipPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$PushClipPayloadToJson(this);
}
