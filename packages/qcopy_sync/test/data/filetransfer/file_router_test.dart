// T-12 RED: contract tests for FileRouter (AC-T12-1).
//
// Seam under test: the public `FileRouter.route` contract. The [FileUploader]
// dependency is mocked with a capturing fake so the router's shunt decision
// (inline vs upload) is observed independently of the real uploader.
//
// Covers:
// - AC-T12-1: <=512KB inline data_b64 (file_small); >512KB upload first then
//   file_large with storage_key. Boundary cases at exactly 512KB (524288) and
//   512KB+1 (524289).
// - dedup_hash is the sha256 of the raw bytes (content addressing, contract
//   §4.3.1) for both paths.
import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  const threshold = 512 * 1024; // 524288

  group('FileRouter AC-T12-1 inline threshold', () {
    late FakeUploader uploader;
    late FileRouter router;

    setUp(() {
      uploader = FakeUploader();
      router = FileRouter(
        uploader: uploader,
        hasher: const Sha256Hasher(),
        inlineThreshold: threshold,
      );
    });

    test('file exactly at 512KB boundary is inlined as file_small', () async {
      final bytes = List<int>.filled(threshold, 0x41); // 524288 bytes
      final payload = await router.route(
        filename: 'edge.bin',
        mime: 'application/octet-stream',
        bytes: bytes,
        sourceDevice: 'dev-1',
        sourceApp: 'test.app',
        clientTs: 1690000000000,
      );

      expect(payload.type, ClipType.fileSmall);
      expect(payload.body.dataB64, isNotNull);
      expect(payload.body.storageKey, isNull);
      expect(payload.body.size, threshold);
      expect(payload.body.filename, 'edge.bin');
      expect(payload.body.mime, 'application/octet-stream');
      // Inline data round-trips to the same bytes.
      expect(base64Decode(payload.body.dataB64!), bytes);
      // Uploader must NOT be called for the inline path.
      expect(uploader.uploadCalls, 0);
    });

    test('file one byte over 512KB goes through the upload path', () async {
      uploader.nextStorageKey = 'deadbeef';
      final bytes = List<int>.filled(threshold + 1, 0x42); // 524289 bytes
      final payload = await router.route(
        filename: 'over.bin',
        mime: 'application/pdf',
        bytes: bytes,
        sourceDevice: 'dev-1',
        sourceApp: 'test.app',
        clientTs: 1690000000001,
      );

      expect(payload.type, ClipType.fileLarge);
      expect(payload.body.storageKey, 'deadbeef');
      expect(payload.body.dataB64, isNull);
      expect(payload.body.size, threshold + 1);
      // Uploader was called exactly once with the raw bytes.
      expect(uploader.uploadCalls, 1);
      expect(uploader.lastBytes, bytes);
      expect(uploader.lastMime, 'application/pdf');
    });

    test('empty file is inlined as file_small with empty data_b64', () async {
      final payload = await router.route(
        filename: 'empty.txt',
        mime: 'text/plain',
        bytes: const [],
        sourceDevice: 'dev-1',
        sourceApp: 'test.app',
        clientTs: 1690000000002,
      );
      expect(payload.type, ClipType.fileSmall);
      expect(payload.body.dataB64, '');
      expect(payload.body.size, 0);
      expect(uploader.uploadCalls, 0);
    });

    test('dedup_hash equals sha256 of raw bytes for inline path', () async {
      final bytes = List<int>.generate(100, (i) => i);
      final expectedHash = await Sha256Hasher().hashBytes(bytes);
      final payload = await router.route(
        filename: 'x.dat',
        mime: 'application/octet-stream',
        bytes: bytes,
        sourceDevice: 'dev-1',
        sourceApp: 'test.app',
        clientTs: 1690000000003,
      );
      expect(payload.dedupHash, expectedHash);
    });

    test('dedup_hash equals sha256 of raw bytes for upload path', () async {
      uploader.nextStorageKey = 'cafebabe';
      final bytes = List<int>.filled(threshold + 10, 0x07);
      final expectedHash = await Sha256Hasher().hashBytes(bytes);
      final payload = await router.route(
        filename: 'big.dat',
        mime: 'application/octet-stream',
        bytes: bytes,
        sourceDevice: 'dev-1',
        sourceApp: 'test.app',
        clientTs: 1690000000004,
      );
      expect(payload.dedupHash, expectedHash);
    });

    test('a caller-supplied digest is reused, never recomputed', () async {
      // SHA-256 over a large file runs on the calling isolate; hashing it
      // once (dedup hash == upload body hash) is real UI time saved.
      uploader.nextStorageKey = 'cafebabe';
      final bytes = List<int>.filled(threshold + 10, 0x07);

      final payload = await router.route(
        filename: 'big.dat',
        mime: 'application/octet-stream',
        bytes: bytes,
        sourceDevice: 'dev-1',
        sourceApp: 'test.app',
        clientTs: 1690000000005,
        dedupHash: 'precomputed-digest',
      );

      expect(payload.dedupHash, 'precomputed-digest');
      expect(uploader.lastBodySha256Hex, 'precomputed-digest');
    });

    test('source_device / source_app / client_ts are propagated verbatim',
        () async {
      final payload = await router.route(
        filename: 'a.bin',
        mime: 'application/octet-stream',
        bytes: List<int>.filled(10, 0),
        sourceDevice: 'device-x',
        sourceApp: 'proc-y',
        clientTs: 1234567890,
      );
      expect(payload.sourceDevice, 'device-x');
      expect(payload.sourceApp, 'proc-y');
      expect(payload.clientTs, 1234567890);
    });

    test('upload path propagates QuotaExceededException from the uploader',
        () async {
      uploader.exception = QuotaExceededException('blob quota exceeded');
      final bytes = List<int>.filled(threshold + 1, 0x09);
      await expectLater(
        router.route(
          filename: 'big.bin',
          mime: 'application/octet-stream',
          bytes: bytes,
          sourceDevice: 'dev-1',
          sourceApp: 'test.app',
          clientTs: 1690000000005,
        ),
        throwsA(isA<QuotaExceededException>()),
      );
    });
  });
}

/// Minimal fake [FileUploader] that records calls and returns a configurable
/// storage_key or rethrows a stashed exception.
class FakeUploader implements FileUploader {
  int uploadCalls = 0;
  List<int>? lastBytes;
  String? lastMime;
  String? lastBodySha256Hex;
  String nextStorageKey = 'fakekey';
  Object? exception;

  @override
  void Function(String message)? onLog;

  @override
  Future<String> upload({
    required List<int> bytes,
    String? mime,
    void Function(int sent, int total)? onProgress,
    String? bodySha256Hex,
  }) async {
    uploadCalls++;
    lastBytes = List<int>.from(bytes);
    lastMime = mime;
    lastBodySha256Hex = bodySha256Hex;
    final e = exception;
    if (e != null) {
      throw e;
    }
    return nextStorageKey;
  }
}
