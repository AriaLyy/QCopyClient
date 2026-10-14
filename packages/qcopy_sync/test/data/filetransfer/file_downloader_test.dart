// T-12 RED: contract tests for FileDownloader (AC-T12-2 streaming chunk
// assembly + sha256 verification; AC-T12-3 REST Range fallback + 404
// non-retryable).
//
// Seams under test:
// - `FileDownloader.download` against a fake [Transport] (WS path) and a fake
//   [FileHttpTransfer] (REST fallback). Signing is captured via a
//   [CapturingKeyStore].
//
// The storage_key doubles as the expected sha256 of the raw content
// (contract §4.3.1: `storage_key = hex(sha256(raw body))`), so the downloader
// verifies `sha256(bytes) == storageKey` after assembly.
//
// Covers mandatory categories: normal path (WS chunk stream), input/business
// exception (sha256 mismatch / NOT_FOUND), network exception (WS stall → REST
// fallback), boundary (single chunk / eof / empty file).
import 'dart:async';
import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  const baseUri = 'https://hub.example.com:8443';

  group('FileDownloader', () {
    late CapturingKeyStore keystore;
    late RestSigner signer;
    late FakeTransport transport;
    late FakeFileHttp http;
    late FileDownloader downloader;

    setUp(() {
      keystore = CapturingKeyStore('dGVlcw==');
      signer = RestSigner(deviceId: 'device-007');
      transport = FakeTransport();
      http = FakeFileHttp();
      downloader = FileDownloader(
        transport: transport,
        http: http,
        signer: signer,
        keystore: keystore,
        baseRestUri: Uri.parse(baseUri),
        hasher: const Sha256Hasher(),
        // Keep tests fast.
        wsChunkTimeout: const Duration(milliseconds: 150),
        restChunkBytes: 16, // small so we exercise multi-range paging.
      );
    });

    // ── AC-T12-2: WS chunk assembly + sha256 verification ────────────────

    test('AC-T12-2: assembles FILE_CHUNK stream in seq order and verifies sha256',
        () async {
      // 100 bytes -> two ~48KB-or-smaller chunks. Use small content for speed.
      final content = List<int>.generate(100, (i) => i);
      final storageKey = await Sha256Hasher().hashBytes(content);

      final responseFuture = downloader.download(storageKey: storageKey);

      // Let the downloader send DOWNLOAD_FILE.
      await pumpEventQueue();
      expect(transport.sent, hasLength(1));
      expect(transport.sent.first.type, MessageType.downloadFile);
      final reqMsgId = transport.sent.first.msgId;
      final dlPayload = transport.sent.first.payload as DownloadFilePayload;
      expect(dlPayload.storageKey, storageKey);

      // Server streams two chunks (seq 1 and 2, total_seq 2).
      transport.inject(_chunkEnvelope(
        msgId: reqMsgId,
        storageKey: storageKey,
        seq: 1,
        totalSeq: 2,
        data: content.sublist(0, 50),
        eof: false,
      ));
      transport.inject(_chunkEnvelope(
        msgId: reqMsgId,
        storageKey: storageKey,
        seq: 2,
        totalSeq: 2,
        data: content.sublist(50),
        eof: true,
      ));

      final result = await responseFuture;
      expect(result.path, DownloadPath.webSocket);
      expect(result.bytes, content);
    });

    test('AC-T12-2: single-chunk file with eof=true assembles correctly',
        () async {
      final content = List<int>.filled(10, 0x21);
      final storageKey = await Sha256Hasher().hashBytes(content);

      final responseFuture = downloader.download(storageKey: storageKey);
      await pumpEventQueue();
      final reqMsgId = transport.sent.first.msgId;

      transport.inject(_chunkEnvelope(
        msgId: reqMsgId,
        storageKey: storageKey,
        seq: 1,
        totalSeq: 1,
        data: content,
        eof: true,
      ));

      final result = await responseFuture;
      expect(result.bytes, content);
      expect(result.path, DownloadPath.webSocket);
    });

    test('AC-T12-2: empty file (eof immediately, empty data) verifies ok',
        () async {
      const content = <int>[];
      final storageKey = await Sha256Hasher().hashBytes(content);

      final responseFuture = downloader.download(storageKey: storageKey);
      await pumpEventQueue();
      final reqMsgId = transport.sent.first.msgId;

      transport.inject(_chunkEnvelope(
        msgId: reqMsgId,
        storageKey: storageKey,
        seq: 1,
        totalSeq: 1,
        data: const [],
        eof: true,
      ));

      final result = await responseFuture;
      expect(result.bytes, isEmpty);
    });

    test('AC-T12-2: sha256 mismatch throws FileIntegrityException',
        () async {
      // Claim the storage_key is "wrong" while the assembled bytes hash to
      // something else entirely.
      final storageKey = '0' * 64;
      final content = List<int>.filled(20, 0xAB);

      final responseFuture = downloader.download(storageKey: storageKey);
      await pumpEventQueue();
      final reqMsgId = transport.sent.first.msgId;

      transport.inject(_chunkEnvelope(
        msgId: reqMsgId,
        storageKey: storageKey,
        seq: 1,
        totalSeq: 1,
        data: content,
        eof: true,
      ));

      await expectLater(responseFuture, throwsA(isA<FileIntegrityException>()));
    });

    test('AC-T12-2: each chunk data_base64 stays within 64KB base64 ceiling',
        () async {
      // Build content that forces multiple max-size chunks.
      final content = List<int>.filled(100_000, 0x07);
      final storageKey = await Sha256Hasher().hashBytes(content);
      const rawChunkSize = 48 * 1024; // 48KB raw -> ~64KB base64

      final responseFuture = downloader.download(storageKey: storageKey);
      await pumpEventQueue();
      final reqMsgId = transport.sent.first.msgId;

      // Server-side chunking honoring the 64KB base64 ceiling.
      final totalSeq = (content.length / rawChunkSize).ceil();
      for (var seq = 1; seq <= totalSeq; seq++) {
        final start = (seq - 1) * rawChunkSize;
        final end = seq == totalSeq ? content.length : start + rawChunkSize;
        final data = content.sublist(start, end);
        // Assert the test-data itself honors the contract ceiling.
        final b64 = base64Encode(data);
        expect(b64.length, lessThanOrEqualTo(64 * 1024));
        transport.inject(_chunkEnvelope(
          msgId: reqMsgId,
          storageKey: storageKey,
          seq: seq,
          totalSeq: totalSeq,
          data: data,
          eof: seq == totalSeq,
        ));
      }

      final result = await responseFuture;
      expect(result.bytes, content);
    });

    // ── AC-T12-3: WS unavailable -> REST Range fallback ──────────────────

    test('AC-T12-3: WS not connected falls back to REST Range download',
        () async {
      transport.setStatus(TransportStatus.idle);

      final content = List<int>.generate(40, (i) => i + 1);
      final storageKey = await Sha256Hasher().hashBytes(content);
      http.fullContent = content;

      final result = await downloader.download(storageKey: storageKey);

      expect(result.path, DownloadPath.rest);
      expect(result.bytes, content);
      // No DOWNLOAD_FILE was sent.
      expect(transport.sent, isEmpty);
      // REST range calls were made with a signed GET to the download path.
      expect(http.rangeCalls, greaterThan(0));
      expect(http.lastRangeEndpoint,
          Uri.parse('$baseUri/api/files/$storageKey/download'));
    });

    test('AC-T12-3: WS stall times out and falls back to REST Range',
        () async {
      // Connected but the server never sends chunks.
      transport.setStatus(TransportStatus.connected);
      final content = List<int>.filled(30, 0xCC);
      final storageKey = await Sha256Hasher().hashBytes(content);
      http.fullContent = content;

      final result = await downloader.download(storageKey: storageKey);

      expect(result.path, DownloadPath.rest);
      expect(result.bytes, content);
      // DOWNLOAD_FILE was attempted but no answer arrived.
      expect(transport.sent, hasLength(1));
    });

    test('AC-T12-3: REST 404 NOT_FOUND is terminal (non-retryable)',
        () async {
      transport.setStatus(TransportStatus.idle);
      http.rangeException =
          const FileNotFoundException('storage_key not found');

      await expectLater(
        downloader.download(storageKey: 'aaaa'),
        throwsA(isA<FileNotFoundException>()),
      );
      // Only one range call — it did not retry after the 404.
      expect(http.rangeCalls, 1);
    });

    test('AC-T12-3: WS ERROR NOT_FOUND surfaces as FileNotFoundException',
        () async {
      final responseFuture = downloader.download(storageKey: 'missing-key');
      await pumpEventQueue();
      final reqMsgId = transport.sent.first.msgId;

      transport.inject(MessageEnvelope(
        proto: 'v1',
        type: MessageType.error,
        msgId: reqMsgId,
        ts: 1690000000010,
        payload: const ErrorPayload(
          code: 'NOT_FOUND',
          reason: 'storage_key not found',
          fatal: false,
        ),
      ));

      await expectLater(
        responseFuture,
        throwsA(isA<FileNotFoundException>()),
      );
    });

    test('REST fallback signs GET with sha256("") for empty body', () async {
      transport.setStatus(TransportStatus.idle);
      final content = List<int>.filled(5, 0x01);
      final storageKey = await Sha256Hasher().hashBytes(content);
      http.fullContent = content;

      await downloader.download(storageKey: storageKey);

      final emptyHash = await Sha256Hasher().hashBytes(const []);
      final signedCanonical = utf8.decode(keystore.capturedChallenge!);
      // Canonical string starts with GET and the download path.
      expect(signedCanonical.startsWith('GET\n/api/files/$storageKey/download\n'),
          isTrue);
      expect(signedCanonical.endsWith('\n$emptyHash'), isTrue);
    });
  });
}

