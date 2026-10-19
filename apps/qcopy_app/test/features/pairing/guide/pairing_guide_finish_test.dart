// Regression: the success screen's "Done, start using" button must actually
// leave the guide. On first run the startup gate REPLACES the root route with
// the guide, so there is nothing to pop — the button has to re-enter the gate.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/startup_gate.dart' show needsPairingProvider;
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Spy notifier: starts mid-handshake (so the page-open reset never fires)
/// and exposes the success transition the widget test needs.
class _GuideNotifierSpy extends PairingGuideNotifier {
  @override
  PairingGuideState build() => const PairingGuideState(
        step: PairingStep.handshake,
      );

  void showSuccess() {
    state = const PairingGuideState(step: PairingStep.success);
  }
}

class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      const [];
}

/// Pumps the guide inside its own [Navigator]; `guideIsRoot` reproduces the
/// first-run case where the gate replaced the root, so the navigator holds a
/// single route.
Future<ProviderContainer> _pumpGuide(
  WidgetTester tester, {
  required bool guideIsRoot,
}) async {
  final container = ProviderContainer(overrides: [
    pairingGuideNotifierProvider.overrideWith(() => _GuideNotifierSpy()),
    pairingGuideMdnsProvider.overrideWith((ref) => _FakeMdns()),
    // The Done path re-reads the pairing verdict before re-entering the gate;
    // the host VM has no trust seams, so pin the post-pairing answer here.
    needsPairingProvider.overrideWith((ref) => false),
  ]);
  addTearDown(container.dispose);

  Route<dynamic>? route(RouteSettings settings) => MaterialPageRoute<void>(
        builder: (_) => settings.name == Routes.pairingGuide
            ? const PairingGuidePage()
            : const Scaffold(body: Text('GATE')),
        settings: settings,
      );

  final inner = Navigator(
    onGenerateRoute: route,
    onGenerateInitialRoutes: (_, __) => guideIsRoot
        ? [route(const RouteSettings(name: Routes.pairingGuide))!]
        : [
            route(const RouteSettings(name: '/'))!,
            route(const RouteSettings(name: Routes.pairingGuide))!,
          ],
  );

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate],
        supportedLocales: const [Locale('en')],
        home: Scaffold(body: inner),
      ),
    ),
  );
  await _settle(tester);

  (_spy(container)).showSuccess();
  await _settle(tester);
  return container;
}

_GuideNotifierSpy _spy(ProviderContainer container) =>
    container.read(pairingGuideNotifierProvider.notifier) as _GuideNotifierSpy;

/// Bounded settle: the handshake view's progress indicator never stops
/// animating, so `pumpAndSettle` would time out.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('first-run root: Done re-enters the startup gate',
      (tester) async {
    await _pumpGuide(tester, guideIsRoot: true);
    expect(find.text('Pairing successful!'), findsOneWidget);

    await tester.tap(find.text('Done, start using'));
    await _settle(tester);

    expect(find.text('GATE'), findsOneWidget);
    expect(find.text('Pairing successful!'), findsNothing);
  });

  testWidgets('pushed guide (tray entry): Done pops back', (tester) async {
    await _pumpGuide(tester, guideIsRoot: false);
    expect(find.text('Pairing successful!'), findsOneWidget);

    await tester.tap(find.text('Done, start using'));
    await _settle(tester);

    expect(find.text('Pairing successful!'), findsNothing);
    expect(find.text('GATE'), findsOneWidget);
  });

  testWidgets('reopening a finished guide resets to discovery',
      (tester) async {
    final container = ProviderContainer(overrides: [
      pairingGuideNotifierProvider.overrideWith(() => _GuideNotifierSpy()),
      pairingGuideMdnsProvider.overrideWith((ref) => _FakeMdns()),
    ]);
    addTearDown(container.dispose);

    (_spy(container)).showSuccess();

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
    await _settle(tester);

    expect(container.read(pairingGuideNotifierProvider).step,
        PairingStep.discovery);
  });
}
