// T-12 (T-F07): file-shunt decision — inline vs upload.
//
// Splits a clipboard file by the 512 KB threshold (contract §2.2/§2.4):
//   <= 512 KB  -> PUSH_CLIP{file_small} with inline `data_b64`.
//   >  512 KB  -> upload first via [FileUploader] to obtain a `storage_key`,
//                 then PUSH_CLIP{file_large} referencing that key.
//
// The boundary is inclusive at the threshold (exactly 512 KB is inlined).

import 'dart:convert';

import '../../data/models/messages/clip_body.dart';
import '../../data/models/messages/push_clip_payload.dart';
import '../sync/sha256_hasher.dart';
import 'file_uploader.dart';

/// The contract inline threshold for `file_small` (contract §2.2).
///
/// 512 KB raw -> ~683 KB base64, safely under the 4 MB WS frame ceiling.
const int kFileSmallInlineThreshold = 512 * 1024;

/// Routes a clipboard file to the correct PUSH_CLIP variant.
///
/// Stateless apart from the injected [FileUploader]; the same instance can be
/// reused across pushes.
class FileRouter {
  FileRouter({
    required FileUploader uploader,
    Sha256Hasher hasher = const Sha256Hasher(),
    int inlineThreshold = kFileSmallInlineThreshold,
  })  : _uploader = uploader,
        _hasher = hasher,
        _inlineThreshold = inlineThreshold;

  final FileUploader _uploader;
  final Sha256Hasher _hasher;

  /// Bytes at or below this limit are inlined as `file_small`.
  final int _inlineThreshold;

  /// Builds the [PushClipPayload] for [bytes], choosing `file_small` vs
  /// `file_large` per the contract threshold.
  ///
  /// The `dedup_hash` is set to `sha256(bytes)` for both paths (content
  /// addressing, contract §4.3.1); pass [dedupHash] when the caller already
  /// hashed the same bytes so the digest is computed once (SHA-256 over a
  /// large file costs the calling isolate real time, and the upload body hash
  /// is the same value). [onUploadProgress] surfaces the large-path upload's
  /// cumulative (sent, total) byte counts when the uploader supports
  /// progress; it never fires for the inline path.
  Future<PushClipPayload> route({
    required String filename,
    required String mime,
    required List<int> bytes,
    required String sourceDevice,
    required String sourceApp,
    required int clientTs,
    void Function(int sent, int total)? onUploadProgress,
    String? dedupHash,
  }) async {
    final size = bytes.length;
    final digest = dedupHash ?? await _hasher.hashBytes(bytes);

    if (size <= _inlineThreshold) {
      return PushClipPayload(
        type: ClipType.fileSmall,
        body: ClipBody(
          filename: filename,
          mime: mime,
          size: size,
          dataB64: base64Encode(bytes),
        ),
        sourceDevice: sourceDevice,
        sourceApp: sourceApp,
        clientTs: clientTs,
        dedupHash: digest,
      );
    }

    // file_large: upload first to obtain the content-addressed storage_key.
    // The body hash is the same digest as the dedup hash (content addressing).
    final storageKey = await _uploader.upload(
      bytes: bytes,
      mime: mime,
      onProgress: onUploadProgress,
      bodySha256Hex: digest,
    );
    return PushClipPayload(
      type: ClipType.fileLarge,
      body: ClipBody(
        filename: filename,
        mime: mime,
        size: size,
        storageKey: storageKey,
      ),
      sourceDevice: sourceDevice,
      sourceApp: sourceApp,
      clientTs: clientTs,
      dedupHash: digest,
    );
  }
}
