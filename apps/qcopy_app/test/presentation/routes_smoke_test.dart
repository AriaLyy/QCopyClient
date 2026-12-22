// T-25 (AC-T25-2): the route table must expose the destinations from
// UI design §2.1 — /assistant, /settings, /pairing/guide, /revoked — and each
// must be navigable to a real page. In-page affordances (settings gear,
// re-pair button) must navigate for real too.
//
// PAIR_BY_CODE unification: the scan-first /pairing and /pairing/manual
// pages are gone — every host enters the same guide, so the smoke test
// covers /pairing/guide instead. Route transitions use bounded pumps where a
// page keeps an animation alive.
library;

import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/router/app.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/files/file_list_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/queue/queue_page.dart';
import 'package:qcopy_app/features/revoked/revoked_page.dart';
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_sync/qcopy_sync.dart' show DiscoveredServer, MdnsInterface;
import 'package:qcopy_app/core/router/startup_gate.dart';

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

/// mDNS seam double — empty list so the guide's discovery step settles
/// during the route smoke pass (no channels, no pending timers).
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
      secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
      mdnsProvider.overrideWithValue(_FakeMdns()),
    ],
    child: const QCopyApp(),
  );
}

Future<NavigatorState> _pumpHome(WidgetTester tester) async {
  // 液态玻璃 B bands (2026-12): the rail-tab tests drive the EXPANDED glass
  // sidebar, so the window must sit in the wide band (≥900). The default
  // 800×600 test viewport landed in the old tablet band — since the B-final
  // redesign that band is the 64px icon dock (labels collapsed), which the
  // text-tap assertions below can't reach.
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_bootApp());
  await tester.pumpAndSettle();
  expect(find.byType(AssistantPage), findsOneWidget);
  return tester.state(find.byType(Navigator).first);
}

/// Advances a route transition without waiting for animations to settle.
Future<void> _settleRoute(WidgetTester tester) async {
  await tester.pump(); // begin the transition
  await tester.pump(const Duration(milliseconds: 300)); // finish it
}

void main() {
  testWidgets('every route in the table navigates to its page', (tester) async {
    final navigator = await _pumpHome(tester);

    final destinations = <String, Type>{
      Routes.settings: SettingsPage,
      Routes.pairingGuide: PairingGuidePage,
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
    expect(Routes.pairingGuide, '/pairing/guide');
    expect(Routes.revoked, '/revoked');
    expect(Routes.favorites, '/favorites');
    expect(Routes.transferQueue, '/transfer-queue');
  });

  // B4 (2026-11): at this window width the shell rail is mounted, so the
  // assistant page renders NO AppBar any more — the settings affordance is
  // the rail's Settings tab (the old AppBar gear tooltip is gone by design).
  testWidgets('assistant settings opens /settings (rail tab since B4)',
      (tester) async {
    await _pumpHome(tester);

    // The rail Settings tab (label text; the AppBar gear no longer exists).
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
  });

  // 2026-12 用户指令「将已收藏提到和文件同级别的菜单位置」: 已收藏 is a rail
  // tab of its own now, so /favorites must sit in the REAL route table and
  // land on the list page.
  testWidgets('the rail 已收藏 tab opens /favorites (the list page)',
      (tester) async {
    await _pumpHome(tester);

    await tester.tap(find.byKey(const Key('shell_nav_favorites')));
    // Bounded pumps, not pumpAndSettle: the list page's loading skeleton
    // pulses forever while the unpaired store seam is still pending.
    await _settleRoute(tester);

    expect(find.byType(FileListPage), findsOneWidget);
  });

  // 2026-12 同步大小限制 (T-4): 传输队列 is a rail tab of its own —
  // /transfer-queue must sit in the REAL route table and land on the page.
  testWidgets('the rail 传输队列 tab opens /transfer-queue', (tester) async {
    await _pumpHome(tester);

    await tester.tap(find.byKey(const Key('shell_nav_queue')));
    await _settleRoute(tester);

    expect(find.byType(QueuePage), findsOneWidget);
  });

  testWidgets('revoked page re-pair button returns to the pairing guide',
      (tester) async {
    final navigator = await _pumpHome(tester);

    // Not awaited: the push future completes on pop.
    navigator.pushNamed(Routes.revoked);
    await _settleRoute(tester);

    // Re-pair clears local trust, then replaces the route.
    final l10n = AppLocalizations.of(tester.element(find.byType(RevokedPage)))!;
    await tester.tap(find.text(l10n.revokedRepairAction));
    await tester.pump(); // let clearTrust() microtask + replacement start
    await tester.pump(const Duration(seconds: 1)); // finish the transition

    expect(find.byType(PairingGuidePage), findsOneWidget);
    expect(find.byType(RevokedPage), findsNothing);
  });
}
