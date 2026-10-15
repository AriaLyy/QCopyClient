// T-32 (UI design §5.8): widget tests for the /revoked full-screen page —
// the explanation copy, the non-dismissable modal (PopScope) and the
// re-pair action that clears local trust before returning to the pairing
// guide.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/revoked/revoked_page.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_sync/qcopy_sync.dart'
    show DiscoveredServer, MdnsInterface;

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

Future<_InMemoryBackend> _pumpRevoked(WidgetTester tester) async {
  final backend = _InMemoryBackend();
  await backend.write('qcopy.server_fingerprint', 'a1b2c3d4e5f6a7b8');
  await backend.write('qcopy.device_id', 'dev-9');

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(backend),
    mdnsProvider.overrideWithValue(_FakeMdns()),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routes: {
        Routes.pairingGuide: (_) => const PairingGuidePage(),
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
}
