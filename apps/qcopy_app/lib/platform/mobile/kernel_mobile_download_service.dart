/// T-35: the REAL lazy-download service behind the assistant file badges
/// (replaces the T-31 fake with ZERO page changes — the seam in
/// `domain/seams/mobile_download_service.dart` is the whole contract).
///
/// Strategy (tech spec §2.3.2 / task AC-T35-1..5):
/// * Trigger-only — nothing in this service auto-starts; downloads begin
///   exclusively from [download] (list-row / notification [下载] taps).
/// * Lifecycle — idle → queued → running{n}% → done/failed snapshots on the
///   [states] stream, keyed by `RecentItem.dedupHash` (the UI identity). The
///   BLOB fetched and cached is keyed by the clip's `storage_key` — for a
///   relayed clip that is NOT the dedup hash (the hub hashes
///   device|client_ts|content into dedup_hash and the content into the key).
/// * Concurrency — at most [maxConcurrent] (2) parallel transfers, FIFO
///   queue, same key strictly serial, cooperative cancel between pages.
/// * Transport — REST-only via the shared [RestDownloadEngine] (platform/
///   shared), the SAME implementation the desktop /files adapter drives.
///   The contract §2.3 WS DOWNLOAD_FILE path is dead against this hub: the
///   gateway bridges only PING/PUSH_CLIP/SYNC/PIN/DELETE, so DOWNLOAD_FILE
///   comes back as ERROR{SCHEMA_INVALID} and the old WS-primary strategy
///   stalled on it.
/// * Cache — completed downloads are sha256-verified and recorded in the
///   fixed sandbox cache (A13) via [DownloadCacheStore]; a cache hit
///   short-circuits with zero network calls (AC-T35-3).
/// * Failure triage (AC-T35-4) — NOT_FOUND / QUOTA_EXCEEDED are terminal
///   (retry refuses, zero network), sha256 mismatch auto-cleans the partial
///   (损坏提示 + 自动清理), network failures keep the partial for resume.
library;

import 'dart:async';
import 'dart:convert';

import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_app/platform/shared/rest_download_engine.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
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

/// One queued/active download.
class _DownloadTask {
  _DownloadTask(this.key, this.storageKey, this.item);

  /// Queue identity + the key the UI states stream reports under.
  final String key;

  /// The blob key to FETCH and to cache under. NOT always [key]: for a
  /// relayed clip the hub's `dedup_hash` is sha256(device|client_ts|content),
  /// while the blob lives under sha256(content) — that key rides in the item's
  /// file metadata. Only this device's own sends hash content into both.
  /// Fetching by the wrong one answers 410 FILE_MISSING.
  final String storageKey;

  /// The originating list item.
  final RecentItem item;

  /// Set by cancel; checked between pages and before every cache write.
  bool cancelled = false;
}

/// The blob key of [item]: its file metadata's `storage_key`, falling back to
/// the dedup hash (own-send mirrors carry no metadata JSON, and there the two
/// are the same content digest).
String downloadStorageKeyOf(RecentItem item) =>
    FileMetadata.decodePayload(item.payload)?.storageKey ?? item.dedupHash;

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

  /// Verified cache path of a completed download (the chat's open-with-system
  /// flow hands this to the OS); null when the content is not local — or the
  /// sandbox is unwired — which the caller reports as an open failure.
  @override
  Future<String?> localPath(RecentItem item) async {
    final key = downloadStorageKeyOf(item);
    try {
      return await _cache.has(key) ? await _cache.pathFor(key) : null;
    } on Object {
      return null;
    }
  }

  // -- Public API (task interface) -------------------------------------------

  @override
  Future<void> download(RecentItem item) async {
    final key = item.dedupHash;
    if (_tasks.containsKey(key)) return; // queued/active — same-key serial
    final task = _DownloadTask(key, downloadStorageKeyOf(item), item);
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
      if (await _cache.has(task.storageKey)) {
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
    // Staged/partial cleanup is keyed by the BLOB key (what the engine wrote
    // the cache under), never by the queue identity.
    final blobKey = task.storageKey;
    try {
      await _transfer(task);
    } on FileNotFoundException {
      await _clearQuietly(blobKey);
      _terminalCodes[key] = 'NOT_FOUND';
      _emitFailed(key, 'NOT_FOUND');
    } on QuotaExceededException {
      await _clearQuietly(blobKey);
      _terminalCodes[key] = 'QUOTA_EXCEEDED';
      _emitFailed(key, 'QUOTA_EXCEEDED');
    } on FileIntegrityException {
      // Corrupted transfer: notice + automatic cleanup (AC-T35-4). A retry
      // re-downloads from scratch (only NOT_FOUND/QUOTA are non-retryable).
      await _clearQuietly(blobKey);
      _emitFailed(key, 'INTEGRITY_FAIL');
    } on RestDownloadCancelledException {
      // cancel() already emitted idle; the shared engine's cancel token (fed
      // by the task flag) unwound the transfer and KEPT the staged partial
      // for a Range resume (AC-T35-5).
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
    await _transferViaRest(task, deps);
  }

  /// REST Range driver with resume-from-partial (AC-T35-5).
  ///
  /// Delegates to the shared [RestDownloadEngine] (the SAME implementation
  /// the desktop /files adapter drives) — paging, signing, sha256 and the
  /// cache record live there; this wrapper only maps progress onto the
  /// [DownloadState] stream and closes with the done emission.
  Future<void> _transferViaRest(
    _DownloadTask task,
    MobileDownloadDeps deps,
  ) async {
    final key = task.key;
    final engine = RestDownloadEngine(
      http: deps.http,
      signer: deps.signer,
      keystore: deps.keystore,
      baseRestUri: deps.baseRestUri,
      hasher: _hasher,
      cache: _cache,
      chunkBytes: restChunkBytes,
    );
    await engine.download(
      storageKey: task.storageKey,
      expectedBytes: _declaredSize(task.item),
      onProgress: (received, total) => _emitRunning(key, received, total),
      cancelToken: RestDownloadCancelToken(predicate: () => task.cancelled),
    );
    _emit(DownloadState(key: key, status: DownloadStatus.done));
  }

  /// The blob size declared by the clip metadata (`ClipBody.size` rides in
  /// the JSON payload of received file items) — the engine's INDEPENDENT
  /// upper bound against a server that misreports its own length. Null when
  /// the payload carries no size (own-send mirrors store the filename).
  static int? _declaredSize(RecentItem item) {
    final payload = item.payload;
    if (payload == null || !payload.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        final size = decoded['size'];
        if (size is int && size > 0) return size;
      }
    } on FormatException {
      // Not metadata JSON — no bound available.
    }
    return null;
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
}
