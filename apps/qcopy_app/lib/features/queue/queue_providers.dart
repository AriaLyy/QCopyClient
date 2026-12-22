/// Transfer-queue orchestration (2026-12 size-limit iteration, A2A T-3).
///
/// [TransferQueueController] owns the queue's in-memory state and every
/// mutation on it: captures merged by the path+sizeBytes key (E2), the
/// confirm/ignore/retry/batch intents, the sendFile bridge back-fill
/// (E10 success / queuedOffline phase / failed+failCode), progress-stage
/// mapping (ARCH-A-2 stage states, ARCH-A-5 most-recent-confirmed row),
/// restart restore (A-6 resubmit, ARCH-A-1 keep-failed) and the increase-
/// only limit auto-release (A-5). Persistence happens BEFORE the UI is
/// notified for every status-affecting mutation (write discipline, arch
/// §3.2). The class implements [TransferQueueSink] so the watcher can
/// publish captures without depending on this file (DIP).
///
/// The controller is a [ChangeNotifier] so the queue page, the nav-rail
/// badge and the banner can all listen to one source of truth; Riverpod
/// providers below wire it into the DI graph (T-3 接线).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qcopy_app/core/di/debug_log.dart'
    show logPipeline, logPipelineError;
import 'package:qcopy_app/core/di/desktop_providers.dart'
    show windowPreferences;
import 'package:qcopy_app/core/di/share_providers.dart' as share_di;
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/services/transfer_queue_store.dart';

/// The log tag for the whole queue chain (arch §3.6: tag=queue).
const String _tag = 'queue';

/// Runtime refinement of a confirmed row — NEVER persisted (arch §3.2).
enum QueuePhase {
  /// Confirmed and waiting for the send pipeline to report.
  idle,

  /// SendStage.hashing tick.
  hashing,

  /// SendStage.uploading tick.
  uploading,

  /// SendStage.pushing tick.
  pushing,

  /// queuedOffline: the payload is parked in the offline queue awaiting
  /// reconnect replay.
  queued,
}

/// One queue row as the UI sees it: the persisted [QueuedTransfer] plus the
/// runtime [QueuePhase] overlay.
@immutable
class TransferQueueRow {
  const TransferQueueRow(
      {required this.transfer, this.phase = QueuePhase.idle});

  final QueuedTransfer transfer;
  final QueuePhase phase;

  TransferQueueRow withTransfer(QueuedTransfer newTransfer) =>
      TransferQueueRow(transfer: newTransfer, phase: phase);

  TransferQueueRow withPhase(QueuePhase newPhase) =>
      TransferQueueRow(transfer: transfer, phase: newPhase);
}

