// T-34 (AC-T34-5): the A12 missed-files banner renders from
// missedFilesBannerProvider and its actions behave (view clears, enable
// re-requests the permission).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/di/broadcast_providers.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/widgets/missed_files_banner.dart';
import 'package:qcopy_mobile/services/mobile_broadcast_service.dart';

MissedFilesBannerState _stateWith(int count) {
  var state = MissedFilesBannerState.empty;
  for (var i = 0; i < count; i++) {
    state = state.append(
        MissedFileEntry(filename: 'file-$i.txt', size: 10, storageKey: 'k$i'));
  }
  return state;
}

Future<void> _pumpBanner(
  WidgetTester tester, {
  required ProviderContainer container,
  MissedFilesBannerState state = MissedFilesBannerState.empty,
}) async {
  // Seed the provider BEFORE the first build (no during-build mutation).
  container.read(missedFilesBannerProvider.notifier).state = state;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: MissedFilesBanner()),
      ),
    ),
  );
}

void main() {
  testWidgets('renders nothing while no files were missed', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await _pumpBanner(tester, container: container);

    expect(find.byType(MissedFilesBanner), findsOneWidget);
    expect(find.byIcon(Icons.notifications_off_outlined), findsNothing);
    expect(find.textContaining('new files'), findsNothing);
  });

  testWidgets('renders the missed count with view and enable actions (A12)',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await _pumpBanner(tester, container: container, state: _stateWith(3));

    expect(
      find.text('3 new files are kept here while notifications are off'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'View'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Turn on notifications'),
        findsOneWidget);
  });

  testWidgets('the view action acknowledges and clears the banner state',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await _pumpBanner(tester, container: container, state: _stateWith(2));
    await tester.tap(find.widgetWithText(TextButton, 'View'));
    await tester.pumpAndSettle();

    expect(container.read(missedFilesBannerProvider).count, 0);
    expect(find.textContaining('new files'), findsNothing);
  });

  testWidgets('the enable action re-requests the notification permission',
      (tester) async {
    var requests = 0;
    final container = ProviderContainer(overrides: [
      requestNotificationsProvider.overrideWithValue(() async => requests++),
    ]);
    addTearDown(container.dispose);

    await _pumpBanner(tester, container: container, state: _stateWith(1));
    await tester.tap(find.widgetWithText(TextButton, 'Turn on notifications'));
    await tester.pumpAndSettle();

    expect(requests, 1);
  });
}
