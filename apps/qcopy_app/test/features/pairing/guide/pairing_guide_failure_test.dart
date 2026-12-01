// Failure-step gates (2026-11-28 revoked re-pair dead end).
//
// The hub preserves the revoked device row for a known pubkey, so a re-pair
// with the same identity fails with AUTH_FAIL REVOKED forever. The failure
// screen must make that state LEGIBLE (dedicated copy) and ACTIONABLE (the
// identity-reset CTA); every other failure keeps the plain retry actions and
// must NOT offer an identity reset (the keypair is the device's identity and
// resetting it is destructive).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _SeededNotifier extends PairingGuideNotifier {
  _SeededNotifier(this._initial);

  final PairingGuideState _initial;

  @override
  PairingGuideState build() => _initial;
}

class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      const [];
}

Future<void> _pumpFailure(WidgetTester tester, PairingFailureCode code) async {
  tester.view.physicalSize = const Size(900, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(overrides: [
    pairingGuideNotifierProvider.overrideWith(
      () => _SeededNotifier(PairingGuideState(
        step: PairingStep.failure,
        failureCode: code,
        failureReason: 'seeded reason',
      )),
    ),
    pairingGuideMdnsProvider.overrideWith((ref) => _FakeMdns()),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate],
        supportedLocales: const [Locale('en')],
        home: const PairingGuidePage(),
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('revoked failure explains the dead end and offers the '
      'identity reset', (tester) async {
    await _pumpFailure(tester, PairingFailureCode.revoked);

    // Dedicated copy (not the generic unknown message).
    expect(find.textContaining('removed on the hub'), findsOneWidget);
    // The only real way back is a fresh identity.
    expect(find.text('Reset identity and re-pair'), findsOneWidget);
    // Manual re-entry stays available next to it.
    expect(find.text('Back to input'), findsOneWidget);
    expect(find.text('Rediscover'), findsOneWidget);
  });

  testWidgets('non-revoked failures never offer the identity reset',
      (tester) async {
    await _pumpFailure(tester, PairingFailureCode.unknown);

    expect(find.text('Reset identity and re-pair'), findsNothing,
        reason: 'resetting the keypair is destructive and only meaningful '
            'for the revoked dead end');
    expect(find.text('Back to input'), findsOneWidget);
    expect(find.text('Rediscover'), findsOneWidget);
  });

  testWidgets('invalid-code failure keeps the plain retry path',
      (tester) async {
    await _pumpFailure(tester, PairingFailureCode.invalidCode);

    expect(find.text('Reset identity and re-pair'), findsNothing);
    expect(find.text('Back to input'), findsOneWidget);
    expect(find.text('Rediscover'), findsOneWidget);
  });
}
