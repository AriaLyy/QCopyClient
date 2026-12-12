// The connection status card's manual retry action (2026-12 手动重试连接).
//
// The card is the diagnostic view of the connection state; when the session
// is offline or mid-backoff it must offer a one-tap retry that reaches the
// session's retryNow (via connectionRetryProvider, overridable with a spy).
// online / needsPairing / no-hub-address states hide the action.
library;

import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/settings/widgets/connection_status_card.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

Future<StreamController<ConnectionStatus>> _pumpCard(
  WidgetTester tester, {
  required ConnectionDetail detail,
  required VoidCallback onRetry,
}) async {
  final controller = StreamController<ConnectionStatus>.broadcast();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        connectionStatusStreamProvider.overrideWithValue(controller.stream),
        connectionDetailProvider.overrideWithValue(detail),
        connectionRetryProvider.overrideWithValue(onRetry),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: ConnectionStatusCard()),
      ),
    ),
  );
  await tester.pump();
  return controller;
}

/// Feeds a status snapshot and settles the broadcast → rebuild frames.
Future<void> _pumpStatus(
  WidgetTester tester,
  StreamController<ConnectionStatus> controller,
  ConnectionStatus status,
) async {
  controller.add(status);
  await tester.pump();
  await tester.pump();
}

void main() {
  const pairedDetail = ConnectionDetail(
    hubAddress: 'qcopy-hub.local:9443',
    deviceId: '58e4a256',
    queuedCount: 19,
  );

  testWidgets('offline with a hub address: retry button dials the spy',
      (tester) async {
    var retries = 0;
    final controller = await _pumpCard(
      tester,
      detail: pairedDetail,
      onRetry: () => retries++,
    );
    addTearDown(controller.close);
    await _pumpStatus(
        tester, controller, const ConnectionStatus.offline());

    final button = find.byKey(const Key('status_retry_button'));
    expect(button, findsOneWidget);
    // Test locale resolves to en (same as the strip tests).
    expect(find.text('Retry now'), findsOneWidget);

    await tester.tap(button);
    expect(retries, 1, reason: 'the tap reaches the session retry trigger');
  });

  testWidgets('reconnecting (mid-backoff): retry button is offered too',
      (tester) async {
    final controller = await _pumpCard(
      tester,
      detail: pairedDetail,
      onRetry: () {},
    );
    addTearDown(controller.close);
    await _pumpStatus(
        tester, controller, const ConnectionStatus(state: ConnectionState.reconnecting, reconnectAttempt: 6, secondsToNextRetry: 42));

    expect(find.byKey(const Key('status_retry_button')), findsOneWidget,
        reason: 'a manual retry skips the up-to-60s backoff wait');
  });

  testWidgets('online: no retry button', (tester) async {
    final controller = await _pumpCard(
      tester,
      detail: pairedDetail,
      onRetry: () {},
    );
    addTearDown(controller.close);
    await _pumpStatus(
        tester, controller, const ConnectionStatus(state: ConnectionState.online));

    expect(find.byKey(const Key('status_retry_button')), findsNothing);
  });

  testWidgets('needsPairing: no retry button (re-pair is the way out)',
      (tester) async {
    final controller = await _pumpCard(
      tester,
      detail: pairedDetail,
      onRetry: () {},
    );
    addTearDown(controller.close);
    await _pumpStatus(tester, controller,
        const ConnectionStatus(state: ConnectionState.needsPairing));

    expect(find.byKey(const Key('status_retry_button')), findsNothing);
  });

  testWidgets('offline without a hub address (unpaired graph): no button',
      (tester) async {
    final controller = await _pumpCard(
      tester,
      detail: const ConnectionDetail(),
      onRetry: () {},
    );
    addTearDown(controller.close);
    await _pumpStatus(
        tester, controller, const ConnectionStatus.offline());

    expect(find.byKey(const Key('status_retry_button')), findsNothing,
        reason: 'nothing to dial before pairing');
  });
}
