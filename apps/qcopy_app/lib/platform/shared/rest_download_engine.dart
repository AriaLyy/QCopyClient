/// Shared progress-bearing REST download engine (contract §4.3 Range).
///
/// ONE transfer implementation for every surface that pulls a file_large
/// blob off the hub's REST port:
/// * mobile assistant — `KernelMobileDownloadService._transferViaRest`
///   (T-35) delegates here;
/// * desktop `/files` — the `FileDownloadService` adapter in
///   `features/files/file_list_providers.dart` wraps this engine.
///
/// Responsibilities (extracted verbatim from the T-35 service so its
/// behaviour — and its tests — are unchanged):
/// * resume — a staged `<final>.part` file is detected and paged from its
///   byte offset (AC-T35-5 Range 断点续传);
/// * paging — `GET /api/files/:key/download` with inclusive ranges of
///   [chunkBytes], signed per page (X-QCopy-* headers, contract §3.2);
/// * progress — [download] reports (received, total?) after every page and
///   once up-front (total unknown until the first Content-Range lands);
/// * integrity — sha256 over the staged bytes must equal the storage key
///   (contract §4.3.1 content addressing) or [FileIntegrityException];
/// * cache — a verified entry is promoted via [DownloadCacheStore.record];
///   an ALREADY-verified entry short-circuits with zero network calls
///   (AC-T35-3 semantics for every surface sharing the cache).
///
/// Cancellation is cooperative: the caller hands in a
/// [RestDownloadCancelToken]; the engine checks it between pages and before
/// the cache write, throwing [RestDownloadCancelledException] WITHOUT
/// deleting the staged partial (a later attempt resumes from it).
library;

import 'dart:io';

import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Cooperative-cancel signal for [RestDownloadEngine.download].
///
/// Fires when either [cancel] was called or the optional [predicate]
/// (e.g. the owning task's cancelled flag) returns true.
class RestDownloadCancelToken {
  /// Creates a token; [predicate] is consulted on every check.
  RestDownloadCancelToken({bool Function()? predicate}) : _predicate = predicate;

  final bool Function()? _predicate;
  bool _cancelled = false;

  /// Manual cancel (for surfaces without an owning task flag).
  void cancel() => _cancelled = true;

  /// Whether the transfer should unwind at the next checkpoint.
  bool get isCancelled => _cancelled || (_predicate?.call() ?? false);
}

/// Thrown by [RestDownloadEngine.download] when the cancel token fired.
///
/// The staged partial is intentionally KEPT so a retry resumes via Range;
/// the initiator has usually already emitted its own idle/cancelled state.
class RestDownloadCancelledException implements Exception {
  /// Creates the exception.
  const RestDownloadCancelledException();

  @override
  String toString() => 'RestDownloadCancelledException: transfer cancelled';
}

/// Transport collaborators the engine needs per transfer attempt.
///
/// Resolved lazily by both surfaces (never at DI-construction time) so an
/// unpaired / offline client renders its pages and only fails — retryably —
/// when a download is actually attempted.
class RestDownloadDeps {
  /// Creates an immutable dependency bundle.
  const RestDownloadDeps({
    required this.http,
    required this.signer,
    required this.keystore,
    required this.baseRestUri,
  });

  /// Raw REST byte-transfer seam (Range paging / resume).
  final FileHttpTransfer http;

  /// REST request signer (X-QCopy-* headers, contract §3.2).
  final RestSigner signer;

  /// Platform keystore backing the signer.
  final KeyStoreInterface keystore;

  /// REST base URI (`https://host:restPort`) — the gateway does NOT bridge
  /// file transfer (bridge.rs:151-162).
  final Uri baseRestUri;
}

/// REST Range download engine: resume + signed paging + sha256 + cache.
class RestDownloadEngine {
  /// Creates an engine bound to one attempt's collaborators.
  ///
  /// [chunkBytes] mirrors the kernel downloader default (raw bytes per Range
  /// page); [hasher] signs the empty GET body and verifies the assembly.
  RestDownloadEngine({
    required FileHttpTransfer http,
    required RestSigner signer,
    required KeyStoreInterface keystore,
    required Uri baseRestUri,
    required DownloadCacheStore cache,
    Sha256Hasher hasher = const Sha256Hasher(),
    this.chunkBytes = 48 * 1024,
  })  : _http = http,
        _signer = signer,
        _keystore = keystore,
        _baseRestUri = baseRestUri,
        _cache = cache,
        _hasher = hasher;

  final FileHttpTransfer _http;
  final RestSigner _signer;
  final KeyStoreInterface _keystore;
  final Uri _baseRestUri;
  final DownloadCacheStore _cache;
  final Sha256Hasher _hasher;

