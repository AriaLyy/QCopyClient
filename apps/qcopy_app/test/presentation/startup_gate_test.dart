// T-25 (AC-T25-2): first launch routes by the needsPairing gate —
// unpaired → the animated onboarding (2026-11 方案A), paired → /assistant.
// Both branches are exercised via fake overrides of [needsPairingProvider]
// (the seam the real PairDeviceUseCase wiring plugs into once
// keystore/fingerprint land).
//
// PAIR_BY_CODE unification: the guide stays reachable on every host — the
// onboarding's primary CTA replaces onto it, asserted here end-to-end. The
// onboarding scenes run repeating controllers, so the route transitions are
// pumped with bounded pumps.
library;

import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/router/app.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/onboarding/onboarding_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/platform/desktop/accessibility_guide.dart';
import 'package:qcopy_app/platform/desktop/auto_paste.dart';
import 'package:qcopy_sync/qcopy_sync.dart'
    show DiscoveredServer, MdnsInterface;

/// mDNS seam double — empty list so the guide's auto-discovery settles.
class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return const [];
  }
}

/// 未授权辅助功能的自动填充 seam (2026-10)：进入 app 时应当弹引导。
class _UntrustedAutoPaste extends AutoPaste {
  _UntrustedAutoPaste() : super(enabled: true);
  int requested = 0;
  int opened = 0;

  @override
  Future<bool> isAccessibilityTrusted() async => false;

  @override
  Future<void> requestAccessibility() async => requested++;

  @override
  Future<void> openAccessibilitySettings() async => opened++;
}

/// In-memory secure-storage double.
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

Widget _bootApp({
  required FutureOr<bool> Function(Ref) needsPairing,
  List<Override> extraOverrides = const [],
}) {
  return ProviderScope(
    overrides: [
      needsPairingProvider.overrideWith(needsPairing),
      secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
      mdnsProvider.overrideWithValue(_FakeMdns()),
      ...extraOverrides,
    ],
    child: const QCopyApp(),
  );
}

void main() {
  testWidgets('unpaired lands on onboarding; its CTA hands off to the guide',
      (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => true));
    // Bounded pumps: gate future → redirect → onboarding first frame. The
    // onboarding scenes keep repeating controllers, so never pumpAndSettle.
    await tester.pump(); // gate future resolves → redirect state
    await tester.pump(const Duration(milliseconds: 300)); // post-frame redirect
    await tester.pump(const Duration(milliseconds: 300)); // onboarding builds

    expect(find.byType(OnboardingPage), findsOneWidget);
    expect(find.byType(AssistantPage), findsNothing);
    expect(find.byType(PairingGuidePage), findsNothing);

    // 方案A contract: the primary CTA replaces onto the pairing guide.
    await tester.tap(find.byKey(const ValueKey('onboarding-cta-primary')));
    // Route transition (~300ms) plus outgoing-route disposal — bounded pumps
    // well past both.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(PairingGuidePage), findsOneWidget);
    expect(find.byType(OnboardingPage), findsNothing);
  });

  testWidgets('routes to /assistant when pairing already succeeded',
      (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => false));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantPage), findsOneWidget);
    expect(find.byType(PairingGuidePage), findsNothing);
    // 已授权（seam 缺席也算已授权）时进 app 不打扰。
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('进入 app 时未授权辅助功能 → 弹「去设置」引导 (2026-10)',
      (tester) async {
    AccessibilityGuide.resetNagGuard();
    final seam = _UntrustedAutoPaste();
    await tester.pumpWidget(_bootApp(
      needsPairing: (ref) async => false,
      extraOverrides: [autoPasteProvider.overrideWithValue(seam)],
    ));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantPage), findsOneWidget);
    expect(find.text('Auto-fill needs Accessibility access'), findsOneWidget);
    expect(seam.requested, 1);

    await tester.tap(find.text('Open Settings'));
    await tester.pumpAndSettle();
    expect(seam.opened, 1);
    expect(find.text('Auto-fill needs Accessibility access'), findsNothing);
  });

  testWidgets('引导每进程只自动弹一次（选了「稍后」不再打扰）', (tester) async {
    AccessibilityGuide.resetNagGuard();
    final seam = _UntrustedAutoPaste();
    List<Override> overrides() => [
          autoPasteProvider.overrideWithValue(seam),
        ];

    await tester.pumpWidget(_bootApp(
      needsPairing: (ref) async => false,
      extraOverrides: overrides(),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    // 重新进入 gate（同一进程）：自动路径静默。
    await tester.pumpWidget(_bootApp(
      needsPairing: (ref) async => false,
      extraOverrides: overrides(),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('shows the localized boot placeholder while checking',
      (tester) async {
    // Never-resolving gate: the boot view must stay visible (default en
    // locale in the test binding).
    final completer = Completer<bool>();
    await tester.pumpWidget(_bootApp(needsPairing: (ref) => completer.future));
    await tester.pump();

    expect(find.text('Preparing QCopy…'), findsOneWidget);
    expect(find.byType(PairingGuidePage), findsNothing);
    expect(find.byType(AssistantPage), findsNothing);
  });

  testWidgets('gate error keeps the boot view instead of crashing',
      (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => throw StateError('boom')));
    await tester.pumpAndSettle();

    expect(find.text('Preparing QCopy…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
