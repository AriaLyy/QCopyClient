/// T-35: the REAL lazy-download service behind the assistant file badges
/// (replaces the T-31 fake with ZERO page changes — the seam in
/// `domain/seams/mobile_download_service.dart` is the whole contract).
///
/// Strategy (tech spec §2.3.2 / task AC-T35-1..5):
/// * Trigger-only — nothing in this service auto-starts; downloads begin
///   exclusively from [download] (list-row / notification [下载] taps).
/// * Lifecycle — idle → queued → running{n}% → done/failed snapshots on the
///   [states] stream, keyed by `RecentItem.dedupHash` (= the storage key of
///   a file_large blob, contract §4.3.1 content addressing).
/// * Concurrency — at most [maxConcurrent] (2) parallel transfers, FIFO
///   queue, same key strictly serial, cooperative cancel between pages.
/// * Transport — WS-primary via the kernel [FileDownloader] (it owns the
///   stall→REST fallback), plus a mobile REST driver over [FileHttpTransfer]
///   for the WS-unavailable path that RESUMES from the staged `.part`
///   offset (AC-T35-5 Range 断点续传).
/// * Cache — completed downloads are sha256-verified and recorded in the
///   fixed sandbox cache (A13) via [DownloadCacheStore]; a cache hit
///   short-circuits with zero network calls (AC-T35-3).
/// * Failure triage (AC-T35-4) — NOT_FOUND / QUOTA_EXCEEDED are terminal
///   (retry refuses, zero network), sha256 mismatch auto-cleans the partial
///   (损坏提示 + 自动清理), network failures keep the partial for resume.
library;

import 'dart:async';
import 'dart:io';

import 'package:qcopy_mobile/data/platform/download_cache_store.dart';
import 'package:qcopy_mobile/domain/seams/mobile_download_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Live-session collaborators the download engine resolves per attempt.
///
/// Resolved lazily (never at construction) so the page can render before the
/// app-startup wiring (T-37) binds the live transport / device id / base URI.
class MobileDownloadDeps {
  /// Creates an immutable dependency bundle.
  const MobileDownloadDeps({
    required this.transport,
    required this.http,
    required this.signer,
    required this.keystore,
    required this.baseRestUri,
  });

  /// The session's live WS transport (may be disconnected → REST fallback).
  final Transport transport;

  /// Raw REST byte-transfer seam (Range paging / resume).
  final FileHttpTransfer http;

  /// REST request signer (X-QCopy-* headers, contract §3.2).
  final RestSigner signer;

  /// Platform keystore backing the signer.
  final KeyStoreInterface keystore;

  /// REST base URI (`https://host:port`).
  final Uri baseRestUri;
}

/// Internal signal: the user cancelled the task — unwind without a terminal
/// state emission (cancel already emitted `idle`).
class _CancelledException implements Exception {
  const _CancelledException();
}

/// One queued/active download.
class _DownloadTask {
  _DownloadTask(this.key, this.item);

  /// Storage key (= item dedup hash) — also the queue identity.
  final String key;

  /// The originating list item.
  final RecentItem item;

  /// Set by cancel; checked between pages and before every cache write.
  bool cancelled = false;
}

/// Kernel-backed [MobileDownloadService] (task interface: download / cancel /
/// retry / states).
class KernelMobileDownloadService extends MobileDownloadService {
  /// Creates the service.
  ///
  /// [resolveDeps] is invoked once per transfer attempt — it may throw while
  /// the app-startup wiring (T-37) is not bound yet; that maps to a
  /// retryable `NETWORK_ERROR` failure, never a crash.
  KernelMobileDownloadService({
    required MobileDownloadDeps Function() resolveDeps,
    required DownloadCacheStore cache,
    Sha256Hasher hasher = const Sha256Hasher(),
    this.maxConcurrent = 2,
    this.restChunkBytes = 48 * 1024,
    this.wsChunkTimeout = const Duration(seconds: 30),
  })  : _resolveDeps = resolveDeps,
        _cache = cache,
        _hasher = hasher;

  final MobileDownloadDeps Function() _resolveDeps;
  final DownloadCacheStore _cache;
  final Sha256Hasher _hasher;

  /// Global parallel-transfer ceiling (task: 并发 2).
  final int maxConcurrent;

  /// Raw bytes per REST Range page (mirrors the kernel downloader default).
  final int restChunkBytes;

