// T-32 (UI design §5.8): widget tests for the /revoked full-screen page —
// the explanation copy, the non-dismissable modal (PopScope) and the
// re-pair action that clears local trust before returning to the pairing
// guide.
library;

import 'dart:async';

import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/app_startup.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/revoked/revoked_page.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/services/app_startup.dart' show AppStartupResult;
import 'package:qcopy_sync/qcopy_sync.dart'
    show DiscoveredServer, MdnsInterface;

/// Stands in for the surface a `/revoked` verdict interrupts.
class _HomeStub extends StatelessWidget {
  const _HomeStub();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(key: Key('home-route-target'));
}

/// Records re-arm calls and lets the test decide when each one completes.
class _RecordingApplier extends StartupApplier {
  _RecordingApplier() : super(read: <T>(_) => throw UnimplementedError());

  final pending = <Completer<void>>[];
  int applyCalls = 0;

  @override
  Future<void> rearmSession() {
    final completer = Completer<void>();
    pending.add(completer);
    return completer.future;
  }

  @override
  Future<void> apply(AppStartupResult result) async => applyCalls++;
}

/// mDNS seam double — the guide's discovery step must not leave the real
/// plugin's timeout timer pending in the test binding.
class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return const [];
  }
}

class _InMemoryBackend implements SecureStorageBackend {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

Future<_InMemoryBackend> _pumpRevoked(
  WidgetTester tester, {
  _RecordingApplier? applier,
}) async {
  final backend = _InMemoryBackend();
  await backend.write('qcopy.server_fingerprint', 'a1b2c3d4e5f6a7b8');
  await backend.write('qcopy.device_id', 'dev-9');

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(backend),
    mdnsProvider.overrideWithValue(_FakeMdns()),
    if (applier != null) startupApplierProvider.overrideWithValue(applier),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routes: {
        Routes.pairingGuide: (_) => const PairingGuidePage(),
        Routes.assistant: (_) => const _HomeStub(),
      },
      home: const RevokedPage(),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 300));
  return backend;
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(RevokedPage)))!;

/// Mounts the revoked page over a home stub (the router pushes `/revoked`
/// onto whatever the verdict interrupted) with a recording applier.
Future<(_InMemoryBackend, _RecordingApplier)> _pumpRevokedOverHome(
  WidgetTester tester,
) async {
  final backend = _InMemoryBackend();
  await backend.write('qcopy.server_fingerprint', 'a1b2c3d4e5f6a7b8');
  await backend.write('qcopy.device_id', 'dev-9');
  final applier = _RecordingApplier();

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(backend),
    mdnsProvider.overrideWithValue(_FakeMdns()),
    startupApplierProvider.overrideWithValue(applier),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routes: {
        Routes.pairingGuide: (_) => const PairingGuidePage(),
        Routes.revoked: (_) => const RevokedPage(),
        Routes.assistant: (_) => const _HomeStub(),
      },
      home: const _HomeStub(),
    ),
  ));
  final navigator = tester.state<NavigatorState>(find.byType(Navigator));
  unawaited(navigator.pushNamed(Routes.revoked));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  expect(find.byType(RevokedPage), findsOneWidget);
  return (backend, applier);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'renders the full-screen explanation and intercepts the system back',
      (tester) async {
    await _pumpRevoked(tester);
    final l10n = _l10n(tester);

    expect(find.text(l10n.revokedTitle), findsOneWidget);
    expect(find.text(l10n.revokedHint), findsOneWidget);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await tester.pump(const Duration(milliseconds: 300));

    // Full-screen modal: the page cannot be dismissed (§5.8).
    expect(find.byType(RevokedPage), findsOneWidget);
  });

  testWidgets(
      're-pair clears the local trust records and replaces into the pairing guide',
      (tester) async {
    final backend = await _pumpRevoked(tester);
    final l10n = _l10n(tester);

    await tester.tap(find.text(l10n.revokedRepairAction));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(PairingGuidePage), findsOneWidget);
    expect(find.byType(RevokedPage), findsNothing);
    // Trust cleared (fingerprint + device_id gone) — the next pairing
    // starts from a clean slate.
    expect(backend.data.containsKey('qcopy.server_fingerprint'), isFalse);
    expect(backend.data.containsKey('qcopy.device_id'), isFalse);
  });

  // 2026-11-29: an admin can lift a blacklist on the hub (移出黑名单).
  // Nothing changed on the device, so re-pairing must not be the only way
  // back — the parked session just has to be rebuilt.
  testWidgets(
      '重试连接 re-arms the session without touching trust and leaves the '
      'page only once the re-arm completed', (tester) async {
    final (backend, applier) = await _pumpRevokedOverHome(tester);
    final l10n = _l10n(tester);

    await tester.tap(find.text(l10n.revokedRetry));
    await tester.pump();

    // The re-arm runs while THIS page is still on top, and the button is
    // locked so a second tap cannot queue another rebuild.
    expect(applier.pending, hasLength(1));
    expect(find.byType(RevokedPage), findsOneWidget);
    final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
    expect(button.onPressed, isNull);
    await tester.tap(find.byType(OutlinedButton), warnIfMissed: false);
    await tester.pump();
    expect(applier.pending, hasLength(1), reason: 'no double re-arm');

    applier.pending.single.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Back on the surface the verdict interrupted.
    expect(find.byType(RevokedPage), findsNothing);
    expect(find.byKey(const Key('home-route-target')), findsOneWidget);
    // Restore-only: the persisted trust is exactly what it was, and no
    // first-activation ran.
    expect(backend.data['qcopy.server_fingerprint'], 'a1b2c3d4e5f6a7b8');
    expect(backend.data['qcopy.device_id'], 'dev-9');
    expect(applier.applyCalls, 0);
  });

  testWidgets('as the root route, 重试连接 replaces into /assistant',
      (tester) async {
    final applier = _RecordingApplier();
    await _pumpRevoked(tester, applier: applier);
    final l10n = _l10n(tester);

    await tester.tap(find.text(l10n.revokedRetry));
    await tester.pump();
    expect(applier.pending, hasLength(1));
    applier.pending.single.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(RevokedPage), findsNothing,
        reason: 'a root /revoked has nothing to pop back to');
    expect(find.byKey(const Key('home-route-target')), findsOneWidget);
  });
}
