// T-25 (AC-T25-2): the route table must expose all five destinations from
// UI design §2.1 — /assistant, /settings, /pairing, /pairing/manual, /revoked —
// and each must be navigable to a real page. In-page affordances (settings
// gear, manual-entry button, re-pair button) must navigate for real too.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/presentation/app.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_page.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/manual/manual_pairing_page.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/pairing_page.dart';
import 'package:qcopy_mobile/presentation/pages/revoked/revoked_page.dart';
import 'package:qcopy_mobile/presentation/pages/settings/settings_page.dart';
import 'package:qcopy_mobile/presentation/routes.dart';
import 'package:qcopy_mobile/presentation/startup_gate.dart';

Widget _bootApp() {
  return ProviderScope(
    overrides: [
      // Land on /assistant so the smoke test starts from the home route.
      needsPairingProvider.overrideWith((ref) async => false),
    ],
    child: const QCopyMobileApp(),
  );
}

Future<NavigatorState> _pumpHome(WidgetTester tester) async {
  await tester.pumpWidget(_bootApp());
  await tester.pumpAndSettle();
  expect(find.byType(AssistantPage), findsOneWidget);
  return tester.state(find.byType(Navigator).first);
}

void main() {
  testWidgets('every route in the table navigates to its page', (tester) async {
    final navigator = await _pumpHome(tester);

    final destinations = <String, Type>{
      Routes.settings: SettingsPage,
      Routes.pairing: PairingPage,
      Routes.pairingManual: ManualPairingPage,
      Routes.revoked: RevokedPage,
    };

    for (final entry in destinations.entries) {
      // NOTE: do not await the push future — it completes only when the
      // route is popped, which happens below.
      navigator.pushNamed(entry.key);
      await tester.pumpAndSettle();
      expect(find.byType(entry.value), findsOneWidget,
          reason: '${entry.key} must navigate to ${entry.value}');
      navigator.pop();
      await tester.pumpAndSettle();
    }

    // /assistant is the gate target — verified by _pumpHome above.
  });

  testWidgets('route names follow UI §2.1', (tester) async {
    expect(Routes.assistant, '/assistant');
    expect(Routes.settings, '/settings');
    expect(Routes.pairing, '/pairing');
    expect(Routes.pairingManual, '/pairing/manual');
    expect(Routes.revoked, '/revoked');
  });

  testWidgets('assistant settings gear opens /settings', (tester) async {
    await _pumpHome(tester);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
  });

  testWidgets('pairing page manual-entry button opens /pairing/manual',
      (tester) async {
    final navigator = await _pumpHome(tester);

    // Not awaited: the push future completes on pop.
    navigator.pushNamed(Routes.pairing);
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    expect(find.byType(ManualPairingPage), findsOneWidget);
  });

  testWidgets('revoked page re-pair button returns to /pairing',
      (tester) async {
    final navigator = await _pumpHome(tester);

    // Not awaited: the push future completes on pop.
    navigator.pushNamed(Routes.revoked);
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    expect(find.byType(PairingPage), findsOneWidget);
    expect(find.byType(RevokedPage), findsNothing);
  });
}
