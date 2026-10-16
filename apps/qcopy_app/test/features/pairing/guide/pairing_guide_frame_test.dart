// The pairing guide's top area is the macOS named-segment rail (style guide
// §11.3): every step name readable at once on a wide window, collapsing to the
// compact "name · n/m" bar on a narrow one. A generic circle-and-line stepper
// is not the design — this pins which of the two rails renders per width.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _IdleNotifier extends PairingGuideNotifier {
  @override
  PairingGuideState build() => const PairingGuideState();
}

class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      const [];
}

Future<void> _pumpAt(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(overrides: [
    pairingGuideNotifierProvider.overrideWith(() => _IdleNotifier()),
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
  // Bounded pumps: the scanning skeleton pulses forever, pumpAndSettle would
  // time out.
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  testWidgets('wide window shows the four named segments at once',
      (tester) async {
    await _pumpAt(tester, 900);

    expect(find.text('Discover'), findsOneWidget);
    expect(find.text('Address'), findsOneWidget);
    expect(find.text('Fingerprint'), findsOneWidget);
    expect(find.text('Handshake'), findsOneWidget);
    expect(find.text('1/4'), findsNothing);
  });

  testWidgets('narrow window collapses the rail to one named step',
      (tester) async {
    await _pumpAt(tester, 420);

    expect(find.text('Discover'), findsOneWidget);
    expect(find.text('Address'), findsNothing);
    expect(find.text('1/4'), findsOneWidget);
  });
}
