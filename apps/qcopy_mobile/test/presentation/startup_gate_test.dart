// T-25 (AC-T25-2): first launch routes by the needsPairing gate —
// unpaired → /pairing, paired → /assistant. Both branches are exercised via
// fake overrides of [needsPairingProvider] (the seam the real
// PairDeviceUseCase wiring plugs into once keystore/fingerprint land).
//
// T-32 adaptation: the /pairing target is now the real scan-first flow, so
// the gate test injects the host-VM scanner/storage fakes and pumps the
// route transition with bounded pumps — the scan view's repeating scan
// line (UI §5.7) would never settle under pumpAndSettle. Assertions are
// unchanged.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/android_keystore.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/domain/seams/qr_scanner.dart';
import 'package:qcopy_mobile/presentation/app.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_page.dart';
import 'package:qcopy_mobile/presentation/pages/pairing/pairing_page.dart';
import 'package:qcopy_mobile/presentation/startup_gate.dart';

/// Host-VM scanner double (same pattern as the routes smoke test).
class _FakeScanner implements QrScannerController {
  @override
  Stream<String> get detections => const Stream.empty();

  @override
  Future<bool> requestCameraAccess() async => true;

  @override
  void toggleTorch(bool on) {}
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
      qrScannerProvider.overrideWithValue(_FakeScanner()),
      secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
    ],
    child: const QCopyMobileApp(),
  );
}

void main() {
  testWidgets('routes to /pairing when the device needs pairing', (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => true));
    // Bounded pumps: /pairing keeps a repeating scan-line animation.
    await tester.pump(); // gate future resolves → redirect state
    await tester.pump(const Duration(milliseconds: 300)); // post-frame redirect
    await tester.pump(const Duration(milliseconds: 300)); // /pairing builds

    expect(find.byType(PairingPage), findsOneWidget);
    expect(find.byType(AssistantPage), findsNothing);
  });

  testWidgets('routes to /assistant when pairing already succeeded',
      (tester) async {
    await tester.pumpWidget(
        _bootApp(needsPairing: (ref) async => false));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantPage), findsOneWidget);
    expect(find.byType(PairingPage), findsNothing);
  });

  testWidgets('shows the localized boot placeholder while checking',
      (tester) async {
    // Never-resolving gate: the boot view must stay visible (default en
    // locale in the test binding).
    final completer = Completer<bool>();
    await tester.pumpWidget(_bootApp(needsPairing: (ref) => completer.future));
    await tester.pump();

    expect(find.text('Preparing QCopy…'), findsOneWidget);
    expect(find.byType(PairingPage), findsNothing);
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
