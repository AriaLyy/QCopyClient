// T-12 (T-F07): production [FileHttpTransfer] backed by `dio`.
//
// Implements the two REST byte operations from contract §4.3.1 (upload) and
// §4.3 (download Range), mapping HTTP non-2xx responses to typed
/// [FileHttpException]s. Pure Dart (no host-framework dependency).

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'file_http_transfer.dart';
import 'file_transfer_exceptions.dart';

/// `dio`-backed [FileHttpTransfer].
///
/// A single [Dio] instance is injected so callers can configure base options,
/// interceptors, and an `HttpClientAdapter` (used by tests for raw HTTP
/// mocking) at the composition root.
class DioFileHttpTransfer implements FileHttpTransfer {
  DioFileHttpTransfer(this._dio);

  final Dio _dio;

  @override
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
    void Function(int sent, int total)? onSendProgress,
  }) async {
    try {
      final response = await _dio.post<dynamic>(
        endpoint.toString(),
        // The body streams in chunks so dio's onSendProgress ticks per chunk
        // (a single-chunk stream would report 0% → 100% in one jump).
        // `sublistView` is a zero-COPY view — `sublist` would duplicate the
        // whole file on the calling isolate before the upload even starts.
        data: Stream<List<int>>.fromIterable(
          _chunkViews(bytes, _chunkBytes),
        ),
        options: Options(
          headers: <String, dynamic>{
            ...headers,
            // Streamed body -> dio will not re-encode it.
            'Content-Length': bytes.length,
          },
          responseType: ResponseType.json,
        ),
        onSendProgress: onSendProgress,
      );
      return _parseUpload(response);
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  /// Upload body chunk size (dio ticks progress once per chunk).
  static const int _chunkBytes = 1024 * 1024;

  /// Zero-copy slices of [bytes] — `Uint8List.sublistView` shares the buffer,
  /// where `sublist` would copy the entire file before the upload starts.
  static Iterable<List<int>> _chunkViews(
    List<int> bytes,
    int chunkBytes,
  ) sync* {
    final view = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    for (var offset = 0; offset < view.length; offset += chunkBytes) {
      yield Uint8List.sublistView(
        view,
        offset,
        math.min(offset + chunkBytes, view.length),
      );
    }
  }

  @override
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    required int? end,
    required Map<String, String> headers,
  }) async {
    final range = end == null ? 'bytes=$start-' : 'bytes=$start-$end';
    try {
      final response = await _dio.get<List<int>>(
        endpoint.toString(),
        options: Options(
          headers: <String, dynamic>{
            ...headers,
            'Range': range,
          },
          responseType: ResponseType.bytes,
        ),
      );
      final total = _parseContentRangeTotal(
        response.headers.value('content-range'),
      );
      final data = response.data ?? const <int>[];
      return RangeResponse(List<int>.from(data), total);
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  // ── Helpers ─────────────────────────────────────────────────────────────

  FileUploadResponse _parseUpload(Response<dynamic> response) {
    final body = response.data;
    if (body is Map<String, dynamic>) {
      return FileUploadResponse(
        storageKey: body['storage_key'] as String,
        size: (body['size'] as num).toInt(),
        mime: body['mime'] as String?,
        refcount: (body['refcount'] as num?)?.toInt(),
      );
    }
    // Some servers may return a JSON string; decode defensively.
    if (body is String) {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      return FileUploadResponse(
        storageKey: decoded['storage_key'] as String,
        size: (decoded['size'] as num).toInt(),
        mime: decoded['mime'] as String?,
        refcount: (decoded['refcount'] as num?)?.toInt(),
      );
    }
    throw FileHttpException(
      response.statusCode ?? 0,
      'SCHEMA_INVALID',
      'upload response missing storage_key',
    );
  }

  int? _parseContentRangeTotal(String? header) {
    if (header == null) return null;
    // Format: "bytes start-end/total"
    final slash = header.indexOf('/');
    if (slash == -1) return null;
    final totalStr = header.substring(slash + 1);
    return int.tryParse(totalStr);
  }

  FileHttpException _mapDioError(DioException e) {
    final status = e.response?.statusCode ?? 0;
    final body = e.response?.data;
    String code = 'UNKNOWN';
    String reason = e.message ?? 'HTTP $status';
    if (body is Map<String, dynamic>) {
      code = (body['code'] as String?) ?? code;
      reason = (body['reason'] as String?) ?? reason;
    } else if (body is String) {
      reason = body;
    }
    switch (status) {
      case 404:
        return FileNotFoundException(reason);
      case 507:
        return QuotaExceededException(reason);
      default:
        return FileHttpException(status, code, reason);
    }
  }
}
