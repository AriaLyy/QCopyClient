// T-35 shared test doubles for the real lazy-download service (task rule:
// ALL transfer goes through fakes — no real WS/REST in unit tests).
//
// Provides:
// * [FakeDownloadHttp] — scriptable [FileHttpTransfer] recording every Range
//   call (endpoint + start + end + signed headers) for the AC-T35-5 Range
//   assertions.
// * [FakeDownloadTransport] — controllable-status [Transport] that can answer
//   DOWNLOAD_FILE with FILE_CHUNK envelopes (kernel FileDownloader WS path).
// * [FakeSignKeyStore] — keystore stub for RestSigner.
// * [DownloadHarness] — service + cache store + deps wiring + a states log.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_app/platform/mobile/kernel_mobile_download_service.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// One recorded `GET /api/files/:key/download` Range request.
class RangeCall {
  const RangeCall(this.endpoint, this.start, this.end, this.headers);

  final Uri endpoint;
  final int start;
  final int? end;
  final Map<String, String> headers;

  /// The storage key the call targeted (from the endpoint path).
  String get key => endpoint.pathSegments.length >= 3
      ? endpoint.pathSegments[endpoint.pathSegments.length - 2]
      : '';
}

/// Scriptable [FileHttpTransfer].
///
/// Default behavior serves byte slices of [content] (with `totalSize`);
/// setting [handler] overrides per-call behavior (errors, gating).
typedef RangeHandler = Future<RangeResponse> Function(
  Uri endpoint,
  int start,
  int? end,
);

class FakeDownloadHttp implements FileHttpTransfer {
  FakeDownloadHttp({this.content = const <int>[]});

  /// Full blob served by the default handler.
  List<int> content;

  /// Every Range request, in order.
  final List<RangeCall> calls = [];

  /// Optional per-call override (errors / gates). Null → serve [content].
  RangeHandler? handler;

  /// Range calls whose endpoint targeted [key].
  List<RangeCall> callsFor(String key) =>
      calls.where((c) => c.key == key).toList(growable: false);

  @override
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    required int? end,
    required Map<String, String> headers,
  }) async {
    calls.add(RangeCall(endpoint, start, end, headers));
    final override = handler;
    if (override != null) {
      return await override(endpoint, start, end);
    }
    final from = start < 0 ? 0 : start;
    final to = (end == null ? content.length : end + 1)
        .clamp(from, content.length);
    return RangeResponse(
      content.sublist(from, to),
      content.isEmpty ? 0 : content.length,
    );
  }

  @override
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
    void Function(int sent, int total)? onSendProgress,
  }) =>
      throw UnimplementedError('upload is not part of the download path');
}

/// [Transport] fake with a controllable status and optional auto-answer of
/// DOWNLOAD_FILE envelopes (kernel FileDownloader WS path).
class FakeDownloadTransport implements Transport {
  final StreamController<MessageEnvelope> _controller =
      StreamController<MessageEnvelope>.broadcast();
  final List<MessageEnvelope> sent = <MessageEnvelope>[];
  TransportStatus _status;

  /// Serves a WS download of [content] for any requested key when non-null
  /// (chunk count = [wsChunks]).
  List<int>? wsContent;
  int wsChunks = 2;

  FakeDownloadTransport({TransportStatus status = TransportStatus.closed})
      : _status = status;

  void setStatus(TransportStatus status) => _status = status;

  void inject(MessageEnvelope msg) => _controller.add(msg);

  @override
  TransportStatus get status => _status;

  @override
  Stream<MessageEnvelope> get incoming => _controller.stream;

  @override
  void send(MessageEnvelope msg) {
    sent.add(msg);
    if (msg.type == MessageType.downloadFile && wsContent != null) {
      final key = (msg.payload as DownloadFilePayload).storageKey;
      scheduleMicrotask(() => _answerChunks(msg.msgId, key));
    }
  }

  void _answerChunks(String msgId, String key) {
    final content = wsContent!;
    final per = (content.length / wsChunks).ceil();
    var seq = 1;
    for (var offset = 0; offset < content.length; offset += per) {
      final slice = content.sublist(
        offset,
        (offset + per).clamp(0, content.length),
      );
      inject(MessageEnvelope(
        proto: 'v1',
        type: MessageType.fileChunk,
        msgId: msgId,
        ts: DateTime.now().millisecondsSinceEpoch,
        payload: FileChunkPayload(
          storageKey: key,
          seq: seq++,
          totalSeq: (content.length / per).ceil(),
          dataBase64: base64Encode(slice),
          eof: offset + per >= content.length,
        ),
      ));
    }
  }

