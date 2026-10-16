// A4 sending-partition rows: the WeChat-style file card with a circular
// upload progress ring.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart' show SendStage;
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_sending_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

void main() {
  Future<void> pumpSections(
    WidgetTester tester,
    List<SendQueueEntry> entries, {
    ValueChanged<String>? onRetry,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ListView(
            children: [
              AssistantSendingSection(
                entries: entries,
                onRetry: onRetry ?? (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  CircularProgressIndicator ringOf(WidgetTester tester, String id) =>
      tester.widget<CircularProgressIndicator>(
        find.byKey(Key('sending_progress_$id')),
      );

  testWidgets(
      'an uploading entry renders the WeChat-style card: ring with '
      'the percent inside, filename and size', (tester) async {
    await pumpSections(tester, const [
      SendQueueEntry(
        id: 'send-1',
        label: 'big.bin',
        status: SendEntryStatus.active,
        stage: SendStage.uploading,
        fraction: 0.42,
        totalBytes: 2048,
      ),
    ]);

    expect(find.text('big.bin'), findsOneWidget);
    expect(find.text('2 KB · …'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(ringOf(tester, 'send-1').value, 0.42);
    // The old linear bar is gone (the ring replaced it).
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets(
      'an active entry without a fraction renders an indeterminate '
      'ring and no percent text', (tester) async {
    await pumpSections(tester, const [
      SendQueueEntry(
        id: 'send-2',
        label: 'note.txt',
        status: SendEntryStatus.active,
        stage: SendStage.pushing,
      ),
    ]);

    expect(ringOf(tester, 'send-2').value, isNull);
    expect(find.textContaining('%'), findsNothing);
    // No size known for a text send — the line carries the state only.
    expect(find.text('…'), findsOneWidget);
  });

  testWidgets('a failed entry keeps the retry affordance (no ring)',
      (tester) async {
    String? retried;
    await pumpSections(
      tester,
      const [
        SendQueueEntry(
          id: 'send-3',
          label: 'movie.mp4',
          status: SendEntryStatus.failed,
          errorCode: 'QUOTA_EXCEEDED',
        ),
      ],
      onRetry: (id) => retried = id,
    );

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('QUOTA_EXCEEDED'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);

    await tester.tap(find.text('Retry'));
    expect(retried, 'send-3');
  });

  testWidgets('a queued-offline entry shows the queue glyph', (tester) async {
    await pumpSections(tester, const [
      SendQueueEntry(
        id: 'send-4',
        label: 'later.txt',
        status: SendEntryStatus.queuedOffline,
      ),
    ]);

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.cloud_queue), findsOneWidget);
    expect(find.textContaining('Queued'), findsOneWidget);
  });
}