/// Orchestrates the transfer queue (see library doc).
class TransferQueueController extends ChangeNotifier
    implements TransferQueueSink {
  /// Creates the controller.
  ///
  /// [sendFile] is the confirm bridge — production wires
  /// `ClipSendService.sendFile`, tests inject a fake (the ONLY send path,
  /// SRP: no third pipeline). [progress] is the send pipeline's stage-tick
  /// stream; [loadLimitMb] re-reads the persisted soft limit (restore seeds
  /// the in-memory value with it).
  TransferQueueController({
    required TransferQueueRepository repository,
    required Future<SendResult> Function(PickedFile file) sendFile,
    Stream<SendProgress>? progress,
    Future<int> Function()? loadLimitMb,
  })  : _repository = repository,
        _sendFile = sendFile,
        _loadLimitMb = loadLimitMb {
    _progressSub = progress?.listen(
      _onProgressTick,
      onError: (Object e, StackTrace st) => logPipelineError(_tag, e, st),
    );
  }

  final TransferQueueRepository _repository;
  final Future<SendResult> Function(PickedFile file) _sendFile;
  final Future<int> Function()? _loadLimitMb;
  StreamSubscription<SendProgress>? _progressSub;
  final StreamController<QueuedTransfer> _captureEvents =
      StreamController<QueuedTransfer>.broadcast();

  /// In-flight async work (send chains, persistence writes) — backs
  /// [waitForIdle] so tests can settle deterministically.
  final Set<Future<void>> _inFlight = {};

  List<TransferQueueRow> _rows = const [];
  int _limitMb = SyncSizeLimit.defaultMb;
  String? _activeSendRowId;
  bool _disposed = false;

  /// The row the most recent confirm submitted — progress ticks map onto it
  /// (ARCH-A-5: under serial sending this IS the progress row).
  String? get activeSendRowId => _activeSendRowId;

  /// Current queue rows (persisted state + runtime phases). Unmodifiable.
  List<TransferQueueRow> get rows => List.unmodifiable(_rows);

  bool _restored = false;

  /// Whether [restore] has read the persisted rows. Until then an empty
  /// [rows] means "not read yet", NOT "nothing queued": pages show a
  /// skeleton rather than the 「队列已全部处理完毕」 empty state, which used
  /// to flash on the first visit before the file read landed (2026-12-19).
  bool get isRestored => _restored;

  /// Rows whose persisted status is `pending` (waiting for a decision).
  int get pendingCount => _rows
      .where((r) => r.transfer.status == QueuedTransferStatus.pending)
      .length;

  /// Rows whose persisted status is `confirmed` (uploading/queued runtime
  /// refinements included) — the nav-rail 「N 传」 badge source.
  int get activeCount => _rows
      .where((r) => r.transfer.status == QueuedTransferStatus.confirmed)
      .length;

  /// Fires for every capture (merge included) — the cross-page banner (T-7)
  /// consumes this.
  Stream<QueuedTransfer> get captureEvents => _captureEvents.stream;

  @override
  Future<void> capture(QueuedTransfer transfer) async {
    try {
      final existing = _byKey(transfer.mergeKey);
      final updated = existing == null
          ? [..._rows, TransferQueueRow(transfer: transfer)]
          : [
              for (final r in _rows)
                if (identical(r, existing) ||
                    r.transfer.id == existing.transfer.id)
                  r.withTransfer(transfer)
                else
                  r,
            ];
      _rows = updated;
      if (!_captureEvents.isClosed) _captureEvents.add(transfer);
      logPipeline(_tag,
          'captured ${transfer.name} (${transfer.sizeBytes}B) from ${transfer.path}');
      await _persist('capture');
      _notify();
    } catch (e, st) {
      // Sink contract (arch §3.7): never throw into the watcher's capture
      // loop. Memory state is already updated; the next mutation re-persists.
      logPipelineError(_tag, e, st);
    }
  }

  /// Confirms a pending row: status → confirmed persisted FIRST (E5/A-6
  /// basis), then the send chain runs fire-and-forget semantics while the
  /// returned future lets callers (tests/batch) await settlement.
  Future<void> confirm(String id) async {
    final existing = _byId(id);
    if (existing == null) return;
    await _upsert(
      existing.withTransfer(
        _withStatus(existing.transfer, QueuedTransferStatus.confirmed),
      ),
      persist: true,
      reason: 'confirm',
    );
    return _track(_sendChain(id));
  }

  /// Removes one row (any status) and persists. Local files untouched.
  Future<void> ignore(String id) async {
    await _remove(id, reason: 'ignore');
  }

  /// Removes every pending row (confirmed/failed rows survive) and persists.
  Future<void> ignoreAllPending() async {
    final doomed = _rows
        .where((r) => r.transfer.status == QueuedTransferStatus.pending)
        .map((r) => r.transfer.id)
        .toList();
    if (doomed.isEmpty) return;
    _rows = _rows
        .where((r) => !doomed.contains(r.transfer.id))
        .toList(growable: false);
    await _persist('ignoreAllPending');
    _notify();
  }

  /// Confirms every pending row, one at a time (serial sending, PRD A-10).
  Future<void> confirmAllPending() async {
    final ids = _rows
        .where((r) => r.transfer.status == QueuedTransferStatus.pending)
        .map((r) => r.transfer.id)
        .toList();
    for (final id in ids) {
      await confirm(id);
    }
  }

  /// Re-enters the confirm chain for an existing row (= confirm 重入, arch
  /// §3.4). A failed row stays failed until the new outcome lands.
  Future<void> retry(String id) => confirm(id);

  /// Startup restore: load persisted rows, seed the soft limit, then
  /// resubmit confirmed rows (A-6). Failed rows stay (ARCH-A-1) and pending
  /// rows wait for their decision.
  Future<void> restore() async {
    final persisted = await _repository.load();
    _rows = [for (final t in persisted) TransferQueueRow(transfer: t)];
    _restored = true;
    _notify();
    final limit = await _loadLimitMb?.call();
    if (limit != null) syncSizeLimitChanged(limit);
    for (final id in _rows
        .where((r) => r.transfer.status == QueuedTransferStatus.confirmed)
        .map((r) => r.transfer.id)
        .toList()) {
      _track(_sendChain(id));
    }
  }

  /// The soft limit changed (settings writes mirror into the in-memory
  /// provider; restore seeds it). Only an INCREASE acts (AC-9): pending rows
  /// that now fit enter the confirm chain (A-5).
  void syncSizeLimitChanged(int newMb) {
    final clamped = SyncSizeLimit.clampMb(newMb);
    if (clamped == _limitMb) return;
    final grew = clamped > _limitMb;
    _limitMb = clamped;
    if (!grew) return;
    final ceilingBytes = clamped * 1024 * 1024;
    final releasable = _rows
        .where((r) =>
            r.transfer.status == QueuedTransferStatus.pending &&
            r.transfer.sizeBytes <= ceilingBytes)
        .map((r) => r.transfer.id)
        .toList();
    logPipeline(_tag,
        'soft limit now $clamped MB — auto-releasing ${releasable.length} pending row(s)');
    for (final id in releasable) {
      _track(confirm(id));
    }
  }

  /// Test/observability hook: resolves when every in-flight send chain and
  /// persistence write has settled.
  Future<void> waitForIdle() async {
    while (_inFlight.isNotEmpty) {
      await Future.wait(Set.of(_inFlight).toList());
      await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _progressSub?.cancel();
    unawaited(_captureEvents.close());
    super.dispose();
  }

  // -- internals -------------------------------------------------------------

  Future<void> _sendChain(String id) async {
    final existing = _byId(id);
    if (existing == null) return;
    _activeSendRowId = id;
    SendResult result;
    try {
      result = await _sendFile(PickedFile(
        path: existing.transfer.path,
        name: existing.transfer.name,
        size: existing.transfer.sizeBytes,
      ));
    } catch (e, st) {
      // The pipeline itself threw (e.g. the source file vanished before the
      // size probe) — err contract: land the row as failed, never enqueue to
      // offline, never crash.
      logPipelineError(_tag, e, st);
      await _upsert(
        TransferQueueRow(
          transfer: _withStatus(
            existing.transfer,
            QueuedTransferStatus.failed,
            failCode: 'SEND_ERROR',
          ),
        ),
        persist: true,
        reason: 'send-threw',
      );
      return;
    }
    await _applyResult(id, result);
  }

  Future<void> _applyResult(String id, SendResult result) async {
    final current = _byId(id);
    if (current == null) return;
    switch (result.status) {
      case SendStatus.sent:
      case SendStatus.duplicate:
      case SendStatus.deduped:
        // E10: all three success classifications remove the row.
        await _remove(id, reason: 'sent(${result.status.name})');
      case SendStatus.queuedOffline:
        // The session parked the payload — runtime queued phase on a row
        // whose persisted status is already confirmed; reconnect replays it.
        await _upsert(current.withPhase(QueuePhase.queued),
            persist: false, reason: 'queuedOffline');
        logPipeline(_tag, 'row ${current.transfer.name} queued offline');
      case SendStatus.failed:
        await _upsert(
          TransferQueueRow(
            transfer: _withStatus(
              current.transfer,
              QueuedTransferStatus.failed,
              failCode: result.code,
            ),
          ),
          persist: true,
          reason: 'failed',
        );
        logPipeline(
            _tag, 'row ${current.transfer.name} failed code=${result.code}');
    }
  }

  void _onProgressTick(SendProgress tick) {
    final id = _activeSendRowId;
    if (id == null) return;
    final current = _byId(id);
    if (current == null) return;
    final phase = switch (tick.stage) {
      SendStage.hashing => QueuePhase.hashing,
      SendStage.uploading => QueuePhase.uploading,
      SendStage.pushing => QueuePhase.pushing,
    };
    _rows = [
      for (final r in _rows)
        if (identical(r, current) || r.transfer.id == id)
          r.withPhase(phase)
        else
          r,
    ];
    _notify();
  }

  Future<void> _upsert(
    TransferQueueRow row, {
    required bool persist,
    required String reason,
  }) async {
    final index = _rows.indexWhere((r) => r.transfer.id == row.transfer.id);
    _rows = index < 0
        ? [..._rows, row]
        : [
            for (var i = 0; i < _rows.length; i++)
              if (i == index) row else _rows[i],
          ];
    if (persist) await _persist(reason);
    _notify();
  }

  Future<void> _remove(String id, {required String reason}) async {
    final before = _rows.length;
    _rows = _rows.where((r) => r.transfer.id != id).toList(growable: false);
    if (_rows.length == before) return;
    logPipeline(_tag, 'row removed ($reason): $id');
    await _persist(reason);
    _notify();
  }

  /// Write discipline (arch §3.2): persist the full row set BEFORE the UI
  /// hears about it. Failures keep the memory state (err contract) and log.
  Future<void> _persist(String reason) {
    return _track(() async {
      try {
        await _repository
            .save(_rows.map((r) => r.transfer).toList(growable: false));
      } catch (e, st) {
        logPipelineError(_tag, e, st);
        logPipeline(_tag, 'persist failed ($reason) — memory state kept');
      }
    }());
  }

  Future<void> _track(Future<void> work) {
    final future = work.whenComplete(() => _inFlight.remove(work));
    _inFlight.add(work);
    return future;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  TransferQueueRow? _byId(String id) {
    for (final row in _rows) {
      if (row.transfer.id == id) return row;
    }
    return null;
  }

  TransferQueueRow? _byKey((String, int) key) {
    for (final row in _rows) {
      if (row.transfer.mergeKey == key) return row;
    }
    return null;
  }

  static QueuedTransfer _withStatus(
    QueuedTransfer t,
    QueuedTransferStatus status, {
    String? failCode,
  }) =>
      QueuedTransfer(
        id: t.id,
        path: t.path,
        name: t.name,
        sizeBytes: t.sizeBytes,
        capturedAtMs: t.capturedAtMs,
        status: status,
        failCode: failCode,
      );
}

// ---------------------------------------------------------------------------
// DI wiring (T-3 接线)
// ---------------------------------------------------------------------------

/// In-memory mirror of the persisted `syncSizeLimitMb`.
///
/// The watcher's `softLimitBytesOf` thunk reads this synchronously on every
/// file capture — a limit change must NEVER rebuild the watcher (arch §3.2);
/// the settings section (T-6) writes through here, and [restore] seeds it
/// from prefs.
final syncSizeLimitMbProvider =
    StateProvider<int>((_) => SyncSizeLimit.defaultMb);

/// In-memory mirror of the persisted `captureBannerEnabled` (default true,
/// A-8). The banner (T-7) reads it; the settings section (T-6) writes it.
final captureBannerEnabledProvider = StateProvider<bool>((_) => true);

/// The queue orchestrator. Reading this provider also kicks the startup
/// restore (the watcher provider watches it, and the watcher provider is
/// resolved eagerly at startup) — confirmed rows resubmit (A-6) without any
/// dedicated startup hook.
final transferQueueControllerProvider =
    Provider<TransferQueueController>((ref) {
  final controller = TransferQueueController(
    repository: TransferQueueStore(
      resolveBaseDir: getApplicationSupportDirectory,
    ),
    sendFile: (file) =>
        ref.read(share_di.clipSendServiceProvider).sendFile(file),
    progress: ref.read(share_di.clipSendServiceProvider).progress,
    loadLimitMb: () => windowPreferences.loadSyncSizeLimitMb(),
  );
  ref.listen<int>(
    syncSizeLimitMbProvider,
    (_, next) => controller.syncSizeLimitChanged(next),
  );
  ref.onDispose(controller.dispose);
  unawaited(controller.restore());
  return controller;
});
