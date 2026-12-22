// 2026-12-20 「进入/退出设置页效果特别奇怪」— the device recording showed the
// settings rows and the chat bubbles stacked in the SAME frames: a plain
// fade push cross-fades two content pages. The fix is the sequenced dip
// ([mobilePushRoute] + [mobileTabRoute]'s covered dissolve): the covered tab
// fades out on the first 40% of the push timeline, the pushed page
// materialises on the remaining 60% — the two contents never share a frame
// with meaningful alpha. These assertions pin that ordering for both the
// push and the pop.
library;

import 'dart:async';

import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/router/app.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/settings/settings_page.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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

Widget _bootApp() {
  return ProviderScope(
    overrides: [
      // Phone host: mobile shell at any width, phone route table.
      isDesktopHostProvider.overrideWithValue(false),
      needsPairingProvider.overrideWith((ref) async => false),
      secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
    ],
    child: const QCopyApp(),
  );
}

/// The route-level opacity wrapping [page] (ancestors only — page-internal
/// AnimatedOpacities are descendants, not ancestors).
double _routeOpacity(WidgetTester tester, Type page) {
  final pageFinder = find.byType(page);
  if (pageFinder.evaluate().isEmpty) return 0;
  final opacity = tester
      .widgetList<Opacity>(
        find.ancestor(of: pageFinder, matching: find.byType(Opacity)),
      )
      .toList();
  return opacity.isEmpty ? 1 : opacity.first.opacity;
}

Future<void> _pumpPhoneApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_bootApp());
  // The startup gate lands on /assistant; bounded pumps — the breathing
  // aurora never lets pumpAndSettle rest.
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(find.byType(AssistantPage), findsOneWidget);
}

void main() {
  testWidgets('pushing settings dissolves the tab first, then appears',
      (tester) async {
    await _pumpPhoneApp(tester);

    unawaited(tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .pushNamed(Routes.settings));
    await tester.pump(); // transition starts
    // +40% of the 250ms timeline: the covered chat must be FULLY gone
    // before settings has any meaningful alpha.
    await tester.pump(const Duration(milliseconds: 100));
    expect(_routeOpacity(tester, AssistantPage), 0,
        reason: 'the covered tab dissolves on the first 40%');
    expect(_routeOpacity(tester, SettingsPage), lessThan(0.15),
        reason: 'settings only materialises after the tab is gone');

    await tester.pump(const Duration(milliseconds: 150));
    expect(_routeOpacity(tester, SettingsPage), 1,
        reason: 'settings fully materialised at 250ms');
  });

  testWidgets('popping settings dissolves it first, then the tab returns',
      (tester) async {
    await _pumpPhoneApp(tester);

    unawaited(tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .pushNamed(Routes.settings));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(SettingsPage), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pump(); // pop transition starts
    await tester.pump(const Duration(milliseconds: 100));
    // t: 1 → 0.6 — settings is mid-dissolve, the tab still hidden.
    expect(_routeOpacity(tester, AssistantPage), lessThan(0.15),
        reason: 'the tab returns only after settings dissolved');
    await tester.pump(const Duration(milliseconds: 100));
    // t: 0.6 → 0.2 — settings gone, the tab materialising.
    expect(_routeOpacity(tester, SettingsPage), lessThan(0.15),
        reason: 'settings dissolves on the first 40% of the pop');
    await tester.pump(const Duration(milliseconds: 100));
    expect(_routeOpacity(tester, AssistantPage), 1,
        reason: 'the tab is fully back at 250ms');
  });
}
