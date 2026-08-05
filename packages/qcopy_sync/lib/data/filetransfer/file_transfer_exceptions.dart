// T-12 (T-F07): file-transfer domain exceptions.
//
// Maps HTTP/WS error conditions from contract §5.2 to typed exceptions so the
// upper layers (UI / orchestrator) can react without parsing strings:
//   - 507 QUOTA_EXCEEDED -> [QuotaExceededException] (AC-T12-4: toast).
//   - 404 NOT_FOUND      -> [FileNotFoundException] (AC-T12-3: terminal,
//     non-retryable).
//   - sha256 mismatch    -> [FileIntegrityException] (AC-T12-2: verify fail).
//   - any other HTTP 4xx/5xx -> [FileHttpException] (code + reason).

/// Base type for all HTTP-layer file-transfer failures.
///
/// Carries the contract §5.1/§5.2 `{code, reason}` pair alongside the HTTP
/// status code, so callers can branch on either.
class FileHttpException implements Exception {
  const FileHttpException(this.statusCode, this.code, this.reason);

  /// HTTP status code (e.g. 401, 404, 507).
  final int statusCode;

  /// Contract §5.2 machine-readable code (e.g. `QUOTA_EXCEEDED`).
  final String code;

  /// Human-readable explanation (localizable).
  final String reason;

  @override
  String toString() =>
      'FileHttpException($statusCode, $code): $reason';
}

/// 507 QUOTA_EXCEEDED — blob quota exceeded (contract §5.2).
///
/// Surfaced for the upper layer to show a Toast / dialog (AC-T12-4). Only the
/// file_large upload path can trigger this.
class QuotaExceededException extends FileHttpException {
  const QuotaExceededException(String reason)
      : super(507, 'QUOTA_EXCEEDED', reason);
}

/// 404 NOT_FOUND — storage_key does not exist on the hub (contract §5.2).
///
/// Terminal and explicitly NON-retryable (AC-T12-3): the blob is gone, so
/// retrying will not help. Raised by both the WS path (ERROR{NOT_FOUND}) and
/// the REST fallback (HTTP 404).
class FileNotFoundException extends FileHttpException {
  const FileNotFoundException(String reason) : super(404, 'NOT_FOUND', reason);
}

/// sha256(downloaded) != storage_key after assembling a download.
///
/// Per contract §4.3.1 `storage_key = hex(sha256(raw body))`, so a mismatch
/// means the bytes were corrupted in transit or the wrong key was requested.
/// Treated as a hard failure (AC-T12-2).
class FileIntegrityException implements Exception {
  const FileIntegrityException({required this.expected, required this.actual});

  /// The expected sha256 hex (= the requested storage_key).
  final String expected;

  /// The computed sha256 hex of the assembled bytes.
  final String actual;

  @override
  String toString() =>
      'FileIntegrityException: expected sha256 $expected but got $actual';
}