  /// Kernel WS stall guard (passed through to [FileDownloader]).
  final Duration wsChunkTimeout;

  final StreamController<DownloadState> _states =
      StreamController<DownloadState>.broadcast();

  /// Membership = queued OR active (same-key serial invariant).
  final Map<String, _DownloadTask> _tasks = {};

  /// FIFO wait queue.
  final List<_DownloadTask> _queue = [];

  /// Keys currently transferring.
  final Set<String> _active = {};

  /// Keys whose last failure is terminal / non-retryable (AC-T35-4).
  final Map<String, String> _terminalCodes = {};

  @override
  Stream<DownloadState> get states => _states.stream;

  // -- Public API (task interface) -------------------------------------------

  @override
  Future<void> download(RecentItem item) async {
    final key = item.dedupHash;
    if (_tasks.containsKey(key)) return; // queued/active — same-key serial
    final task = _DownloadTask(key, item);
    _tasks[key] = task;

    // Terminal failure: retry is refused with zero network calls (AC-T35-4).
    final terminalCode = _terminalCodes[key];
    if (terminalCode != null) {
      _tasks.remove(key);
      _emitFailed(key, terminalCode);
      return;
    }

    // Cache hit: open-from-cache semantics — done, zero network (AC-T35-3).
    try {
      if (await _cache.has(key)) {
        _tasks.remove(key);
        _emit(DownloadState(key: key, status: DownloadStatus.done));
        return;
      }
    } on Object {
      _tasks.remove(key);
      _emitFailed(key, 'NETWORK_ERROR'); // sandbox unwired (pre-T-37) etc.
      return;
    }

    _emit(DownloadState(key: key, status: DownloadStatus.queued));
    _queue.add(task);
    _pump();
  }

  @override
  Future<void> cancel(RecentItem item) async {
    final key = item.dedupHash;
    final task = _tasks[key];
    if (task == null) return;
    task.cancelled = true;
    _queue.remove(task);
    _tasks.remove(key);
    if (_active.remove(key)) {
      _pump(); // hand the freed slot to the next queued task immediately
    }
    _emit(DownloadState(key: key, status: DownloadStatus.idle));
  }

  /// Releases the states stream (DI owner calls this on dispose).
  void dispose() {
    unawaited(_states.close());
  }

  // -- Dispatch ----------------------------------------------------------------

  void _pump() {
    while (_active.length < maxConcurrent && _queue.isNotEmpty) {
      final task = _queue.removeAt(0);
      if (!identical(_tasks[task.key], task)) continue; // cancelled en route
      _active.add(task.key);
      unawaited(_run(task));
    }
  }

  Future<void> _run(_DownloadTask task) async {
    final key = task.key;
    try {
      await _transfer(task);
    } on FileNotFoundException {
      await _clearQuietly(key);
      _terminalCodes[key] = 'NOT_FOUND';
      _emitFailed(key, 'NOT_FOUND');
    } on QuotaExceededException {
      await _clearQuietly(key);
      _terminalCodes[key] = 'QUOTA_EXCEEDED';
      _emitFailed(key, 'QUOTA_EXCEEDED');
    } on FileIntegrityException {
      // Corrupted transfer: notice + automatic cleanup (AC-T35-4). A retry
      // re-downloads from scratch (only NOT_FOUND/QUOTA are non-retryable).
      await _clearQuietly(key);
      _emitFailed(key, 'INTEGRITY_FAIL');
    } on _CancelledException {
      // cancel() already emitted idle; the partial stays staged for resume.
    } on Object {
      // Network drop / unexpected (incl. unwired deps) — retryable, the
      // staged partial is kept so the retry resumes via Range (AC-T35-5).
      _emitFailed(key, 'NETWORK_ERROR');
    } finally {
      if (identical(_tasks[key], task)) _tasks.remove(key);
      _active.remove(key);
      _pump();
    }
  }

  // -- Transfer strategy -------------------------------------------------------

  Future<void> _transfer(_DownloadTask task) async {
    final deps = _resolveDeps(); // throws → retryable NETWORK_ERROR
    final path = await _cache.pathFor(task.key);
    final part = File('$path${DownloadCacheStore.partSuffix}');
    var offset = 0;
    if (await part.exists()) offset = await part.length();

    // Fresh transfer on a live WS session → kernel engine (WS primary with
    // its own stall→REST fallback). Any staged partial forces the REST
    // driver instead, because only it can resume from an offset.
    if (offset == 0 && deps.transport.status == TransportStatus.connected) {
      await _transferViaKernel(task, deps, part);
      return;
    }
    await _transferViaRest(task, deps, part, offset);
  }