  /// Raw bytes per REST Range page (mirrors the kernel downloader default).
  final int chunkBytes;

  /// Downloads [storageKey] into the cache, resuming any staged partial.
  ///
  /// [onProgress] receives (received, total?) up-front (total unknown) and
  /// after every landed page. [expectedBytes] is the blob size as declared
  /// by the clip metadata (wire `ClipBody.size`) — an INDEPENDENT upper
  /// bound: the loop never trusts the server for its own length (a hub that
  /// omits `Content-Range` once appended full bodies until the disk filled
  /// — the 16 GB .part of 2026-10-12). Throws [FileNotFoundException] /
  /// [QuotaExceededException] / [FileIntegrityException] / transport errors
  /// (all mapped by the caller), or [RestDownloadCancelledException] when
  /// [cancelToken] fires. Returns normally only on a verified, recorded
  /// download (or a cache hit).
  Future<void> download({
    required String storageKey,
    int? expectedBytes,
    void Function(int received, int? total)? onProgress,
    RestDownloadCancelToken? cancelToken,
  }) async {
    // Already-verified entry: done, zero network (AC-T35-3 semantics for
    // every surface on this cache; the mobile service checks earlier, so
    // for it this is a same-outcome race guard).
    if (await _cache.has(storageKey)) return;

    final path = await _cache.pathFor(storageKey);
    final part = File('$path${DownloadCacheStore.partSuffix}');
    var received = 0;
    if (await part.exists()) received = await part.length();
    int? total;
    onProgress?.call(received, null);
    final endpoint =
        _baseRestUri.replace(path: '/api/files/$storageKey/download');
    logPipeline('download.rest', 'begin key=${_short(storageKey)} '
        'endpoint=$endpoint resumeFrom=$received');
    try {
      while (true) {
        _throwIfCancelled(cancelToken);
        final headers = await _signedGetHeaders(storageKey);
        // Clamp the request to the declared size when known: never ask past
        // the bound we trust.
        var spanEnd = received + chunkBytes - 1;
        if (expectedBytes != null && spanEnd > expectedBytes - 1) {
          spanEnd = expectedBytes - 1;
        }
        final response = await _http.downloadRange(
          endpoint: endpoint,
          start: received,
          end: spanEnd,
          headers: headers,
        );
        // Drop the page (never write) when cancelled mid-flight.
        _throwIfCancelled(cancelToken);
        final got = response.bytes.length;
        // Fail fast on a server that ignores Range: a page larger than the
        // requested span would be appended on every iteration — the loop
        // only ends on `got < chunkBytes` or `reachedTotal`, neither of
        // which a full-body reply ever satisfies (the 16 GB .part incident
        // of 2026-10-12).
        if (got > chunkBytes) {
          throw FileHttpException(0, 'RANGE_PROTOCOL',
              'server returned $got bytes for a $chunkBytes-byte range request');
        }
        if (expectedBytes != null && received + got > expectedBytes) {
          throw FileHttpException(0, 'SIZE_EXCEEDED',
              'server sent ${received + got} bytes for a $expectedBytes-byte blob');
        }
        if (got > 0) {
          await part.writeAsBytes(response.bytes,
              mode: FileMode.append, flush: true);
          received += got;
        }
        total = response.totalSize ?? total ?? expectedBytes;
        onProgress?.call(received, total);
        final reachedTotal = total != null && received >= total;
        if (got == 0 || got < chunkBytes || reachedTotal) break;
      }

      // sha256 verification over the staged bytes (contract §4.3.1: the
      // storage key IS the expected digest).
      final actual = await _hasher.hashStream(part.openRead());
      if (actual != storageKey) {
        throw FileIntegrityException(expected: storageKey, actual: actual);
      }
      _throwIfCancelled(cancelToken);
      logPipeline('download.rest',
          'done key=${_short(storageKey)} bytes=$received total=$total');
    } on Object catch (e) {
      logPipeline('download.rest',
          'failed key=${_short(storageKey)} at=$received/${total ?? '?'} '
          '${e.runtimeType}: $e');
      rethrow;
    }
    await _cache.record(storageKey);
  }

  Future<Map<String, String>> _signedGetHeaders(String storageKey) async {
    // GET has no body → body hash is sha256("") (kernel contract).
    final emptyHash = await _hasher.hashBytes(const <int>[]);
    return _signer.sign(
      method: 'GET',
      pathWithQuery: '/api/files/$storageKey/download',
      bodySha256Hex: emptyHash,
      keystore: _keystore,
    );
  }

  void _throwIfCancelled(RestDownloadCancelToken? token) {
    if (token?.isCancelled ?? false) {
      throw const RestDownloadCancelledException();
    }
  }

  String _short(String key) => key.length <= 8 ? key : key.substring(0, 8);
}
