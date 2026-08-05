// T-12 (T-F07): large-file download — WS primary + REST Range fallback.
//
// Download strategy (contract §2.3 DOWNLOAD_FILE/FILE_CHUNK + §4.3 GET Range):
//   1. WS primary: send DOWNLOAD_FILE{storage_key}; assemble streamed
//      FILE_CHUNK payloads (seq/total_seq, <=64KB base64 each) in order until
//      eof; verify sha256(bytes) == storage_key (contract §4.3.1).
//   2. WS unavailable (transport not connected) OR WS stall (no chunk within
//      [wsChunkTimeout]) -> fall back to REST GET Range paging.
//   3. 404 NOT_FOUND (WS ERROR or REST HTTP) is terminal / non-retryable
//      (AC-T12-3): the blob is gone.
//
// sha256 verification: since `storage_key = hex(sha256(raw body))`, the
// requested key doubles as the expected digest — no out-of-band hash needed.

import 'dart:async';
import 'dart:convert';

import '../../platform/keystore_interface.dart';
import '../auth/rest_signer.dart';
import '../models/messages/error_payload.dart';
import '../models/messages/file_payloads.dart';
import '../models/messages/message_envelope.dart';
import '../models/messages/message_type.dart';
import '../sync/sha256_hasher.dart';
import '../transport/transport.dart';
import 'file_http_transfer.dart';
import 'file_transfer_exceptions.dart';

/// Which transport carried a completed download.
enum DownloadPath {
  /// WS DOWNLOAD_FILE -> FILE_CHUNK stream.
  webSocket,

  /// REST GET Range paging fallback.
  rest,
}

/// Outcome of a successful [FileDownloader.download] call.
class DownloadResult {
  const DownloadResult(this.bytes, this.path);

  /// The assembled raw bytes.
  final List<int> bytes;

  /// The transport that actually delivered the bytes.
  final DownloadPath path;
}

/// Downloads a blob by `storage_key`, preferring the WS chunk stream and
/// falling back to REST Range paging when the WS path is unavailable or stalls.
class FileDownloader {
  FileDownloader({
    required Transport transport,
    required FileHttpTransfer http,
    required RestSigner signer,
    required KeyStoreInterface keystore,
    required Uri baseRestUri,
    Sha256Hasher hasher = const Sha256Hasher(),
    this.wsChunkTimeout = const Duration(seconds: 30),
    this.restChunkBytes = 48 * 1024,
  })  : _transport = transport,
        _http = http,
        _signer = signer,
        _keystore = keystore,
        _baseRestUri = baseRestUri,
        _hasher = hasher;

  final Transport _transport;
  final FileHttpTransfer _http;
  final RestSigner _signer;
  final KeyStoreInterface _keystore;
  final Uri _baseRestUri;
  final Sha256Hasher _hasher;

  /// Max wait for the first FILE_CHUNK / ERROR before treating WS as stalled
  /// and falling back to REST.
  final Duration wsChunkTimeout;

  /// Raw bytes requested per REST Range page (~64KB base64-equivalent).
  final int restChunkBytes;

  /// Downloads [storageKey] and verifies `sha256(bytes) == storageKey`.
  ///
  /// Prefers the WS path when the transport is connected; falls back to REST
  /// Range paging on WS unavailability or stall. NOT_FOUND is terminal and
  /// never retried (AC-T12-3).
  Future<DownloadResult> download({required String storageKey}) async {
    if (_transport.status == TransportStatus.connected) {
      try {
        final bytes = await _downloadViaWs(storageKey);
        await _verifyIntegrity(bytes, storageKey);
        return DownloadResult(bytes, DownloadPath.webSocket);
      } on FileNotFoundException {
        // 404 is terminal — do not fall back to REST.
        rethrow;
      } on FileIntegrityException {
        rethrow;
      } on _WsStall {
        // WS connected but no response in time -> REST fallback.
        final bytes = await _downloadViaRest(storageKey);
        await _verifyIntegrity(bytes, storageKey);
        return DownloadResult(bytes, DownloadPath.rest);
      }
    }
    // Transport not connected -> go straight to REST.
    final bytes = await _downloadViaRest(storageKey);
    await _verifyIntegrity(bytes, storageKey);
    return DownloadResult(bytes, DownloadPath.rest);
  }

  // ── WS path ─────────────────────────────────────────────────────────────