  /// WS-primary path through the kernel [FileDownloader].
  ///
  /// The kernel verifies `sha256(bytes) == storageKey` itself; progress is
  /// indeterminate (the kernel API has no per-chunk callback).
  Future<void> _transferViaKernel(
    _DownloadTask task,
    MobileDownloadDeps deps,
    File part,
  ) async {
    final key = task.key;
    _emit(DownloadState(key: key, status: DownloadStatus.running));
    final downloader = FileDownloader(
      transport: deps.transport,
      http: deps.http,
      signer: deps.signer,
      keystore: deps.keystore,
      baseRestUri: deps.baseRestUri,
      hasher: _hasher,
      wsChunkTimeout: wsChunkTimeout,
      restChunkBytes: restChunkBytes,
    );
    final result = await downloader.download(storageKey: key);
    if (task.cancelled) return; // discard — cancel() already emitted idle
    await part.writeAsBytes(result.bytes, flush: true);
    if (task.cancelled) return;
    await _cache.record(key);
    _emit(DownloadState(key: key, status: DownloadStatus.done));
  }

  /// REST Range driver with resume-from-partial (AC-T35-5).
  Future<void> _transferViaRest(
    _DownloadTask task,
    MobileDownloadDeps deps,
    File part,
    int offset,
  ) async {
    final key = task.key;
    var received = offset;
    int? total;
    _emitRunning(key, received, null);
    final endpoint =
        deps.baseRestUri.replace(path: '/api/files/$key/download');
    while (true) {
      _throwIfCancelled(task);
      final headers = await _signedGetHeaders(deps, key);
      final response = await deps.http.downloadRange(
        endpoint: endpoint,
        start: received,
        end: received + restChunkBytes - 1,
        headers: headers,
      );
      // Drop the page (never write) when cancelled mid-flight.
      _throwIfCancelled(task);
      final got = response.bytes.length;
      if (got > 0) {
        await part.writeAsBytes(response.bytes,
            mode: FileMode.append, flush: true);
        received += got;
      }
      total = response.totalSize ?? total;
      _emitRunning(key, received, total);
      final reachedTotal = total != null && received >= total;
      if (got == 0 || got < restChunkBytes || reachedTotal) break;
    }

    // sha256 verification over the staged bytes (contract §4.3.1: the
    // storage key IS the expected digest).
    final actual = await _hasher.hashStream(part.openRead());
    if (actual != key) {
      throw FileIntegrityException(expected: key, actual: actual);
    }
    _throwIfCancelled(task);
    await _cache.record(key);
    _emit(DownloadState(key: key, status: DownloadStatus.done));
  }

  Future<Map<String, String>> _signedGetHeaders(
    MobileDownloadDeps deps,
    String key,
  ) async {
    // GET has no body → body hash is sha256("") (kernel contract).
    final emptyHash = await _hasher.hashBytes(const <int>[]);
    return deps.signer.sign(
      method: 'GET',
      pathWithQuery: '/api/files/$key/download',
      bodySha256Hex: emptyHash,
      keystore: deps.keystore,
    );
  }

  // -- Helpers -----------------------------------------------------------------

  void _emitRunning(String key, int received, int? total) {
    final fraction =
        total != null && total > 0 ? (received / total).clamp(0.0, 1.0) : null;
    _emit(DownloadState(
      key: key,
      status: DownloadStatus.running,
      fraction: fraction?.toDouble(),
    ));
  }

  void _emitFailed(String key, String code) {
    _emit(DownloadState(
      key: key,
      status: DownloadStatus.failed,
      errorCode: code,
    ));
  }

  void _emit(DownloadState state) {
    if (!_states.isClosed) _states.add(state);
  }

  Future<void> _clearQuietly(String key) async {
    try {
      await _cache.clearCorrupted(key);
    } on Object {
      // Sandbox unwired (pre-T-37) — the failure state still emits.
    }
  }

  void _throwIfCancelled(_DownloadTask task) {
    if (task.cancelled) throw const _CancelledException();
  }
}
