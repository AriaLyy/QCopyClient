// finishPairingRun branch tests (2026-11-28 re-pair fix).
//
// The Done button must branch on the resident-chain state, NOT on
// navigator.canPop(): the field log (qcopy-client-2026-11-28.log, 11:30) showed
// a FIRST pairing run taking the silent pop branch because the guide was not
// at the navigator root — the startup apply never ran, the session never
// started, and every status surface stayed 「未连接·离线」 with fresh trust
// already on disk.
//
// Branch contract:
//   * chain not yet activated → re-enter the startup gate (the stack is
//     REMOVED down and a fresh boot route pushed), even when the guide CAN
//     pop;
//   * chain already live (re-pair from settings / tray / dot / revoked) →
//     re-arm the session, then POP back to where the user came from.
//
// `Routes.boot` is '/', which cannot coexist with MaterialApp.home — the
// harness serves every surface from the routes table and lets a
// [_RouteRecorder] tell a gate re-entry (didRemove) from a plain pop
// (didPop). The guide stand-in sits ABOVE an origin page, the field
// condition (`navigator.canPop() == true` on a first run).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/app_startup.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_handshake.dart';
import 'package:qcopy_app/services/app_startup.dart';

/// Records the seam calls the two branches are supposed to make.
class _RecordingApplier extends StartupApplier {
  _RecordingApplier() : super(read: <T>(_) => throw UnimplementedError());

  int rearmCalls = 0;
  int applyCalls = 0;

  @override
  Future<void> rearmAfterPairing() async => rearmCalls++;

  @override
  Future<void> apply(AppStartupResult result) async => applyCalls++;
}

/// Tells a gate re-entry (stack removals) from a plain pop.
class _RouteRecorder extends NavigatorObserver {
  int removes = 0;
  int pops = 0;
  String? lastPushedName;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      lastPushedName = route.settings.name;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => pops++;

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      removes++;
}

/// The guide's Done CTA stand-in (the success screen's only action).
class _GuidePage extends ConsumerWidget {
  const _GuidePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Builder(
        builder: (buttonContext) => Center(
          child: TextButton(
            onPressed: () => unawaited(finishPairingRun(buttonContext, ref)),
            child: const Text('done'),
          ),
        ),
      ),
    );
  }
}

/// A page the guide was pushed OVER (settings / onboarding beneath it) —
/// makes `navigator.canPop()` true, the field condition.
class _OriginPage extends StatelessWidget {
  const _OriginPage();

  @override
  Widget build(BuildContext context) => const Center(child: Text('origin'));
}

/// The boot surface the gate re-entry must land on.
class _BootPage extends StatelessWidget {
  const _BootPage();

  @override
  Widget build(BuildContext context) => const Center(child: Text('boot'));
}

Future<(_RouteRecorder, GlobalKey<NavigatorState>)> _pumpGuide(
  WidgetTester tester, {
  required bool activated,
  required _RecordingApplier applier,
}) async {
  final navigatorKey = GlobalKey<NavigatorState>();
  final recorder = _RouteRecorder();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      startupActivatedProvider.overrideWith((ref) => activated),
      startupApplierProvider.overrideWithValue(applier),
      needsPairingProvider.overrideWith((ref) async => false),
    ],
    child: MaterialApp(
      navigatorKey: navigatorKey,
      navigatorObservers: [recorder],
      routes: {
        Routes.boot: (_) => const _BootPage(),
        '/origin': (_) => const _OriginPage(),
        '/guide': (_) => const _GuidePage(),
      },
    ),
  ));
  await tester.pump();
  await tester.pump();

  // The guide is pushed OVER an origin surface (settings re-pair / tray / a
  // first-run stack that never re-entered the gate): canPop() == true.
  unawaited(navigatorKey.currentState!.pushNamed('/origin'));
  await tester.pump();
  await tester.pump();
  unawaited(navigatorKey.currentState!.pushNamed('/guide'));
  await tester.pump();
  await tester.pump();
  expect(find.byType(_GuidePage), findsOneWidget);

  return (recorder, navigatorKey);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'chain not activated: re-enters the startup gate even when the guide '
      'can pop (the field repro — no silent pop)', (tester) async {
    final applier = _RecordingApplier();
    final (recorder, navigator) =
        await _pumpGuide(tester, activated: false, applier: applier);

    await tester.tap(find.text('done'));
    // Route transitions run ~300ms; zero-duration pumps would leave the
    // removed pages' exit animations (and their widgets) alive.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));

    // Gate re-entry, not a pop: the whole stack was REMOVED (origin + boot
    // home + the guide itself) and a fresh boot route pushed, and the re-arm
    // path never ran.
    expect(recorder.removes, 3,
        reason: 'the pre-pairing stack is removed, home and guide included');
    expect(recorder.pops, 0);
    expect(recorder.lastPushedName, Routes.boot);
    expect(find.byType(_BootPage), findsOneWidget);
    expect(find.byType(_OriginPage), findsNothing);
    expect(navigator.currentState!.canPop(), isFalse);
    expect(applier.rearmCalls, 0,
        reason: 'the never-activated chain belongs to the gate/apply path');
  });

  testWidgets(
      'chain already live: re-arms the session, then pops back to the '
      'origin surface (re-pair from settings)', (tester) async {
    final applier = _RecordingApplier();
    final (recorder, navigator) =
        await _pumpGuide(tester, activated: true, applier: applier);

    await tester.tap(find.text('done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));

    expect(applier.rearmCalls, 1,
        reason: 'the live chain must swap over to the fresh trust material');
    // A plain pop — no stack removals, no fresh boot route.
    expect(recorder.pops, 1);
    expect(recorder.removes, 0);
    expect(find.byType(_OriginPage), findsOneWidget,
        reason: 'the user lands back where re-pairing started from');
    expect(find.byType(_GuidePage), findsNothing,
        reason: 'the guide route was popped');
    expect(navigator.currentState!.canPop(), isTrue,
        reason: 'the origin surface stays; only the guide was popped');
  });
}
