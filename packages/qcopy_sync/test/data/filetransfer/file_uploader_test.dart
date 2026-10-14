// T-12 RED: contract tests for FileUploader (AC-T12-1 upload path,
// AC-T12-4 quota exceeded).
//
// Seam under test: the public `FileUploader.upload` contract. The HTTP layer
// is mocked via a hand-rolled [FakeFileHttp] implementing [FileHttpTransfer],
// and signing is captured via a [CapturingKeyStore] (reused from the T-07
// pattern). This lets us assert the endpoint, method, signed canonical string,
// and response parsing independently of real network IO.
//
// Covers:
// - AC-T12-1: upload returns the storage_key from the 200 response body.
// - AC-T12-4: HTTP 507 surfaces as [QuotaExceededException] for the upper
//   layer to toast.
// - Signing: POST /api/files/upload, body_sha256_hex = sha256(raw bytes),
//   Content-Type application/octet-stream.
// - Error boundary: network/other HTTP errors propagate as
//   [FileHttpException] without being swallowed.
import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  const baseUri = 'https://hub.example.com:8443';

  group('FileUploader', () {
    late CapturingKeyStore keystore;
    late RestSigner signer;
    late FakeFileHttp http;
    late FileUploader uploader;

    setUp(() {
      keystore = CapturingKeyStore('dGVlcw==');
      signer = RestSigner(deviceId: 'device-007');
      http = FakeFileHttp();
      uploader = FileUploader(
        baseRestUri: Uri.parse(baseUri),
        signer: signer,
        keystore: keystore,
        http: http,
        hasher: const Sha256Hasher(),
      );
    });

    test('AC-T12-1: returns storage_key from the 200 upload response',
        () async {
      final bytes = List<int>.filled(600 * 1024, 0x11);
      http.nextUploadResponse =
          FileUploadResponse(storageKey: 'abc123', size: bytes.length);

      final key = await uploader.upload(bytes: bytes, mime: 'image/png');

      expect(key, 'abc123');
    });

    test('upload progress is forwarded to the HTTP layer', () async {
      final bytes = List<int>.filled(600 * 1024, 0x22);
      http.onUpload = (report) {
        report(256 * 1024, bytes.length);
        report(bytes.length, bytes.length);
      };
      final ticks = <double>[];

      await uploader.upload(
        bytes: bytes,
        onProgress: (sent, total) => ticks.add(sent / total),
      );

      expect(http.lastOnSendProgress, isNotNull);
      expect(ticks, [256 * 1024 / bytes.length, 1.0]);
    });

    test('upload without onProgress leaves the HTTP callback unset', () async {
      await uploader.upload(bytes: const [1, 2, 3]);

      expect(http.lastOnSendProgress, isNull);
    });

    test('signs a POST request to /api/files/upload with sha256(body)', () async {
      final bytes = List<int>.generate(256, (i) => i % 256);
      http.nextUploadResponse = const FileUploadResponse(
        storageKey: 'k',
        size: 256,
      );

      await uploader.upload(bytes: bytes, mime: 'application/pdf');

      // Exactly one upload HTTP call.
      expect(http.uploadCalls, 1);
      final captured = http.lastUpload!;
      expect(captured.endpoint, Uri.parse('$baseUri/api/files/upload'));

      // Content-Type is raw octet-stream (contract §4.3.1).
      expect(captured.headers['Content-Type'], 'application/octet-stream');

      // The four QCopy REST signing headers are present.
      expect(captured.headers.containsKey('X-QCopy-Sig'), isTrue);
      expect(captured.headers['X-QCopy-Device'], 'device-007');

      // The signed canonical string follows the hub's BR-P07 form
      // (hub/crates/api/src/auth_rest/canonical.rs):
      // METHOD\nPATH\nSORTED_QUERY\nTS\nNONCE\nBODY_SHA256 — an empty query
      // still emits its line.
      final bodySha = await Sha256Hasher().hashBytes(bytes);
      final ts = captured.headers['X-QCopy-Ts']!;
      final nonce = captured.headers['X-QCopy-Nonce']!;
      final signedCanonical = utf8.decode(keystore.capturedChallenge!);
      expect(
        signedCanonical,
        'POST\n/api/files/upload\n\n$ts\n$nonce\n$bodySha',
      );

      // Raw bytes sent verbatim (no base64 wrapping at the REST layer).
      expect(captured.bytes, bytes);
    });

    test('AC-T12-4: HTTP 507 surfaces as QuotaExceededException', () async {
      http.uploadException =
          const FileHttpException(507, 'QUOTA_EXCEEDED', 'blob quota exceeded');

      await expectLater(
        uploader.upload(bytes: List<int>.filled(1, 0), mime: null),
        throwsA(isA<QuotaExceededException>()),
      );
    });

    test('AC-T12-4: QuotaExceededException preserves the reason text',
        () async {
      http.uploadException = const FileHttpException(
        507,
        'QUOTA_EXCEEDED',
        'blob quota exceeded',
      );
      try {
        await uploader.upload(bytes: [0], mime: null);
        fail('expected QuotaExceededException');
      } on QuotaExceededException catch (e) {
        expect(e.reason, 'blob quota exceeded');
        expect(e.code, 'QUOTA_EXCEEDED');
        expect(e.statusCode, 507);
      }
    });

    test('non-507 HTTP error propagates as FileHttpException untouched',
        () async {
      http.uploadException =
          const FileHttpException(401, 'SIG_INVALID', 'bad signature');
      await expectLater(
        uploader.upload(bytes: [0], mime: null),
        throwsA(
          isA<FileHttpException>().having((e) => e.statusCode, 'status', 401),
        ),
      );
    });

    test('network-layer error propagates without being wrapped', () async {
      http.uploadException = _NetError('connection reset');
      await expectLater(
        uploader.upload(bytes: [0], mime: null),
        throwsA(isA<_NetError>()),
      );
    });

    test('mime hint is forwarded to the HTTP layer as a header', () async {
      http.nextUploadResponse =
          const FileUploadResponse(storageKey: 'k', size: 1);
      await uploader.upload(bytes: [0], mime: 'video/mp4');
      // The uploader may pass the client mime as a hint header; the server
      // ultimately sniffs magic bytes (contract §4.3.1). We only assert it
      // is forwarded, not the exact header name.
      expect(http.lastUpload!.headers, contains('X-QCopy-Mime'));
      expect(http.lastUpload!.headers['X-QCopy-Mime'], 'video/mp4');
    });

    test('empty bytes upload is still signed with sha256("") and sent',
        () async {
      http.nextUploadResponse =
          const FileUploadResponse(storageKey: 'emptykey', size: 0);
      final key = await uploader.upload(bytes: const [], mime: null);
      expect(key, 'emptykey');
      final bodySha = await Sha256Hasher().hashBytes(const []);
      final signedCanonical = utf8.decode(keystore.capturedChallenge!);
      expect(signedCanonical.endsWith('\n$bodySha'), isTrue);
    });
  });
}

