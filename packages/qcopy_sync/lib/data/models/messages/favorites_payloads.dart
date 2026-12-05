import 'package:json_annotation/json_annotation.dart';

import 'message_payload.dart';

part 'favorites_payloads.g.dart';

/// FAVORITES_QUERY payload (C → S). Protocol addendum "favorites" §4.7.
///
/// Sent after every reconnect: asks the hub what changed in favorites and
/// deletes while this device was away. Replied to with a
/// [FavoritesSnapshotPayload] that echoes this request's `ts`.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class FavoritesQueryPayload extends MessagePayload {
  const FavoritesQueryPayload({required this.keys, this.deletedSince});

  /// Content keys of every clip favorited on this device; may be empty.
  final List<String> keys;

  /// This device's delete cursor — the `deleted_cursor` of the last
  /// snapshot. Absent means 0: never reconciled.
  @JsonKey(name: 'deleted_since')
  final int? deletedSince;

  factory FavoritesQueryPayload.fromJson(Map<String, dynamic> json) =>
      _$FavoritesQueryPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$FavoritesQueryPayloadToJson(this);
}

/// FAVORITES_SNAPSHOT payload (S → C). Protocol addendum "favorites" §4.8.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class FavoritesSnapshotPayload extends MessagePayload {
  const FavoritesSnapshotPayload({
    required this.pinned,
    required this.missing,
    required this.deleted,
    required this.deletedCursor,
  });

  /// Content keys of every live clip the hub has favorited, deduplicated.
  final List<String> pinned;

  /// Those of the requested keys the hub has no live record for.
  final List<String> missing;

  /// Clips a user deleted since the query's `deleted_since`. Expiry sweeps
  /// are not in it.
  final List<DeletedKeyPayload> deleted;

  /// The largest `deleted_at` this snapshot covers — the next query's
  /// `deleted_since`.
  @JsonKey(name: 'deleted_cursor')
  final int deletedCursor;

  factory FavoritesSnapshotPayload.fromJson(Map<String, dynamic> json) =>
      _$FavoritesSnapshotPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$FavoritesSnapshotPayloadToJson(this);
}

/// One entry of [FavoritesSnapshotPayload.deleted].
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class DeletedKeyPayload {
  const DeletedKeyPayload({required this.recordId, required this.deletedAt});

  /// The deleted clip's content key.
  @JsonKey(name: 'record_id')
  final String recordId;

  /// When the hub deleted it (unix_ms).
  @JsonKey(name: 'deleted_at')
  final int deletedAt;

  factory DeletedKeyPayload.fromJson(Map<String, dynamic> json) =>
      _$DeletedKeyPayloadFromJson(json);

  Map<String, dynamic> toJson() => _$DeletedKeyPayloadToJson(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeletedKeyPayload &&
          recordId == other.recordId &&
          deletedAt == other.deletedAt;

  @override
  int get hashCode => Object.hash(recordId, deletedAt);
}
