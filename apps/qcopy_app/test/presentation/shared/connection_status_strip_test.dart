// T-31 (AC-T31-2 / M-F06): the 3-state connection status strip and its
// detail bottom drawer.
library;

import 'dart:async';
import 'dart:ui' show SemanticsFlag;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _Harness {
  _Harness(this.tester, this.controller);

  final WidgetTester tester;
  final StreamController<ConnectionStatus> controller;

  Future<void> pumpStatus(ConnectionStatus status) async {
    controller.add(status);
    // Two frames: one for the broadcast delivery microtask, one for the
    // provider-triggered rebuild (same convention as broadcast_toast_test).
    await tester.pump();
    await tester.pump();
  }
}

Future<_Harness> _pumpHost(
  WidgetTester tester, {
  ConnectionDetail detail = const ConnectionDetail(),
  VoidCallback? onRetry,
  VoidCallback? onRepair,
  bool dot = false,
}) async {
  final controller = StreamController<ConnectionStatus>.broadcast();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        connectionStatusStreamProvider.overrideWithValue(controller.stream),
        connectionDetailProvider.overrideWithValue(detail),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: dot
              ? ConnectionStatusDot(
                  onRetry: onRetry ?? () {},
                  onRepair: onRepair ?? () {},
                )
              : ConnectionStatusStrip(
                  onRetry: onRetry ?? () {},
                  onRepair: onRepair ?? () {},
                ),
        ),
      ),
    ),
  );
  await tester.pump();
  return _Harness(tester, controller);
}

/// The color of the status dot.
Color dotColor(WidgetTester tester) {
  final container =
      tester.widget<Container>(find.byKey(const Key('connection_dot')));
  return (container.decoration! as BoxDecoration).color!;
}

