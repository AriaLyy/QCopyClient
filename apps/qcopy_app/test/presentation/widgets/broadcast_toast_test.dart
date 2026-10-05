// T-34 (AC-T34-1): the foreground light toast — bottom-right card, 1.5s
// auto-dismiss, closable, and silent for background receipts (UI §2.4).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/broadcast_toast.dart';
import 'package:qcopy_app/services/mobile_broadcast_service.dart';

Future<void> _pumpHost(
  WidgetTester tester, {
  required Stream<BroadcastOutcome> stream,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        broadcastToastEventsProvider.overrideWith((ref) => stream),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: BroadcastToastHost(child: SizedBox.shrink())),
      ),
    ),
  );
  // One more frame: the scripted stream events land as microtasks after the
  // first build, so the toast's setState needs this pump to render.
  await tester.pump();
}

void main() {
  testWidgets('shows the text receipt label in the bottom-right toast',
      (tester) async {
    await _pumpHost(
      tester,
      stream: Stream<BroadcastOutcome>.fromIterable([
        BroadcastTextWritten(
            hash: 'h', foreground: true, preview: 'hello'),
      ]),
    );

    expect(find.text('Text received'), findsOneWidget);
    final align = tester.widget<Align>(find.byType(Align).first);
    expect(align.alignment, Alignment.bottomRight);
  });

  testWidgets('shows the image receipt label', (tester) async {
    await _pumpHost(
      tester,
      stream: Stream<BroadcastOutcome>.fromIterable([
        BroadcastImageReceived(hash: 'h', foreground: true),
      ]),
    );

    expect(find.text('Image received'), findsOneWidget);
  });

  testWidgets('auto-dismisses after 1.5s', (tester) async {
    await _pumpHost(
      tester,
      stream: Stream<BroadcastOutcome>.fromIterable([
        BroadcastTextWritten(hash: 'h', foreground: true, preview: 'x'),
      ]),
    );
    expect(find.text('Text received'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1600));

    expect(find.text('Text received'), findsNothing);
  });

  testWidgets('the close button dismisses immediately', (tester) async {
    await _pumpHost(
      tester,
      stream: Stream<BroadcastOutcome>.fromIterable([
        BroadcastImageReceived(hash: 'h', foreground: true),
      ]),
    );

    await tester.tap(find.byType(IconButton));
    await tester.pump();

    expect(find.text('Image received'), findsNothing);
  });

  testWidgets('background receipts never toast (UI §2.4)', (tester) async {
    await _pumpHost(
      tester,
      stream: Stream<BroadcastOutcome>.fromIterable([
        BroadcastTextWritten(hash: 'h', foreground: false, preview: 'x'),
        BroadcastImageReceived(hash: 'h2', foreground: false),
      ]),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Text received'), findsNothing);
    expect(find.text('Image received'), findsNothing);
  });
}
