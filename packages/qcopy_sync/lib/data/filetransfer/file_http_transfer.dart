// T-12 (T-F07): raw HTTP byte-transfer abstraction for the file-transfer
// REST paths (contract §4.3.1 upload + §4.3 download Range).
//
// This interface isolates [FileUploader] / [FileDownloader] from the concrete
// HTTP client (DIP). The production implementation ([DioFileHttpTransfer]) is
// backed by `dio`; tests inject a hand-rolled fake, keeping unit tests
// network-free and deterministic.

import 'file_transfer_exceptions.dart';

/// Parsed body of a successful `POST /api/files/upload` response.
/// Contract §4.3.1: `{storage_key, size, mime, refcount}`.
class FileUploadResponse {
  const FileUploadResponse({
    required this.storageKey,
    required this.size,
    this.mime,
    this.refcount,
  });

  /// `hex(sha256(raw body))` — the content-addressed key (contract §4.3.1).
  final String storageKey;

  /// Raw byte count of the stored blob.
  final int size;

  /// Server-guessed MIME (via magic bytes); nullable.
  final String? mime;

  /// Reference count after this upload.
  final int? refcount;
}

/// Body of a `GET /api/files/:key/download` Range response.
class RangeResponse {
  const RangeResponse(this.bytes, this.totalSize);

  /// The slice bytes for the requested `[start, end]` range.
  final List<int> bytes;

  /// Total blob size (from `Content-Range: bytes start-end/total`), or `null`
  /// if the server omitted it.
  final int? totalSize;
}

/// Raw HTTP byte operations for file upload/download.
///
/// Method-level split (ISP): upload and range-download are independent
/// operations so callers depend only on what they use. Both methods accept
/// pre-signed headers (built by [RestSigner]) so this interface stays free of
/// auth concerns (SRP).
abstract class FileHttpTransfer {
  /// `POST /api/files/upload` with raw [bytes] (contract §4.3.1).
  ///
  /// [headers] must include the four `X-QCopy-*` signing headers plus
  /// `Content-Type: application/octet-stream`. [onSendProgress], when given,
  /// receives cumulative (sent, total) byte counts while the body streams —
  /// implementations without progress support may ignore it.
  ///
  /// Throws:
  /// - [QuotaExceededException] on HTTP 507.
  /// - [FileNotFoundException] on HTTP 404.
  /// - [FileHttpException] on any other non-2xx status.
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
    void Function(int sent, int total)? onSendProgress,
  });

  /// `GET /api/files/:key/download` with a byte range (contract §4.3).
  ///
  /// [start] is inclusive; [end] is inclusive or `null` for "to EOF".
  /// Returns the slice and the total blob size when known.
  ///
  /// Throws [FileNotFoundException] on HTTP 404, [FileHttpException] on other
  /// non-2xx statuses.
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    required int? end,
    required Map<String, String> headers,
  });
}
