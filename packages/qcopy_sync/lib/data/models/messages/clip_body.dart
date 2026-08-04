import 'package:json_annotation/json_annotation.dart';

part 'clip_body.g.dart';

/// The four clip content variants for PUSH_CLIP / BROADCAST_CLIP (contract §2.4).
///
/// Wire names match the contract lowercase strings exactly. [JsonValue]
/// keeps json_serializable aligned with the contract names rather than the
/// Dart enum identifier casing.
enum ClipType {
  @JsonValue('text')
  text,
  @JsonValue('image')
  image,
  @JsonValue('file_small')
  fileSmall,
  @JsonValue('file_large')
  fileLarge;

  String get wireName {
    switch (this) {
      case ClipType.text:
        return 'text';
      case ClipType.image:
        return 'image';
      case ClipType.fileSmall:
        return 'file_small';
      case ClipType.fileLarge:
        return 'file_large';
    }
  }

  static final Map<String, ClipType> _byWireName = {
    for (final v in ClipType.values) v.wireName: v,
  };

  static ClipType fromWireName(String wire) {
    final v = _byWireName[wire];
    if (v == null) {
      throw FormatException('Unknown ClipType: "$wire"');
    }
    return v;
  }
}

/// Nested clip content body inside PUSH_CLIP/BROADCAST_CLIP (contract §2.4).
///
/// Field applicability is governed by the enclosing [ClipType]; all fields are
/// nullable and only the relevant subset is populated for a given variant.
/// Field order follows the contract §2.4 listing for deterministic wire output.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class ClipBody {
  const ClipBody({
    this.text,
    this.thumbnailB64,
    this.fullStorageKey,
    this.width,
    this.height,
    this.filename,
    this.mime,
    this.size,
    this.dataB64,
    this.storageKey,
  });

  /// text variant.
  final String? text;

  /// image variant: inline thumbnail (<=64KB base64).
  @JsonKey(name: 'thumbnail_b64')
  final String? thumbnailB64;

  /// image variant: content-addressed key for the full-resolution original.
  @JsonKey(name: 'full_storage_key')
  final String? fullStorageKey;

  /// image variant: pixel width.
  final int? width;

  /// image variant: pixel height.
  final int? height;

  /// file_small / file_large: original filename.
  final String? filename;

  /// file_small / file_large: MIME type.
  final String? mime;

  /// file_small / file_large: raw byte count.
  final int? size;

  /// file_small (<=512KB): inline base64 content.
  @JsonKey(name: 'data_b64')
  final String? dataB64;

  /// file_large (>512KB): content-addressed key from prior /api/files/upload.
  @JsonKey(name: 'storage_key')
  final String? storageKey;

  factory ClipBody.fromJson(Map<String, dynamic> json) =>
      _$ClipBodyFromJson(json);

  Map<String, dynamic> toJson() => _$ClipBodyToJson(this);
}