/// Constructs a FILE_CHUNK envelope.
MessageEnvelope _chunkEnvelope({
  required String msgId,
  required String storageKey,
  required int seq,
  required int totalSeq,
  required List<int> data,
  required bool eof,
}) {
  return MessageEnvelope(
    proto: 'v1',
    type: MessageType.fileChunk,
    msgId: msgId,
    ts: 1690000000000 + seq,
    payload: FileChunkPayload(
      storageKey: storageKey,
      seq: seq,
      totalSeq: totalSeq,
      dataBase64: base64Encode(data),
      eof: eof,
    ),
  );
}

/// Fake [Transport] with controllable status and an injectable broadcast
/// incoming stream.
class FakeTransport implements Transport {
  final StreamController<MessageEnvelope> _controller =
      StreamController<MessageEnvelope>.broadcast();
  final List<MessageEnvelope> sent = <MessageEnvelope>[];
  TransportStatus _status = TransportStatus.connected;

  void setStatus(TransportStatus status) => _status = status;

  void inject(MessageEnvelope msg) => _controller.add(msg);

  @override
  TransportStatus get status => _status;

  @override
  Stream<MessageEnvelope> get incoming => _controller.stream;

  @override
  void send(MessageEnvelope msg) => sent.add(msg);

  @override
  Future<void> connect(Uri uri) async {}

  @override
  Future<void> close() async => _controller.close();
}

/// Capturing fake keystore for signing inspection.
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

/// Fake [FileHttpTransfer] that serves slices of [fullContent] for range
/// requests, or throws a stashed exception.
class FakeFileHttp implements FileHttpTransfer {
  List<int> fullContent = const <int>[];
  Object? rangeException;
  Object? uploadException;

  int rangeCalls = 0;
  Uri? lastRangeEndpoint;

  @override
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    required int? end,
    required Map<String, String> headers,
  }) async {
    rangeCalls++;
    lastRangeEndpoint = endpoint;
    final e = rangeException;
    if (e != null) throw e;
    final sliceEnd = (end != null ? end + 1 : fullContent.length);
    final slice = fullContent.sublist(
      start.clamp(0, fullContent.length),
      sliceEnd.clamp(0, fullContent.length),
    );
    return RangeResponse(List<int>.from(slice), fullContent.length);
  }

  @override
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
    void Function(int sent, int total)? onSendProgress,
  }) async {
    final e = uploadException;
    if (e != null) throw e;
    return const FileUploadResponse(storageKey: 'k', size: 0);
  }
}
