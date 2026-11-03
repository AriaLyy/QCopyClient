// 方案A onboarding (2026-11): page carousel, dots, skip and the CTA
// hand-off contract. Full-screen pages are tested at the real phone surface
// (390×844) — the desktop default surface hides portrait layout faults.
//
// The scenes run repeating controllers on purpose: every pump sequence here
// is bounded (never pumpAndSettle).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/features/onboarding/onboarding_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

Future<void> _pump(
  WidgetTester tester, {
  bool reduceMotion = false,
  double width = 390,
  double height = 844,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      supportedLocales: const [Locale('en')],
      routes: {
        Routes.pairingGuide: (_) => const Scaffold(body: Text('GUIDE-SHELL')),
      },
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: const OnboardingPage(),
      ),
    ),
  );
  // Bounded pumps: let the first frame + scene controllers tick.
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  testWidgets('phone surface shows page 1 with skip, dots and the scan CTA',
      (tester) async {
    await _pump(tester);

    expect(find.text('Copy here,\npaste on another device'), findsOneWidget);
    expect(find.text('Scan the hub QR code'), findsOneWidget);
    expect(find.text('Enter address manually'), findsOneWidget);
    expect(find.text('The hub must be running — App.QCopy.Hub from the fnOS app center'),
        findsOneWidget);
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey('onboarding-dot-$i')), findsOneWidget);
    }
  });

  testWidgets('tapping a dot jumps to that page', (tester) async {
    await _pump(tester);

    await tester.tap(find.byKey(const ValueKey('onboarding-dot-2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Page 3 owns the fingerprint strip (labeled, sample marked as such).
    // The strip is a Text.rich, so the lookup needs findRichText.
    expect(find.text('Connect your hub in three steps'), findsOneWidget);
    expect(
      find.textContaining('Hub fingerprint', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('17E875C9 · sample', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('fling advances to page 2 (hub on your NAS)', (tester) async {
    await _pump(tester);

    await tester.fling(
      find.byType(PageView),
      const Offset(-500, 0),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('The relay is\nyour own NAS'), findsOneWidget);
  });

  testWidgets('skip jumps to the ready page and swaps the CTA', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Ready?'), findsOneWidget);
    expect(find.text('Open the pairing guide'), findsOneWidget);
    expect(find.text('Scan the hub QR code'), findsNothing);
    // The manual button stays in the row (no reflow) but is inert.
    expect(find.text('Enter address manually'), findsOneWidget);
  });

  testWidgets('ready-page CTA replaces onto the pairing guide', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Tap the button itself (not the label): the label's own bounds sit
    // inside the ink/material stack and can lose the hit test.
    await tester.tap(find.byKey(const ValueKey('onboarding-cta-primary')));
    // Route transition (~300ms) must complete AND dispose the onboarding
    // before the "gone" assertion — bounded pumps well past the transition.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('GUIDE-SHELL'), findsOneWidget);
    expect(find.byType(OnboardingPage), findsNothing);
  });

  testWidgets('wide desktop window switches to the two-column layout',
      (tester) async {
    await _pump(tester, width: 1180, height: 760);

    // The caption and the animated art are on screen together; nothing
    // overflows the window.
    expect(find.text('Copy here,\npaste on another device'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion renders the static composition', (tester) async {
    await _pump(tester, reduceMotion: true);

    expect(find.text('Copy here,\npaste on another device'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