  @override
  Future<void> connect(Uri uri) async {}

  @override
  Future<void> close() async => _controller.close();
}

/// Keystore stub: signs everything with a fixed value (RestSigner only needs
/// a signature back; content is opaque to these tests).
class FakeSignKeyStore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => 'dGVzdC1zaWduYXR1cmU=';

  @override
  Future<String> generateKeyPair() async =>
      throw UnimplementedError('not used');

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError('not used');
}

/// Wires the real service against fakes and records every state emission.
class DownloadHarness {
  DownloadHarness._(
    this.baseDir,
    this.http,
    this.transport,
    this.cache,
    this.service,
    this.states,
    this._sub,
  );

  final Directory baseDir;
  final FakeDownloadHttp http;
  final FakeDownloadTransport transport;
  final DownloadCacheStore cache;
  final KernelMobileDownloadService service;
  final List<DownloadState> states;
  final StreamSubscription<DownloadState> _sub;

  /// Builds a harness: temp cache dir, fake deps, real service + state log.
  static Future<DownloadHarness> pump({
    List<int> content = const <int>[],
    TransportStatus transportStatus = TransportStatus.closed,
    int maxConcurrent = 2,
    int restChunkBytes = 48 * 1024,
  }) async {
    final baseDir = await Directory.systemTemp.createTemp('qcopy_dl_svc_test');
    final http = FakeDownloadHttp(content: content);
    final transport = FakeDownloadTransport(status: transportStatus);
    final deps = MobileDownloadDeps(
      transport: transport,
      http: http,
      signer: RestSigner(deviceId: 'device-1'),
      keystore: FakeSignKeyStore(),
      baseRestUri: Uri.parse('https://hub.test:8443'),
    );
    final cache = DownloadCacheStore(
      resolveBaseDir: () async => baseDir,
    );
    final service = KernelMobileDownloadService(
      resolveDeps: () => deps,
      cache: cache,
      maxConcurrent: maxConcurrent,
      restChunkBytes: restChunkBytes,
    );
    final states = <DownloadState>[];
    final sub = service.states.listen(states.add);
    return DownloadHarness._(
      baseDir,
      http,
      transport,
      cache,
      service,
      states,
      sub,
    );
  }

  /// Lets pending microtasks / file I/O settle.
  ///
  /// Each round yields a real millisecond (not just a scheduler turn) so
  /// completions from the IO thread land even under a loaded test runner.
  Future<void> flush([int rounds = 50]) async {
    for (var i = 0; i < rounds; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  /// States emitted for [key], in order.
  List<DownloadState> statesFor(String key) =>
      states.where((s) => s.key == key).toList(growable: false);

  /// Status sequence for [key], in order.
  List<DownloadStatus> statusesFor(String key) =>
      statesFor(key).map((s) => s.status).toList(growable: false);

  /// Fractions of the running ticks for [key].
  List<double?> fractionsFor(String key) =>
      statesFor(key).where((s) => s.status == DownloadStatus.running)
          .map((s) => s.fraction)
          .toList(growable: false);

  /// Last state for [key].
  DownloadState? lastFor(String key) =>
      statesFor(key).isEmpty ? null : statesFor(key).last;

  /// Path of the `.part` staging file for [key].
  Future<String> partPath(String key) async =>
      '${await cache.pathFor(key)}${DownloadCacheStore.partSuffix}';

  Future<void> dispose() async {
    await _sub.cancel();
    if (await baseDir.exists()) {
      await baseDir.delete(recursive: true);
    }
  }
}

/// Computes the content-addressed storage key (= the item's dedup hash).
Future<String> keyOf(List<int> content) =>
    const Sha256Hasher().hashBytes(content);

/// A file_large list item for [key].
RecentItem fileItem(String key, {String name = 'report.zip'}) => RecentItem(
      dedupHash: key,
      type: ClipItemType.fileLarge,
      payload: name,
      serverTs: 100,
      clientTs: 90,
    );
