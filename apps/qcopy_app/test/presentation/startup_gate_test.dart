// T-25 (AC-T25-2): first launch routes by the needsPairing gate —
// unpaired → the pairing guide, paired → /assistant. Both branches are
// exercised via fake overrides of [needsPairingProvider] (the seam the real
// PairDeviceUseCase wiring plugs into once keystore/fingerprint land).
//
// PAIR_BY_CODE unification: the gate lands on the real pairing guide on
// every host (the scan-first page is gone). The guide's discovery step
// auto-starts one mDNS query — overridden with an empty fake — so the route
// transition is pumped with bounded pumps.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/router/app.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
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

Widget _bootApp({required FutureOr<bool> Function(Ref) needsPairing}) {
  return ProviderScope(
    overrides: [
      needsPairingProvider.overrideWith(needsPairing),
      secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
      mdnsProvider.overrideWithValue(_FakeMdns()),
    ],
    child: const QCopyApp(),
  );
}

void main() {
  testWidgets('routes to the pairing guide when the device needs pairing',
      (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => true));
    // Bounded pumps: gate future → redirect → guide first frame.
    await tester.pump(); // gate future resolves → redirect state
    await tester.pump(const Duration(milliseconds: 300)); // post-frame redirect
    await tester.pump(const Duration(milliseconds: 300)); // guide builds

    expect(find.byType(PairingGuidePage), findsOneWidget);
    expect(find.byType(AssistantPage), findsNothing);
  });

  testWidgets('routes to /assistant when pairing already succeeded',
      (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => false));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantPage), findsOneWidget);
    expect(find.byType(PairingGuidePage), findsNothing);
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
