import 'package:json_annotation/json_annotation.dart';

import 'message_payload.dart';

part 'sync_payloads.g.dart';

/// SYNC payload (C → S). Contract §2.3.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class SyncPayload extends MessagePayload {
  const SyncPayload({required this.lastCursor, this.limit});

  /// server_ts cursor (ascending, exclusive lower bound).
  @JsonKey(name: 'last_cursor')
  final int lastCursor;

  final int? limit;

  factory SyncPayload.fromJson(Map<String, dynamic> json) =>
      _$SyncPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$SyncPayloadToJson(this);
}

/// SYNC_BATCH payload (S → C). Contract §2.3.
///
/// `records` are kept as opaque JSON maps because the full clip-record domain
/// model belongs to the sync task (T-09/T-15). At the codec layer the only
/// contract guarantee is faithful roundtrip, which opaque maps preserve.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class SyncBatchPayload extends MessagePayload {
  const SyncBatchPayload({
    required this.records,
    required this.hasMore,
    required this.nextCursor,
  });

  final List<Map<String, dynamic>> records;

  @JsonKey(name: 'has_more')
  final bool hasMore;

  @JsonKey(name: 'next_cursor')
  final int nextCursor;

  factory SyncBatchPayload.fromJson(Map<String, dynamic> json) =>
      _$SyncBatchPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$SyncBatchPayloadToJson(this);
}
