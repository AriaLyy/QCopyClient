import 'package:json_annotation/json_annotation.dart';

import 'message_payload.dart';

part 'file_payloads.g.dart';

/// Optional byte range for DOWNLOAD_FILE. Contract §2.3.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class DownloadRange {
  const DownloadRange({required this.start, required this.end});

  final int start;
  final int end;

  factory DownloadRange.fromJson(Map<String, dynamic> json) =>
      _$DownloadRangeFromJson(json);

  Map<String, dynamic> toJson() => _$DownloadRangeToJson(this);
}

/// DOWNLOAD_FILE payload (C → S). Contract §2.3.
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class DownloadFilePayload extends MessagePayload {
  const DownloadFilePayload({required this.storageKey, this.range});

  @JsonKey(name: 'storage_key')
  final String storageKey;

  final DownloadRange? range;

  factory DownloadFilePayload.fromJson(Map<String, dynamic> json) =>
      _$DownloadFilePayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$DownloadFilePayloadToJson(this);
}

/// FILE_CHUNK payload (S → C). Contract §2.3.
///
/// Streamed chunk; single chunk payload <= 64KB base64. 404 maps to
/// ERROR{code: NOT_FOUND} upstream (handled by transport, not the codec).
@JsonSerializable(explicitToJson: true, includeIfNull: false)
class FileChunkPayload extends MessagePayload {
  const FileChunkPayload({
    required this.storageKey,
    required this.seq,
    required this.totalSeq,
    required this.dataBase64,
    required this.eof,
  });

  @JsonKey(name: 'storage_key')
  final String storageKey;

  final int seq;

  @JsonKey(name: 'total_seq')
  final int totalSeq;

  @JsonKey(name: 'data_base64')
  final String dataBase64;

  final bool eof;

  factory FileChunkPayload.fromJson(Map<String, dynamic> json) =>
      _$FileChunkPayloadFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$FileChunkPayloadToJson(this);
}