/// Capturing fake [KeyStoreInterface] for signing inspection.
class CapturingKeyStore implements KeyStoreInterface {
  List<int>? capturedChallenge;
  final String _signature;
  CapturingKeyStore(this._signature);

  @override
  Future<String> sign(List<int> challenge) async {
    capturedChallenge = List<int>.from(challenge);
    return _signature;
  }

  @override
  Future<String> generateKeyPair() async =>
      throw UnimplementedError('not used');
  @override
  Future<String?> getPublicKey() async => throw UnimplementedError('not used');
}

/// Fake [FileHttpTransfer] that records upload/download calls and returns
/// canned responses or stashed exceptions.
class FakeFileHttp implements FileHttpTransfer {
  int uploadCalls = 0;
  _UploadCapture? lastUpload;
  FileUploadResponse nextUploadResponse =
      const FileUploadResponse(storageKey: 'default', size: 0);
  Object? uploadException;

  /// The progress callback the uploader handed over, if any.
  void Function(int sent, int total)? lastOnSendProgress;

  /// When set, invoked with the upload's progress callback before the canned
  /// response resolves (simulates dio ticking per chunk).
  void Function(void Function(int sent, int total) report)? onUpload;

  @override
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
    void Function(int sent, int total)? onSendProgress,
  }) async {
    uploadCalls++;
    lastUpload = _UploadCapture(endpoint, bytes, Map.of(headers));
    lastOnSendProgress = onSendProgress;
    onUpload?.call(onSendProgress ?? (_, __) {});
    final e = uploadException;
    if (e != null) throw e;
    return nextUploadResponse;
  }

  @override
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    required int? end,
    required Map<String, String> headers,
  }) async {
    throw UnimplementedError('not used in uploader tests');
  }
}

class _UploadCapture {
  final Uri endpoint;
  final List<int> bytes;
  final Map<String, String> headers;
  _UploadCapture(this.endpoint, this.bytes, this.headers);
}

/// Stand-in for a low-level IO error (e.g. dio network failure).
class _NetError implements Exception {
  final String message;
  _NetError(this.message);
  @override
  String toString() => '_NetError: $message';
}
