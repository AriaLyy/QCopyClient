// T-32 (UI design §5.8): widget tests for the /revoked full-screen page —
// the explanation copy, the non-dismissable modal (PopScope) and the
// re-pair action that clears local trust before returning to /pairing.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/android_keystore.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/pairing_page.dart';
import 'package:qcopy_mobile/presentation/pages/revoked/revoked_page.dart';
import 'package:qcopy_mobile/presentation/routes.dart';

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

Future<_InMemoryBackend> _pumpRevoked(WidgetTester tester) async {
  final backend = _InMemoryBackend();
  await backend.write('qcopy.server_fingerprint', 'a1b2c3d4e5f6a7b8');
  await backend.write('qcopy.device_id', 'dev-9');

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(backend),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routes: {
        Routes.pairing: (_) => const PairingPage(),
      },
      home: const RevokedPage(),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 300));
  return backend;
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(RevokedPage)))!;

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
      're-pair clears the local trust records and replaces into /pairing',
      (tester) async {
    final backend = await _pumpRevoked(tester);
    final l10n = _l10n(tester);

    await tester.tap(find.text(l10n.revokedRepairAction));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(PairingPage), findsOneWidget);
    expect(find.byType(RevokedPage), findsNothing);
    // Trust cleared (fingerprint + device_id gone) — the next pairing
    // starts from a clean slate.
    expect(backend.data.containsKey('qcopy.server_fingerprint'), isFalse);
    expect(backend.data.containsKey('qcopy.device_id'), isFalse);
  });
}
