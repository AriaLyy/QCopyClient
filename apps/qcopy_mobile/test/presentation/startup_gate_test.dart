// T-25 (AC-T25-2): first launch routes by the needsPairing gate —
// unpaired → /pairing, paired → /assistant. Both branches are exercised via
// fake overrides of [needsPairingProvider] (the seam the real
// PairDeviceUseCase wiring plugs into once keystore/fingerprint land).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/presentation/app.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_page.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/pairing_page.dart';
import 'package:qcopy_mobile/presentation/startup_gate.dart';

Widget _bootApp({required FutureOr<bool> Function(Ref) needsPairing}) {
  return ProviderScope(
    overrides: [needsPairingProvider.overrideWith(needsPairing)],
    child: const QCopyMobileApp(),
  );
}

void main() {
  testWidgets('routes to /pairing when the device needs pairing', (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => true));
    await tester.pumpAndSettle();

    expect(find.byType(PairingPage), findsOneWidget);
    expect(find.byType(AssistantPage), findsNothing);
  });

  testWidgets('routes to /assistant when pairing already succeeded',
      (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => false));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantPage), findsOneWidget);
    expect(find.byType(PairingPage), findsNothing);
  });

  testWidgets('shows the localized boot placeholder while checking',
      (tester) async {
    // Never-resolving gate: the boot view must stay visible (default en
    // locale in the test binding).
    final completer = Completer<bool>();
    await tester.pumpWidget(_bootApp(needsPairing: (ref) => completer.future));
    await tester.pump();

    expect(find.text('Preparing QCopy…'), findsOneWidget);
    expect(find.byType(PairingPage), findsNothing);
    expect(find.byType(AssistantPage), findsNothing);
  });

  testWidgets('gate error keeps the boot view instead of crashing',
      (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => throw StateError('boom')));
    await tester.pumpAndSettle();

    expect(find.text('Preparing QCopy…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
