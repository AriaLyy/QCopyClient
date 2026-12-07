// TransferQueueController — queue orchestration + confirm-send bridge
// (2026-12 size-limit iteration, A2A T-3).
//
// Guards the controller contract: capture merge (E2), confirm / ignore /
// retry / batch flows, SendResult back-fill (E10 three success states,
// queuedOffline phase, failed+failCode persistence), progress-stage
// mapping (ARCH-A-2 / ARCH-A-5), restart restore (A-6 resubmit, ARCH-A-1
// keep-failed), limit-change auto-release (A-5 increase-only), and the
// sink isolation guarantees (capture must never throw into the watcher).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';

void main() {
  late InMemoryRepository repository;
  late FakeSendFn send;
  late StreamController<SendProgress> progress;
  late List<QueuedTransfer> captureEvents;

  setUp(() {
    repository = InMemoryRepository();
    send = FakeSendFn();
    progress = StreamController<SendProgress>.broadcast();
    captureEvents = [];
  });

  tearDown(() async {
    await progress.close();
  });

  QueuedTransfer row({
    String id = 'id-1',
    String path = 'D:/tmp/file.zip',
    String name = 'file.zip',
    int sizeBytes = 8 * 1024 * 1024,
    int capturedAtMs = 1765000000000,
    QueuedTransferStatus status = QueuedTransferStatus.pending,
    String? failCode,
  }) =>
      QueuedTransfer(
        id: id,
        path: path,
        name: name,
        sizeBytes: sizeBytes,
        capturedAtMs: capturedAtMs,
        status: status,
        failCode: failCode,
      );

  Future<TransferQueueController> buildController({
    List<QueuedTransfer>? seedRows,
    Future<int> Function()? loadLimitMb,
  }) async {
    repository.seedRows = seedRows ?? const [];
    final controller = TransferQueueController(
      repository: repository,
      sendFile: send.call,
      progress: progress.stream,
      loadLimitMb: loadLimitMb,
    );
    controller.captureEvents.listen(captureEvents.add);
    await controller.restore();
    return controller;
  }

  test(
      'AC-T3-1 / AC-3: confirm sends the row metadata through sendFile and '
      'removes the row on sent', () async {
    final controller = await buildController(loadLimitMb: () async => 5);
    await controller.capture(row(id: 'a', path: 'D:/x/one.zip', name: 'one.zip'));
    expect(controller.rows, hasLength(1));
    expect(controller.pendingCount, 1);
    expect(captureEvents, hasLength(1));

    await controller.confirm('a');

    expect(send.calls, hasLength(1));
    expect(send.calls.single.path, 'D:/x/one.zip');
    expect(send.calls.single.name, 'one.zip');
    // The known size rides along — sendFile never re-stats the file.
    expect(send.calls.single.size, 8 * 1024 * 1024);
    expect(controller.rows, isEmpty);
    expect(controller.pendingCount, 0);
    expect(controller.activeCount, 0);
  });

  test(
      'AC-T3-2 / AC-4: a queuedOffline confirm parks the row in the queued '
      'phase without any error surface', () async {
    final controller = await buildController(loadLimitMb: () async => 5);
    await controller.capture(row(id: 'a'));
    send.next = const SendResult(status: SendStatus.queuedOffline, code: 'OFFLINE');

    await controller.confirm('a');

    expect(controller.rows, hasLength(1));
    expect(controller.rows.single.phase, QueuePhase.queued);
    expect(controller.rows.single.transfer.status, QueuedTransferStatus.confirmed);
  });

  test('AC-T3-2b / AC-15: retry re-enters the send chain after a failure',
      () async {
    final controller = await buildController(loadLimitMb: () async => 5);
    await controller.capture(row(id: 'a'));
    send.next = const SendResult(status: SendStatus.failed, code: 'QUOTA_EXCEEDED');
    await controller.confirm('a');
    expect(controller.rows.single.transfer.status, QueuedTransferStatus.failed);

    send.next = const SendResult(status: SendStatus.sent, serverTs: 7);
    await controller.retry('a');

    expect(send.calls, hasLength(2));
    expect(controller.rows, isEmpty);
  });

  test(
      'AC-T3-3 / AC-5: ignore removes a single row; ignoreAllPending clears '
      'pending rows but keeps confirmed ones', () async {
    final controller = await buildController(loadLimitMb: () async => 5);
    await controller.capture(row(id: 'p1', path: 'D:/x/p1.zip'));
    await controller.capture(row(id: 'p2', path: 'D:/x/p2.zip'));

    await controller.ignore('p1');
    expect(controller.rows.map((r) => r.transfer.id), ['p2']);

    // A confirmed row (runtime queued) must survive ignoreAllPending.
    await controller.capture(row(id: 'c1', path: 'D:/x/c1.zip'));
    send.next = const SendResult(status: SendStatus.queuedOffline, code: 'OFFLINE');
    await controller.confirm('c1');

    controller.ignoreAllPending();
    expect(controller.rows, hasLength(1));
    expect(controller.rows.single.transfer.id, 'c1');
    // Every mutation landed in the repository too.
    expect(
      repository.saved.map((t) => t.id),
      ['c1'],
    );
  });

  test('AC-T3-3b / AC-5: confirmAllPending sends every pending row', () async {
    final controller = await buildController(loadLimitMb: () async => 5);
    await controller.capture(row(id: 'p1', path: 'D:/x/p1.zip'));
    await controller.capture(row(id: 'p2', path: 'D:/x/p2.zip'));

    await controller.confirmAllPending();

    expect(send.calls, hasLength(2));
    expect(controller.rows, isEmpty);
  });

  test(
      'AC-T3-4 / AC-8: raising the limit auto-releases pending rows that '
      'now fit (A-5)', () async {
    var limit = 5;
    final controller = await buildController(loadLimitMb: () async => limit);
    await controller.capture(row(id: 'eight', sizeBytes: 8 * 1024 * 1024));
    expect(controller.rows, hasLength(1)); // waiting for confirmation

    limit = 10;
    controller.syncSizeLimitChanged(10);
    await controller.waitForIdle();

    expect(send.calls, hasLength(1)); // auto-entered the confirm chain
    expect(controller.rows, isEmpty); // the fake send returned sent
  });

  test(
      'AC-T3-5 / AC-9: lowering the limit leaves pending rows untouched',
      () async {
    final controller = await buildController(loadLimitMb: () async => 10);
    await controller.capture(row(id: 'eight', sizeBytes: 8 * 1024 * 1024));

    controller.syncSizeLimitChanged(5);
    await controller.waitForIdle();

    expect(send.calls, isEmpty);
    expect(controller.rows, hasLength(1));
    expect(controller.rows.single.transfer.status, QueuedTransferStatus.pending);
  });

  test(
      'AC-T3-6 / AC-14: progress ticks map onto the active confirmed row '
      '(ARCH-A-5); the three success results all remove the row (E10)',
      () async {
    final controller = await buildController(loadLimitMb: () async => 5);
    await controller.capture(row(id: 'a'));
    // Hold the send mid-flight so the row survives while ticks arrive.
    send.gate = Completer<SendResult>();
    send.next = const SendResult(status: SendStatus.sent, serverTs: 1);

    final confirming = controller.confirm('a');
    // Let the confirm's status persist settle — but do NOT waitForIdle()
    // here: the send chain is parked at the gate on purpose and would never
    // drain.
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    progress.add(const SendProgress(stage: SendStage.hashing));
    await Future<void>.delayed(Duration.zero);
    expect(controller.rows.single.phase, QueuePhase.hashing);

    progress.add(const SendProgress(stage: SendStage.uploading));
    await Future<void>.delayed(Duration.zero);
    expect(controller.rows.single.phase, QueuePhase.uploading);

    progress.add(const SendProgress(stage: SendStage.pushing));
    await Future<void>.delayed(Duration.zero);
    expect(controller.rows.single.phase, QueuePhase.pushing);

    send.gate!.complete(send.next!);
    await confirming;
    expect(controller.rows, isEmpty);
  });

  test('AC-T3-6b / E10: duplicate and deduped results also count as success',
      () async {
    for (final status in [SendStatus.duplicate, SendStatus.deduped]) {
      final controller = await buildController(loadLimitMb: () async => 5);
      await controller.capture(row(id: 'a', path: 'D:/x/$status.zip'));
      send.next = SendResult(status: status, serverTs: 1);

      await controller.confirm('a');
      expect(controller.rows, isEmpty, reason: '$status must remove the row');
    }
  });

  test(
      'AC-T3-7 / AC-15: a failed send persists failed+failCode; restore '
      'resubmits confirmed rows, keeps failed and pending as they are',
      () async {
    // Part 1 — failure lands in the repository as failed+failCode.
    var controller = await buildController(loadLimitMb: () async => 5);
    await controller.capture(row(id: 'a'));
    send.next = const SendResult(status: SendStatus.failed, code: 'QUOTA_EXCEEDED');
    await controller.confirm('a');
    expect(controller.rows.single.transfer.status, QueuedTransferStatus.failed);
    expect(controller.rows.single.transfer.failCode, 'QUOTA_EXCEEDED');
    expect(
      // The latest snapshot is what matters — earlier ones held the pending
      // row before the confirm landed.
      repository.saved.where((t) => t.id == 'a').last.status,
      QueuedTransferStatus.failed,
    );

    // Part 2 — restart: only confirmed rows re-enter the send chain.
    repository.seedRows = [
      row(id: 'confirmed', path: 'D:/x/c.zip',
          status: QueuedTransferStatus.confirmed),
      row(id: 'failed', path: 'D:/x/f.zip',
          status: QueuedTransferStatus.failed, failCode: 'QUOTA_EXCEEDED'),
      row(id: 'pending', path: 'D:/x/p.zip'),
    ];
    send = FakeSendFn(); // count only the resubmit
    controller = TransferQueueController(
      repository: repository,
      sendFile: send.call,
      progress: progress.stream,
      loadLimitMb: () async => 5,
    );
    await controller.restore();
    await controller.waitForIdle();

    expect(send.calls, hasLength(1));
    expect(send.calls.single.path, 'D:/x/c.zip'); // A-6 resubmit
    expect(controller.rows.singleWhere((r) => r.transfer.id == 'failed')
        .transfer.status, QueuedTransferStatus.failed); // ARCH-A-1
    expect(controller.rows.singleWhere((r) => r.transfer.id == 'pending')
        .transfer.status, QueuedTransferStatus.pending);
    expect(
      controller.rows.any((r) => r.transfer.id == 'confirmed'),
      isFalse,
    ); // resubmitted and settled as sent
  });

  test(
      'AC-T3-8 support: re-capturing the same path+size merges in place (E2) '
      'and capture events still fire', () async {
    final controller = await buildController(loadLimitMb: () async => 5);
    await controller.capture(row(id: 'old', capturedAtMs: 1000));
    await controller.capture(row(id: 'new', capturedAtMs: 2000));

    expect(controller.rows, hasLength(1));
    expect(controller.rows.single.transfer.id, 'new');
    expect(controller.rows.single.transfer.capturedAtMs, 2000);
    expect(captureEvents, hasLength(2));
  });

  test(
      'AC-T3-8 support: a throwing repository must not break capture — '
      'memory state survives and the sink never throws', () async {
    final controller = await buildController(loadLimitMb: () async => 5);
    repository.throwOnSave = true;

    await controller.capture(row(id: 'a'));

    await controller.waitForIdle();
    expect(controller.rows, hasLength(1)); // memory state kept (err contract)
  });

  test(
      'support: a send pipeline throw (e.g. missing source file) marks the '
      'row failed instead of crashing', () async {
    final controller = await buildController(loadLimitMb: () async => 5);
    await controller.capture(row(id: 'a'));
    send.throwNext = const FileSystemException('No such file', 'D:/x/gone.zip');

    await controller.confirm('a');

    expect(controller.rows, hasLength(1));
    expect(controller.rows.single.transfer.status, QueuedTransferStatus.failed);
    expect(controller.rows.single.transfer.failCode, isNotNull);
    expect(controller.rows.single.phase, QueuePhase.idle);
  });
}

// ----------------------------------------------------------------------
// Test doubles
// ----------------------------------------------------------------------

/// In-memory [TransferQueueRepository] double recording every save.
class InMemoryRepository implements TransferQueueRepository {
  List<QueuedTransfer> seedRows = const [];
  List<QueuedTransfer> saved = const [];
  bool throwOnSave = false;

  @override
  Future<List<QueuedTransfer>> load() async => List.of(seedRows);

  @override
  Future<void> save(List<QueuedTransfer> rows) async {
    if (throwOnSave) throw StateError('disk on fire');
    saved = List.of(rows);
  }
}

/// Recording send-function double with scriptable outcomes.
class FakeSendFn {
  final List<PickedFile> calls = [];
  SendResult? next;
  Object? throwNext;

  /// When set, the call parks until the completer fires — holds a send
  /// mid-flight so progress ticks can be observed on a live row.
  Completer<SendResult>? gate;

  Future<SendResult> call(PickedFile file) async {
    calls.add(file);
    await gate?.future;
    final thrown = throwNext;
    if (thrown != null) {
      throwNext = null;
      throw thrown;
    }
    return next ??
        SendResult(status: SendStatus.sent, serverTs: 1700000000123);
  }
}
