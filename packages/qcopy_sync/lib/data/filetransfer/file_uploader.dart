// T-12 (T-F07): large-file upload via REST.
//
// `POST /api/files/upload` (contract §4.3.1) with raw bytes, signed via the
// X-QCopy-Sig header (RestSigner). Returns the content-addressed storage_key
// to be referenced by a subsequent PUSH_CLIP{file_large}. On 507 surfaces
// [QuotaExceededException] for the UI to toast (AC-T12-4).
//
// NOTE on HTTP verb: the protocol contract §4.3.1 — the designated cross-stack
// fact source — specifies `POST /api/files/upload`. The T-12 task brief said
// "PUT"; we follow the contract (POST) so integration with the Rust hub
// succeeds. See the legacy-issues note in the task report.

import '../../platform/keystore_interface.dart';
import '../auth/rest_signer.dart';
import '../sync/sha256_hasher.dart';
import 'file_http_transfer.dart';
import 'file_transfer_exceptions.dart';

/// Uploads a large file blob via the REST `/api/files/upload` endpoint and
/// returns the content-addressed `storage_key`.
///
/// Depends on:
/// - [FileHttpTransfer] (DIP): the raw HTTP layer (dio in production, fake in
///   tests). Never reaches into `dio` directly.
/// - [RestSigner] + [KeyStoreInterface]: per-request X-QCopy-Sig headers.
/// - [Sha256Hasher]: computes `body_sha256_hex` for the canonical string.
class FileUploader {
  FileUploader({
    required Uri baseRestUri,
    required RestSigner signer,
    required KeyStoreInterface keystore,
    required FileHttpTransfer http,
    Sha256Hasher hasher = const Sha256Hasher(),
    void Function(String message)? onLog,
  })  : _baseRestUri = baseRestUri,
        _signer = signer,
        _keystore = keystore,
        _http = http,
        _hasher = hasher,
        onLog = onLog;

  final Uri _baseRestUri;
  final RestSigner _signer;
  final KeyStoreInterface _keystore;
  final FileHttpTransfer _http;
  final Sha256Hasher _hasher;

  /// Optional pipeline logger (send-boundary trace). Null = silent.
  final void Function(String message)? onLog;

  void _log(String message) => onLog?.call(message);

  /// Uploads [bytes] and returns `storage_key` from the hub response.
  ///
  /// [mime] is forwarded as a hint header (`X-QCopy-Mime`); the hub ultimately
  /// sniffs magic bytes (contract §4.3.1). [onProgress] receives cumulative
  /// (sent, total) byte counts while the body streams, when the injected
  /// transfer supports progress. [bodySha256Hex] lets a caller that already
  /// hashed the same bytes reuse the digest — SHA-256 over a large file runs
  /// on the calling isolate, so a second pass is real UI time.
  ///
  /// Throws:
  /// - [QuotaExceededException] on 507 (AC-T12-4).
  /// - [FileHttpException] on other HTTP errors.
  Future<String> upload({
    required List<int> bytes,
    String? mime,
    void Function(int sent, int total)? onProgress,
    String? bodySha256Hex,
  }) async {
    // Contract §3.2: body_sha256_hex participates in the signed canonical str.
    final bodyHash = bodySha256Hex ?? await _hasher.hashBytes(bytes);

    _log('upload sign begin endpoint=$_baseRestUri bytes=${bytes.length}');
    final headers = await _signer.sign(
      method: 'POST',
      pathWithQuery: '/api/files/upload',
      bodySha256Hex: bodyHash,
      keystore: _keystore,
    );
    _log('upload sign done');
    // Contract §4.3.1: raw bytes body.
    headers['Content-Type'] = 'application/octet-stream';
    if (mime != null) {
      headers['X-QCopy-Mime'] = mime;
    }

    final endpoint = _baseRestUri.replace(path: '/api/files/upload');
    _log('upload http begin $endpoint');
    try {
      final response = await _http.upload(
        endpoint: endpoint,
        bytes: bytes,
        headers: headers,
        onSendProgress: onProgress,
      );
      _log('upload http done key=${response.storageKey}');
      return response.storageKey;
    } on Object catch (e) {
      _log('upload http failed: ${e.runtimeType}: $e');
      // AC-T12-4: normalize any 507 (whether thrown as the typed subclass by
      // DioFileHttpTransfer or as a plain FileHttpException by another impl)
      // to [QuotaExceededException] so the UI can branch on the type and toast.
      if (e is FileHttpException && e.statusCode == 507) {
        throw QuotaExceededException(e.reason);
      }
      rethrow;
    }
  }
}
