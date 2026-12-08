// CaptureBannerLayer — cross-page banner gate tests (2026-12 size-limit
// iteration, A2A T-7).
//
// Covers AC-T7-1 (AC-2: banner with name/size/前往确认 on a non-queue page,
// tap pushes the queue route), E11 (queue page never shows it), A-8 (the
// switch off disables the layer entirely) and 稍后 dismissal.
library;


import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/capture_banner.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

void main() {
  late MemRepo repo;
  late TransferQueueController controller;

  setUp(() async {
    repo = MemRepo();
    controller = TransferQueueController(
      repository: repo,
      sendFile: (_) async => const SendResult(status: SendStatus.sent, serverTs: 1),
      loadLimitMb: () async => 5,
    );
    await controller.restore();
    NavigatorObserverSpy.pushedNames.clear();
  });

  tearDown(() => controller.dispose());

  QueuedTransfer row({String path = 'D:/x/big.zip'}) => QueuedTransfer(
        id: 'big',
        path: path,
        name: path.split('/').last,
        sizeBytes: 14900000, // ~14.8MB, PRD AC-2 example
        capturedAtMs: 1,
        status: QueuedTransferStatus.pending,
      );

  Future<void> pumpLayer(
    WidgetTester tester, {
    required String? Function() topRoute,
    List<Override> overrides = const [],
  }) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transferQueueControllerProvider.overrideWithValue(controller),
          ...overrides,
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [NavigatorObserverSpy()],
          home: Stack(
            children: [
              // A queue-route look-alike so the 前往确认 push lands on a
              // named route the observer can spy.
              Navigator(
                key: navigatorKey,
                observers: [NavigatorObserverSpy()],
                onGenerateRoute: (settings) => MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => const Scaffold(body: SizedBox.shrink()),
                ),
              ),
              CaptureBannerLayer(
                topRouteName: topRoute,
                navigatorKey: navigatorKey,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
  }

  void fireCapture() {
    // Fire-and-forget on purpose: the production sink semantics.
    controller.capture(row());
  }

  testWidgets(
      'AC-T7-1 / AC-2: a capture on a non-queue page shows the banner with '
      'name+size and 前往确认, and the action pushes the queue route',
      (tester) async {
    await pumpLayer(tester, topRoute: () => Routes.assistant);
    final l10n = AppLocalizations.of(
        tester.element(find.byType(CaptureBannerLayer)))!;

    expect(find.byKey(const Key('capture_banner')), findsNothing);
    fireCapture();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.byKey(const Key('capture_banner')), findsOneWidget);
    expect(
      find.textContaining('big.zip'),
      findsOneWidget,
      reason: 'banner body carries the file name',
    );
    expect(find.textContaining('14.2'), findsOneWidget,
        reason: 'banner body carries the size');
    expect(find.text(l10n.queueBannerGoToConfirm), findsOneWidget);
    expect(find.text(l10n.queueBannerLater), findsOneWidget);

    await tester.tap(find.byKey(const Key('capture_banner_go')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(NavigatorObserverSpy.pushedNames, contains(Routes.transferQueue));
  });

  testWidgets(
      'E11: on the queue page itself the banner never appears', (tester) async {
    await pumpLayer(tester, topRoute: () => Routes.transferQueue);

    fireCapture();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.byKey(const Key('capture_banner')), findsNothing);
  });

  testWidgets(
      'A-8: with the banner switch off the layer stays silent even off the '
      'queue page', (tester) async {
    await pumpLayer(
      tester,
      topRoute: () => Routes.assistant,
      overrides: [captureBannerEnabledProvider.overrideWith((ref) => false)],
    );

    fireCapture();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.byKey(const Key('capture_banner')), findsNothing);
  });

  testWidgets('稍后 dismisses the banner', (tester) async {
    await pumpLayer(tester, topRoute: () => Routes.assistant);

    fireCapture();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byKey(const Key('capture_banner')), findsOneWidget);

    await tester.tap(find.byKey(const Key('capture_banner_later')));
    await tester.pump();
    expect(find.byKey(const Key('capture_banner')), findsNothing);
  });
}

// ---------------------------------------------------------------------------
// Doubles
// ---------------------------------------------------------------------------

/// Records every pushed route NAME across the test run.
class NavigatorObserverSpy extends NavigatorObserver {
  static final List<String?> pushedNames = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushedNames.add(route.settings.name);
  }
}

class MemRepo implements TransferQueueRepository {
  @override
  Future<List<QueuedTransfer>> load() async => const [];

  @override
  Future<void> save(List<QueuedTransfer> rows) async {}
}