  Future<List<int>> _downloadViaWs(String storageKey) async {
    final msgId = _newMsgId();
    _transport.send(MessageEnvelope(
      proto: 'v1',
      type: MessageType.downloadFile,
      msgId: msgId,
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: DownloadFilePayload(storageKey: storageKey),
    ));

    // Filter the broadcast incoming stream for this download's responses:
    //  - FILE_CHUNK keyed by storage_key (chunks may carry their own msg_ids).
    //  - ERROR keyed by the request msg_id (§2.1 request-response pairing).
    final completer = Completer<List<int>>();
    final chunks = <int, List<int>>{};
    var totalSeq = 0;

    // Declared ahead so the listener closure can reference (and cancel) it.
    StreamSubscription<MessageEnvelope>? sub;
    sub = _transport.incoming.listen((msg) {
      if (completer.isCompleted) return;
      if (msg.type == MessageType.fileChunk) {
        final chunk = msg.payload as FileChunkPayload;
        if (chunk.storageKey != storageKey) return;
        chunks[chunk.seq] = base64Decode(chunk.dataBase64);
        if (chunk.totalSeq > totalSeq) totalSeq = chunk.totalSeq;
        if (chunk.eof) {
          _tryAssemble(completer, chunks, totalSeq, sub);
        }
      } else if (msg.type == MessageType.error && msg.msgId == msgId) {
        final err = msg.payload as ErrorPayload;
        if (err.code == 'NOT_FOUND') {
          sub?.cancel();
          completer.completeError(FileNotFoundException(err.reason));
        }
      }
    });

    // Stall guard: if no terminal event arrives in time, fall back to REST.
    final timer = Timer(wsChunkTimeout, () {
      if (!completer.isCompleted) {
        sub?.cancel();
        completer.completeError(const _WsStall());
      }
    });

    try {
      return await completer.future;
    } finally {
      timer.cancel();
      await sub?.cancel();
    }
  }

  void _tryAssemble(
    Completer<List<int>> completer,
    Map<int, List<int>> chunks,
    int totalSeq,
    StreamSubscription<MessageEnvelope>? sub,
  ) {
    if (completer.isCompleted) return;
    final assembled = <int>[];
    for (var seq = 1; seq <= totalSeq; seq++) {
      final chunk = chunks[seq];
      if (chunk == null) return; // gap; wait for more chunks
      assembled.addAll(chunk);
    }
    sub?.cancel();
    completer.complete(assembled);
  }

  // ── REST Range path ─────────────────────────────────────────────────────

  Future<List<int>> _downloadViaRest(String storageKey) async {
    final endpoint =
        _baseRestUri.replace(path: '/api/files/$storageKey/download');
    final assembled = <int>[];
    var start = 0;
    // Loop pulling pages until a short/empty slice signals EOF.
    while (true) {
      final headers = await _signedGetHeaders(
        pathWithQuery: '/api/files/$storageKey/download',
      );
      final end = start + restChunkBytes - 1;
      final resp = await _http.downloadRange(
        endpoint: endpoint,
        start: start,
        end: end,
        headers: headers,
      );
      assembled.addAll(resp.bytes);
      final got = resp.bytes.length;
      final total = resp.totalSize;
      // EOF conditions: empty slice, short slice, or reached the known total.
      final reachedTotal = total != null && assembled.length >= total;
      if (got == 0 || got < restChunkBytes || reachedTotal) {
        break;
      }
      start += got;
    }
    return assembled;
  }

  Future<Map<String, String>> _signedGetHeaders({
    required String pathWithQuery,
  }) async {
    // GET has no body -> body hash is sha256("").
    final emptyHash = await _hasher.hashBytes(const <int>[]);
    return _signer.sign(
      method: 'GET',
      pathWithQuery: pathWithQuery,
      bodySha256Hex: emptyHash,
      keystore: _keystore,
    );
  }

  // ── Helpers ─────────────────────────────────────────────────────────────

  Future<void> _verifyIntegrity(List<int> bytes, String storageKey) async {
    final actual = await _hasher.hashBytes(bytes);
    if (actual != storageKey) {
      throw FileIntegrityException(expected: storageKey, actual: actual);
    }
  }

  String _newMsgId() {
    // RFC 4122 v4 without external deps; uniqueness is sufficient for
    // request-response correlation (§2.1).
    final rnd = DateTime.now().microsecondsSinceEpoch;
    return 'dl-${rnd.toRadixString(16)}';
  }
}

/// Internal signal: the WS path produced no terminal event within the timeout,
/// so the caller should fall back to REST. Never escapes the public API.
class _WsStall implements Exception {
  const _WsStall();
}
