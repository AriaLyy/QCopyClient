// T-25 (AC-T25-2): the route table must expose all five destinations from
// UI design §2.1 — /assistant, /settings, /pairing, /pairing/manual, /revoked —
// and each must be navigable to a real page. In-page affordances (settings
// gear, manual-entry button, re-pair button) must navigate for real too.
//
// T-32 adaptation: the pairing pages were rewritten from T-25 placeholders
// into the real flow (scan → fingerprint → handshake → result) and the
// revoked page gained the trust-clearing re-pair action. The assertions are
// unchanged — only the bootstrapping changed:
// * qrScannerProvider / secureStorageBackendProvider are overridden with
//   fakes so the pages run on the host VM without platform channels, and
// * route transitions use bounded pumps instead of pumpAndSettle because
//   the scan view keeps a repeating scan-line animation alive (UI §5.7),
//   which would never settle.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/android_keystore.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/domain/seams/qr_scanner.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/app.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_page.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/manual/manual_pairing_page.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/pairing_page.dart';
import 'package:qcopy_mobile/presentation/pages/revoked/revoked_page.dart';
import 'package:qcopy_mobile/presentation/pages/settings/settings_page.dart';
import 'package:qcopy_mobile/presentation/routes.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show DiscoveredServer, MdnsInterface;
import 'package:qcopy_mobile/presentation/startup_gate.dart';

/// Host-VM scanner double: camera granted, nothing ever scanned.
class _FakeScanner implements QrScannerController {
  @override
  Stream<String> get detections => const Stream.empty();

  @override
  Future<bool> requestCameraAccess() async => true;

  @override
  void toggleTorch(bool on) {}
}

/// In-memory secure-storage double (same pattern as the keystore tests).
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

/// T-33: mDNS seam double — empty list so the /pairing/manual discovered-hubs
/// section collapses during the route smoke pass (no channels, no pending
/// timers).
class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return const [];
  }
}

Widget _bootApp() {
  return ProviderScope(
    overrides: [
      // Land on /assistant so the smoke test starts from the home route.
      needsPairingProvider.overrideWith((ref) async => false),
      qrScannerProvider.overrideWithValue(_FakeScanner()),
      secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
      mdnsProvider.overrideWithValue(_FakeMdns()),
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

/// Advances a route transition without waiting for animations to settle
/// (the /pairing scan line repeats forever).
Future<void> _settleRoute(WidgetTester tester) async {
  await tester.pump(); // begin the transition
  await tester.pump(const Duration(milliseconds: 300)); // finish it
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
      await _settleRoute(tester);
      expect(find.byType(entry.value), findsOneWidget,
          reason: '${entry.key} must navigate to ${entry.value}');
      navigator.pop();
      await _settleRoute(tester);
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
    await _settleRoute(tester);

    // T-32: manual entry is the text link on the scan view.
    final l10n =
        AppLocalizations.of(tester.element(find.byType(PairingPage)))!;
    await tester.ensureVisible(find.textContaining(l10n.pairingManualEntry));
    await tester.pump();
    await tester.tap(find.textContaining(l10n.pairingManualEntry));
    await _settleRoute(tester);

    expect(find.byType(ManualPairingPage), findsOneWidget);
  });

  testWidgets('revoked page re-pair button returns to /pairing',
      (tester) async {
    final navigator = await _pumpHome(tester);

    // Not awaited: the push future completes on pop.
    navigator.pushNamed(Routes.revoked);
    await _settleRoute(tester);

    // T-32: re-pair clears local trust, then replaces the route.
    final l10n = AppLocalizations.of(tester.element(find.byType(RevokedPage)))!;
    await tester.tap(find.text(l10n.revokedRepairAction));
    await tester.pump(); // let clearTrust() microtask + replacement start
    await tester.pump(const Duration(seconds: 1)); // finish the transition

    expect(find.byType(PairingPage), findsOneWidget);
    expect(find.byType(RevokedPage), findsNothing);
  });
}
