import 'package:json_annotation/json_annotation.dart';

import 'message_payload.dart';

part 'error_payload.g.dart';

/// ERROR payload (S → C, post-handshake). Contract §2.3 / §5.1.
///
/// `fatal=true` -> client must disconnect immediately; `fatal=false` -> the
/// connection stays usable. Codes are shared with REST (§5.2).
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class ErrorPayload extends MessagePayload {
  const ErrorPayload({
    required this.code,
    required this.reason,
    required this.fatal,
  });

  final String code;

  final String reason;

  final bool fatal;

  factory ErrorPayload.fromJson(Map<String, dynamic> json) =>
      _$ErrorPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$ErrorPayloadToJson(this);
}
