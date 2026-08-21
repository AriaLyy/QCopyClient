// T-29 (AC-T29-3 foreground feedback): SnackBar presentation tests.
//
// Seam under test: SnackBarShareFeedback — the FOREGROUND half of PM decision ①
// (progress SnackBar → success/fail SnackBar with a retry action). Widget
// tests drive the real ScaffoldMessengerState through its GlobalKey, so the
// assertions see exactly what the user sees.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/presentation/shared/share_snackbar_feedback.dart';

Widget _host(GlobalKey<ScaffoldMessengerState> key) {
  return MaterialApp(
    scaffoldMessengerKey: key,
    home: const Scaffold(body: SizedBox.shrink()),
  );
}

void main() {
  group('AC-T29-3 SnackBarShareFeedback (foreground)', () {
    testWidgets('showProgress surfaces the title as a SnackBar', (tester) async {
      final key = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(_host(key));
      final feedback = SnackBarShareFeedback(messengerKey: key, retryLabel: 'RETRY');

      feedback.showProgress('SENDING', null);
      await tester.pump();

      expect(find.text('SENDING'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('complete replaces the progress bar with the summary',
        (tester) async {
      final key = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(_host(key));
      final feedback = SnackBarShareFeedback(messengerKey: key, retryLabel: 'RETRY');

      feedback.showProgress('SENDING', null);
      await tester.pump();
      feedback.complete('SENT');
      await tester.pump();

      expect(find.text('SENT'), findsOneWidget);
      expect(find.text('SENDING'), findsNothing,
          reason: 'the terminal state replaces the progress surface');
    });

    testWidgets('fail shows the reason with a retry action that re-sends',
        (tester) async {
      final key = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(_host(key));
      final feedback = SnackBarShareFeedback(messengerKey: key, retryLabel: 'RETRY');
      var retries = 0;

      feedback.showProgress('SENDING', null);
      await tester.pump();
      feedback.fail('FAILED (QUOTA_EXCEEDED)', onRetry: () => retries++);
      await tester.pump();

      expect(find.text('FAILED (QUOTA_EXCEEDED)'), findsOneWidget);
      expect(find.text('RETRY'), findsOneWidget);

      // Wait out the entrance animation so the action is hittable.
      await tester.pumpAndSettle();
      await tester.tap(find.text('RETRY'));
      await tester.pump();

      expect(retries, 1, reason: 'tapping the action must trigger onRetry');
    });

    testWidgets('calls before the messenger mounts are silent no-ops',
        (tester) async {
      final key = GlobalKey<ScaffoldMessengerState>();
      final feedback = SnackBarShareFeedback(messengerKey: key, retryLabel: 'RETRY');

      // No widget pumped: currentState is null and nothing may throw.
      feedback.showProgress('SENDING', null);
      feedback.complete('SENT');
      feedback.fail('FAILED', onRetry: () {});

      expect(key.currentState, isNull);
    });
  });
}
