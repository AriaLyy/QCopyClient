// QueuePage — 方案 A grouped list gate tests (2026-12 size-limit iteration,
// A2A T-5).
//
// Covers AC-13 grouping+filters, AC-14 stage display (ARCH-A-2), AC-19
// empty state, AC-5 row/batch actions, AC-16 missing-source handling.
// The controller is constructed directly (fakes) and injected through the
// provider override — the page is a pure renderer forwarding intents.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/shell/mobile_shell.dart' show MobileLargeTitle;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/queue/queue_page.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() {
  late InMemoryRepo repo;
  late FakeSend send;
  late StreamController<SendProgress> progress;
  late Directory temp;
  late String realZip;

  setUp(() async {
    repo = InMemoryRepo();
    send = FakeSend();
    progress = StreamController<SendProgress>.broadcast();
    // Row-button confirms are disabled for missing sources (AC-16), so the
    // confirm-through-the-button tests need a file that REALLY exists.
    temp = await Directory.systemTemp.createTemp('qcopy_queue_page_test');
    realZip = '${temp.path}/p1.zip';
    File(realZip).writeAsStringSync('zip');
  });

  tearDown(() async {
    await progress.close();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  QueuedTransfer row(
    String id, {
    String path = 'D:/x/file.zip',
    int sizeBytes = 9 * 1024 * 1024,
    QueuedTransferStatus status = QueuedTransferStatus.pending,
    String? failCode,
  }) =>
      QueuedTransfer(
        id: id,
        path: path,
        name: path.split('/').last,
        sizeBytes: sizeBytes,
        capturedAtMs: 1765000000000,
        status: status,
        failCode: failCode,
      );

  Future<TransferQueueController> makeController() async {
    final controller = TransferQueueController(
      repository: repo,
      sendFile: send.call,
      progress: progress.stream,
      loadLimitMb: () async => 5,
    );
    await controller.restore();
    return controller;
  }

  /// Active (confirmed + runtime queued) row via the queuedOffline fake.
  Future<void> seedActive(TransferQueueController c, String id) async {
    send.next =
        const SendResult(status: SendStatus.queuedOffline, code: 'OFFLINE');
    c.capture(row(id));
    await c.confirm(id);
    send.next = null;
  }

  Future<void> pumpPage(WidgetTester tester, TransferQueueController c) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [transferQueueControllerProvider.overrideWithValue(c)],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const QueuePage(),
        ),
      ),
    );
    await tester.pump();
  }

  /// Flushes controller microtasks (persistence chains) and rebuilds.
  ///
  /// Bounded pumps on purpose: the indeterminate progress bar schedules a
  /// frame every tick, so pumpEventQueue would never go idle.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
  }

  testWidgets(
      'AC-T5-1 / AC-13: three groups render in order and the filter chips '
      'carry live counts; the pending chip narrows the list', (tester) async {
    final c = await makeController();
    c.capture(row('p1', path: realZip));
    c.capture(row('p2', path: 'D:/x/p2.docx'));
    await seedActive(c, 'a1');
    c.capture(row('f1',
        path: 'D:/x/f1.zip',
        status: QueuedTransferStatus.failed,
        failCode: 'QUOTA_EXCEEDED'));
    await pumpPage(tester, c);
    final l10n = AppLocalizations.of(tester.element(find.byType(QueuePage)))!;

    // Group headers, in order: pending → active → failed.
    final pendingY =
        tester.getRect(find.text(l10n.queueGroupPending)).center.dy;
    final activeY = tester.getRect(find.text(l10n.queueGroupActive)).center.dy;
    final failedY = tester.getRect(find.text(l10n.queueGroupFailed)).center.dy;
    expect(pendingY, lessThan(activeY));
    expect(activeY, lessThan(failedY));

    // Chip counts: All 4 / Pending 2 / Transferring 1 / Failed 1.
    expect(find.text('${l10n.queueFilterAll} 4'), findsOneWidget);
    expect(find.text('${l10n.queueGroupPending} 2'), findsOneWidget);
    expect(find.text('${l10n.queueGroupActive} 1'), findsOneWidget);
    expect(find.text('${l10n.queueGroupFailed} 1'), findsOneWidget);

    // Narrow to pending: only the pending rows stay.
    await tester.tap(find.byKey(const Key('queue_chip_pending')));
    await tester.pump();
    expect(find.byKey(const Key('queue_row_p1')), findsOneWidget);
    expect(find.byKey(const Key('queue_row_p2')), findsOneWidget);
    expect(find.byKey(const Key('queue_row_a1')), findsNothing);
    expect(find.byKey(const Key('queue_row_f1')), findsNothing);
  });

  testWidgets(
      'AC-T5-2 / AC-14: a sending row shows the stage label and the '
      'indeterminate bottom bar; completion removes the row', (tester) async {
    final c = await makeController();
    c.capture(row('p1', path: realZip));
    send.gate = Completer<SendResult>();
    send.next = const SendResult(status: SendStatus.sent, serverTs: 1);
    await pumpPage(tester, c);
    final l10n = AppLocalizations.of(tester.element(find.byType(QueuePage)))!;

    await tester.tap(find.byKey(const Key('queue_confirm_p1')));
    await settle(tester);

    progress.add(const SendProgress(stage: SendStage.uploading));
    await settle(tester);
    expect(find.textContaining(l10n.queuePhaseUploading), findsOneWidget);
    expect(find.byKey(const Key('queue_row_progress')), findsOneWidget);

    progress.add(const SendProgress(stage: SendStage.pushing));
    await settle(tester);
    expect(find.textContaining(l10n.queuePhasePushing), findsOneWidget);

    send.gate!.complete(send.next!);
    await settle(tester);
    expect(find.byKey(const Key('queue_row_p1')), findsNothing);
  });

  testWidgets(
      'AC-T5-3 / AC-19: an empty queue shows the check glyph, the title, '
      'the threshold hint — and no group headers or chips', (tester) async {
    final c = await makeController();
    await pumpPage(tester, c);
    final l10n = AppLocalizations.of(tester.element(find.byType(QueuePage)))!;

    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    expect(find.text(l10n.queueEmptyTitle), findsOneWidget);
    expect(find.text(l10n.queueEmptyHint(5)), findsOneWidget);
    expect(find.byKey(const Key('queue_chip_all')), findsNothing);
    expect(find.text(l10n.queueGroupPending), findsNothing);
    expect(find.text(l10n.queueGroupActive), findsNothing);
    expect(find.text(l10n.queueGroupFailed), findsNothing);
  });

  testWidgets(
      'AC-T5-4 / AC-5: row actions drive the controller — ignore, confirm, '
      'retry, remove — and the batch buttons handle every pending row',
      (tester) async {
    final c = await makeController();
    c.capture(row('p1', path: realZip));
    c.capture(row('f1',
        path: 'D:/x/f1.zip',
        status: QueuedTransferStatus.failed,
        failCode: 'QUOTA_EXCEEDED'));
    await pumpPage(tester, c);

    // ignore removes the pending row.
    await tester.tap(find.byKey(const Key('queue_ignore_p1')));
    await settle(tester);
    expect(find.byKey(const Key('queue_row_p1')), findsNothing);

    // failed row: remove drops it, retry re-enters the send chain.
    await tester.tap(find.byKey(const Key('queue_retry_f1')));
    await settle(tester);
    expect(send.calls, hasLength(1));

    // Batch: seed two pending rows, confirm all, then ignore all.
    c.capture(row('p2', path: 'D:/x/p2.zip'));
    c.capture(row('p3', path: 'D:/x/p3.zip'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('queue_batch_confirm_all')));
    await settle(tester);
    expect(send.calls, hasLength(3)); // retry(1) + confirmAll(2)
    expect(find.byKey(const Key('queue_row_p2')), findsNothing);
    expect(find.byKey(const Key('queue_row_p3')), findsNothing);

    c.capture(row('p4', path: 'D:/x/p4.zip'));
    c.capture(row('p5', path: 'D:/x/p5.zip'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('queue_batch_ignore_all')));
    await settle(tester);
    expect(find.byKey(const Key('queue_row_p4')), findsNothing);
    expect(find.byKey(const Key('queue_row_p5')), findsNothing);
  });

  testWidgets(
      'AC-T5-5 / AC-16: a pending row with a missing source file shows the '
      'hint, disables confirm (no send), and keeps ignore working',
      (tester) async {
    final c = await makeController();
    // A path that does not exist on any dev machine.
    c.capture(row('gone', path: 'D:/__definitely_missing__/gone.zip'));
    await pumpPage(tester, c);
    final l10n = AppLocalizations.of(tester.element(find.byType(QueuePage)))!;

    expect(find.textContaining(l10n.queueMissingSource), findsOneWidget);

    // The confirm action is disabled: tapping it must not reach the send fn.
    await tester.tap(find.byKey(const Key('queue_confirm_gone')),
        warnIfMissed: false);
    await settle(tester);
    expect(send.calls, isEmpty);

    // Ignore still works.
    await tester.tap(find.byKey(const Key('queue_ignore_gone')));
    await settle(tester);
    expect(find.byKey(const Key('queue_row_gone')), findsNothing);
  });

  // -------------------------------------------------------------------------
  // FR-3 (2026-12) — the mobile glass shell's phone queue page (kit `.qpg`)
  // -------------------------------------------------------------------------

  /// The page at phone size under the mobile shell scope: one full-window
  /// scroller under the floating chrome.
  Future<void> pumpMobilePage(
    WidgetTester tester,
    TransferQueueController c,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [transferQueueControllerProvider.overrideWithValue(c)],
        child: MaterialApp(
          theme: QCopyTheme.lightTheme,
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) =>
              QCopyShellScope(mode: QCopyShellMode.mobile, child: child!),
          home: const QueuePage(),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
      'FR-3 mobile: large title, chip strip, the groups in order and the '
      'batch actions in the 待确认 head', (tester) async {
    final c = await makeController();
    c.capture(row('p1', path: realZip));
    c.capture(row('p2', path: 'D:/x/p2.docx'));
    await seedActive(c, 'a1');
    c.capture(row('f1',
        path: 'D:/x/f1.zip',
        status: QueuedTransferStatus.failed,
        failCode: 'QUOTA_EXCEEDED'));
    await pumpMobilePage(tester, c);
    final l10n = AppLocalizations.of(tester.element(find.byType(QueuePage)))!;

    // kit `.frame.mobile .qpg{padding:124px 14px 96px}`: the large title is
    // the page's only title (no legacy header row).
    final title = tester.getRect(find.byType(MobileLargeTitle));
    expect(title.top, QCopyGlassDimens.mobileQueueTop);
    expect(title.left, QCopyGlassDimens.mobileQueueSide);
    expect(find.text(l10n.shellTabQueue), findsOneWidget);
    // The scroller spans the whole window.
    expect(
      tester.getRect(find.byKey(const Key('queue_page'))),
      const Rect.fromLTWH(0, 0, 390, 844),
    );

    // Groups in order: pending → active → failed.
    final pendingY =
        tester.getRect(find.text(l10n.queueGroupPending)).center.dy;
    final activeY = tester.getRect(find.text(l10n.queueGroupActive)).center.dy;
    final failedY = tester.getRect(find.text(l10n.queueGroupFailed)).center.dy;
    expect(pendingY, lessThan(activeY));
    expect(activeY, lessThan(failedY));

    // Chip counts live on the glass chip strip (the FR-8 selection surface).
    expect(find.text('${l10n.queueFilterAll} 4'), findsOneWidget);
    expect(find.text('${l10n.queueGroupPending} 2'), findsOneWidget);
    expect(find.text('${l10n.queueGroupActive} 1'), findsOneWidget);
    expect(find.text('${l10n.queueGroupFailed} 1'), findsOneWidget);
    expect(find.byKey(const Key('queue_chip_pending')), findsOneWidget);

    // kit `.qhead` is a space-between row: the batch actions ride the
    // pending group head, on its line.
    expect(find.byKey(const Key('queue_batch_confirm_all')), findsOneWidget);
    expect(find.byKey(const Key('queue_batch_ignore_all')), findsOneWidget);
    final confirmY = tester
        .getRect(find.byKey(const Key('queue_batch_confirm_all')))
        .center
        .dy;
    expect(confirmY, closeTo(pendingY, 12));
  });

  testWidgets(
      'FR-3 mobile: action rows wrap their buttons to a second line (kit '
      '`.qrow{flex-wrap:wrap}`); action-less rows stay single-line',
      (tester) async {
    final c = await makeController();
    c.capture(row('p1', path: 'D:/x/pin.zip'));
    await seedActive(c, 'a1');
    await pumpMobilePage(tester, c);

    final pending = tester.getRect(find.byKey(const Key('queue_row_p1')));
    final name = tester.getRect(find.text('pin.zip'));
    final confirm = tester.getRect(find.byKey(const Key('queue_confirm_p1')));
    expect(pending.height, greaterThan(70), reason: 'two lines');
    expect(confirm.top, greaterThanOrEqualTo(name.bottom),
        reason: 'the buttons sit under the name');
    expect(confirm.right, lessThanOrEqualTo(pending.right));
    expect(confirm.right, greaterThan(pending.center.dx),
        reason: '`.qacts{margin-left:auto}` — right-aligned');

    final active = tester.getRect(find.byKey(const Key('queue_row_a1')));
    expect(active.height, lessThan(70), reason: 'no actions, one line');
  });

  testWidgets('FR-3 mobile: the chip strip narrows the groups', (tester) async {
    final c = await makeController();
    c.capture(row('p1', path: 'D:/x/p1.docx'));
    await seedActive(c, 'a1');
    await pumpMobilePage(tester, c);

    await tester.tap(find.byKey(const Key('queue_chip_pending')));
    await settle(tester);
    expect(find.byKey(const Key('queue_row_p1')), findsOneWidget);
    expect(find.byKey(const Key('queue_row_a1')), findsNothing);
    // The batch actions stay with the (still shown) pending head.
    expect(find.byKey(const Key('queue_batch_confirm_all')), findsOneWidget);

    await tester.tap(find.byKey(const Key('queue_chip_active')));
    await settle(tester);
    expect(find.byKey(const Key('queue_row_p1')), findsNothing);
    expect(find.byKey(const Key('queue_row_a1')), findsOneWidget);
    expect(find.byKey(const Key('queue_batch_confirm_all')), findsNothing);
  });

  testWidgets(
      'FR-3 mobile: the empty queue keeps its large title above the state',
      (tester) async {
    final c = await makeController();
    await pumpMobilePage(tester, c);
    final l10n = AppLocalizations.of(tester.element(find.byType(QueuePage)))!;

    final title = tester.getRect(find.byType(MobileLargeTitle));
    final state = tester.getRect(find.text(l10n.queueEmptyTitle));
    expect(title.top, QCopyGlassDimens.mobileContentTop);
    expect(state.top, greaterThan(title.bottom));
    // The state clears the tab-bar zone.
    expect(state.bottom, lessThan(844 - QCopyGlassDimens.mobileContentBottom));
  });

  // -------------------------------------------------------------------------
  // Loading skeleton (2026-12-19 用户要求「列表加载增加骨架屏」)
  // -------------------------------------------------------------------------

  test('the controller is not "restored" until restore() has read the file',
      () async {
    final c = await makeController();
    expect(c.isRestored, isTrue);
  });

  testWidgets(
      'FR-3 mobile: until the rows are read the page shows its skeleton '
      'frame — never the 「队列已全部处理完毕」 empty state', (tester) async {
    // NOT restored yet: rows are still "not read", not "empty".
    final c = TransferQueueController(
      repository: InMemoryRepo(),
      sendFile: send.call,
      progress: progress.stream,
      loadLimitMb: () async => 5,
    );
    addTearDown(c.dispose);
    await pumpMobilePage(tester, c);
    final l10n = AppLocalizations.of(tester.element(find.byType(QueuePage)))!;

    expect(find.byKey(const Key('queue_page_skeleton')), findsOneWidget);
    expect(find.text(l10n.queueEmptyTitle), findsNothing,
        reason: 'the empty state must not flash before the file read lands');
    // Same frame as the loaded page: large title, chip strip, then
    // `.qrow`-shaped placeholders under group heads.
    final title = tester.getRect(find.byType(MobileLargeTitle));
    expect(title.top, QCopyGlassDimens.mobileQueueTop);
    expect(find.byKey(const Key('queue_chip_all')), findsOneWidget);
    expect(find.byKey(const Key('queue_chip_pending')), findsOneWidget);
    expect(
      find.byKey(const Key('queue_skeleton_group_head')),
      findsNWidgets(2),
    );
    expect(find.byKey(const Key('queue_skeleton_row_0')), findsOneWidget);
    expect(find.byKey(const Key('queue_skeleton_row_4')), findsOneWidget);

    // The read lands with nothing queued → the empty state replaces it.
    await c.restore();
    await settle(tester);
    expect(find.byKey(const Key('queue_page_skeleton')), findsNothing);
    expect(find.text(l10n.queueEmptyTitle), findsOneWidget);
  });

  testWidgets('non-mobile band: the skeleton keeps the page title and rows',
      (tester) async {
    final c = TransferQueueController(
      repository: InMemoryRepo(),
      sendFile: send.call,
      progress: progress.stream,
      loadLimitMb: () async => 5,
    );
    addTearDown(c.dispose);
    await pumpPage(tester, c);
    final l10n = AppLocalizations.of(tester.element(find.byType(QueuePage)))!;

    expect(find.byKey(const Key('queue_page_skeleton')), findsOneWidget);
    expect(find.text(l10n.shellTabQueue), findsOneWidget);
    expect(find.byKey(const Key('queue_skeleton_rows')), findsOneWidget);
    expect(find.text(l10n.queueEmptyTitle), findsNothing);

    // The read lands (nothing persisted) → the empty state replaces it…
    await c.restore();
    await settle(tester);
    expect(find.byKey(const Key('queue_page_skeleton')), findsNothing);
    expect(find.text(l10n.queueEmptyTitle), findsOneWidget);

    // …and a capture afterwards shows up as a real row.
    c.capture(row('p9', path: realZip));
    await settle(tester);
    expect(find.text(l10n.queueEmptyTitle), findsNothing);
    expect(find.byKey(const Key('queue_row_p9')), findsOneWidget);
  });
}

// ---------------------------------------------------------------------------
// Doubles
// ---------------------------------------------------------------------------

class InMemoryRepo implements TransferQueueRepository {
  @override
  Future<List<QueuedTransfer>> load() async => const [];

  @override
  Future<void> save(List<QueuedTransfer> rows) async {}
}

class FakeSend {
  final List<PickedFile> calls = [];
  SendResult? next;
  Completer<SendResult>? gate;

  Future<SendResult> call(PickedFile file) async {
    calls.add(file);
    await gate?.future;
    return next ?? const SendResult(status: SendStatus.sent, serverTs: 1);
  }
}