void main() {
  group('AC-T31-2 ConnectionStatusStrip', () {
    testWidgets('online: green dot + online label, 36dp tall', (tester) async {
      final host = await _pumpHost(tester);
      addTearDown(host.controller.close);
      await host.pumpStatus(
        const ConnectionStatus(state: ConnectionState.online),
      );

      expect(find.textContaining('Connected'), findsOneWidget);
      expect(dotColor(tester), QCopyColors.statusOnlineLight);

      final strip =
          tester.widget<SizedBox>(find.byKey(const Key('connection_strip')));
      expect(strip.height, QCopyCompactDimens.statusStripHeight);
    });

    testWidgets('reconnecting: yellow dot + retry countdown', (tester) async {
      final host = await _pumpHost(tester);
      addTearDown(host.controller.close);
      await host.pumpStatus(const ConnectionStatus(
        state: ConnectionState.reconnecting,
        reconnectAttempt: 3,
        secondsToNextRetry: 8,
      ));

      expect(find.textContaining('Reconnecting'), findsOneWidget);
      // reconnectAttempt is zero-based; the label shows the human count (4).
      expect(find.textContaining('4'), findsWidgets);
      expect(find.textContaining('8'), findsWidgets);
      expect(dotColor(tester), QCopyColors.statusReconnectingLight);
    });

    testWidgets('offline and needsPairing both render the offline visual',
        (tester) async {
      final host = await _pumpHost(tester);
      addTearDown(host.controller.close);

      await host.pumpStatus(const ConnectionStatus.offline());
      expect(find.textContaining('Offline'), findsOneWidget);
      expect(dotColor(tester), QCopyColors.statusOfflineLight);

      await host.pumpStatus(
        const ConnectionStatus(state: ConnectionState.needsPairing),
      );
      expect(find.textContaining('Offline'), findsOneWidget);
      expect(dotColor(tester), QCopyColors.statusOfflineLight);
    });

    testWidgets('tap opens the detail drawer with hub/device/queue rows',
        (tester) async {
      final host = await _pumpHost(
        tester,
        detail: const ConnectionDetail(
          hubAddress: '192.168.1.20:8443',
          deviceId: 'device-9f',
          queuedCount: 2,
        ),
      );
      addTearDown(host.controller.close);

      await tester.tap(find.byKey(const Key('connection_strip')));
      await tester.pumpAndSettle();

      expect(find.text('Connection details'), findsOneWidget);
      expect(find.text('192.168.1.20:8443'), findsOneWidget);
      expect(find.text('device-9f'), findsOneWidget);
      expect(find.text('2 items queued'), findsOneWidget);
      expect(find.text('Retry now'), findsOneWidget);
      expect(find.text('Re-pair'), findsOneWidget);
    });

    testWidgets('drawer actions fire callbacks and close dismisses',
        (tester) async {
      var retries = 0;
      var repairs = 0;
      final host = await _pumpHost(
        tester,
        onRetry: () => retries++,
        onRepair: () => repairs++,
      );
      addTearDown(host.controller.close);

      await tester.tap(find.byKey(const Key('connection_strip')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Retry now'));
      await tester.pumpAndSettle();
      expect(retries, 1);

      await tester.tap(find.text('Re-pair'));
      await tester.pumpAndSettle();
      expect(repairs, 1);

      await tester.tap(find.byKey(const Key('connection_strip')));
      await tester.pumpAndSettle();
      // The sheet is capped below the full content height — scroll the
      // trailing Close button into view before tapping.
      await tester.scrollUntilVisible(
        find.text('Close'),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Connection details'), findsNothing);
    });

    testWidgets('missing detail values render em-dash placeholders',
        (tester) async {
      final host = await _pumpHost(tester);
      addTearDown(host.controller.close);

      await tester.tap(find.byKey(const Key('connection_strip')));
      await tester.pumpAndSettle();

      expect(find.text('—'), findsNWidgets(3));
    });

    testWidgets(
        'close action is content-sized and centered — not a stretched '
        'full-width band', (tester) async {
      final host = await _pumpHost(tester);
      addTearDown(host.controller.close);

      await tester.tap(find.byKey(const Key('connection_strip')));
      await tester.pumpAndSettle();

      final filled = tester.getRect(find.byType(FilledButton));
      final close = tester.getRect(find.ancestor(
        of: find.text('Close'),
        matching: find.byType(TextButton),
      ));
      expect(close.width, lessThan(filled.width / 2));
      // Horizontally centered on the same axis as the full-width actions.
      expect((close.center.dx - filled.center.dx).abs(), lessThan(8));
    });

    testWidgets('long hub/device facts wrap on a narrow window — no overflow',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final host = await _pumpHost(
        tester,
        detail: const ConnectionDetail(
          hubAddress: 'qcopy-0522515de6180f0f.local:9443',
          deviceId: '6595b1ea-1bba-4e89-af56-00bbab0021a3',
          queuedCount: 2,
        ),
      );
      addTearDown(host.controller.close);

      await tester.tap(find.byKey(const Key('connection_strip')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('qcopy-0522515de6180f0f.local:9443'), findsOneWidget);
    });

    testWidgets(
        'AC-a11y (PRD §5): state changes are announced — '
        'the current state is a live region', (tester) async {
      final handle = tester.ensureSemantics();
      final host = await _pumpHost(tester);
      addTearDown(host.controller.close);

      await host.pumpStatus(
        const ConnectionStatus(state: ConnectionState.online),
      );

      // The state text node carries the live-region flag, so TalkBack /
      // VoiceOver announce every online → reconnecting → offline change.
      final stateNode = tester.getSemantics(
        find.bySemanticsLabel(RegExp('Connected')),
      );
      expect(stateNode.hasFlag(SemanticsFlag.isLiveRegion), isTrue);
      handle.dispose();
    });
  });

  group('ConnectionStatusDot (TitleBar variant)', () {
    Color dotColorOf(WidgetTester tester) {
      final box = tester.widget<AnimatedContainer>(
          find.byKey(const Key('titlebar_status_dot')));
      return (box.decoration! as BoxDecoration).color!;
    }

    testWidgets(
        'renders only the dot — no label row, no strip — and the '
        'colour tracks the state', (tester) async {
      final host = await _pumpHost(tester, dot: true);
      addTearDown(host.controller.close);

      expect(find.byKey(const Key('connection_strip')), findsNothing);

      await host.pumpStatus(
        const ConnectionStatus(state: ConnectionState.online),
      );
      expect(dotColorOf(tester), QCopyColors.statusOnlineLight);

      await host.pumpStatus(const ConnectionStatus.offline());
      expect(dotColorOf(tester), QCopyColors.statusOfflineLight);
    });

    testWidgets('tap opens the same detail drawer (retry / re-pair)',
        (tester) async {
      final host = await _pumpHost(tester, dot: true);
      addTearDown(host.controller.close);

      await tester.tap(find.byKey(const Key('connection_dot_button')));
      await tester.pumpAndSettle();

      expect(find.text('Connection details'), findsOneWidget);
      expect(find.text('Retry now'), findsOneWidget);
      expect(find.text('Re-pair'), findsOneWidget);
    });

    testWidgets(
        'AC-a11y (PRD §5): the dot is a live region carrying the '
        'state label', (tester) async {
      final handle = tester.ensureSemantics();
      final host = await _pumpHost(tester, dot: true);
      addTearDown(host.controller.close);

      await host.pumpStatus(
        const ConnectionStatus(state: ConnectionState.online),
      );

      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp('Connected')),
      );
      expect(node.hasFlag(SemanticsFlag.isLiveRegion), isTrue);
      expect(node.hasFlag(SemanticsFlag.isButton), isTrue);
      handle.dispose();
    });
  });

  group('ConnectionStatusChip (T-10 title bar variant)', () {
    // Production mount: the chip is rendered by the shell at the
    // MaterialApp.builder layer — ABOVE the Navigator the key points to.
    // Tapping must open the sheet from a context below the Navigator
    // (navigatorKey.currentContext), not from the chip's own context,
    // or Navigator.of throws.
    Future<void> pumpChipAtBuilderLayer(
      WidgetTester tester, {
      required GlobalKey<NavigatorState> navigatorKey,
    }) async {
      final controller = StreamController<ConnectionStatus>.broadcast();
      addTearDown(controller.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            connectionStatusStreamProvider.overrideWithValue(controller.stream),
            connectionDetailProvider.overrideWithValue(
              const ConnectionDetail(hubAddress: '192.168.1.20:8443'),
            ),
          ],
          child: MaterialApp(
            navigatorKey: navigatorKey,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SizedBox.shrink()),
            builder: (context, child) => Material(
              // The shell provides the Material ancestor at this layer
              // (GlassTitleBar carries its own) — mirror it here.
              color: Colors.transparent,
              child: Column(
                children: [
                  ConnectionStatusChip(
                    navigatorKey: navigatorKey,
                    onRetry: () {},
                    onRepair: () {},
                  ),
                  Expanded(child: child!),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('tap opens the detail sheet from the navigator context',
        (tester) async {
      await pumpChipAtBuilderLayer(
        tester,
        navigatorKey: GlobalKey<NavigatorState>(),
      );

      await tester.tap(find.byType(ConnectionStatusChip));
      await tester.pumpAndSettle();

      expect(find.text('Connection details'), findsOneWidget);
      expect(find.text('192.168.1.20:8443'), findsOneWidget);
    });
  });
}
