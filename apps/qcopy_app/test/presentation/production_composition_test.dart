// Production composition regression (US-T11 AC2/AC3 + US-T03 AC3 / PM 决议①).
//
// Pins the two startup wiring invariants on the REAL composition root:
//   * the shell graph must install `connectionStatusOverrides()` — the
//     kernel `connectionStatusStreamProvider` placeholder (a single offline
//     snapshot) must resolve to the live `MobileSyncSession.status` stream,
//     otherwise the assistant status strip is stuck at 离线 while online;
//   * the MaterialApp must carry the DI-provided
//     `scaffoldMessengerKeyProvider` key — otherwise SnackBarShareFeedback
//     fires foreground share SnackBars into a messenger nobody hosts.
//
// The test pumps `QCopyApp` inside `ProviderScope(overrides:
// connectionStatusOverrides(), ...)` (the exact composition main() mounts,
// minus the window/toast host init) with every platform seam faked, then
// asserts both invariants against the mounted tree and the live container.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/app_startup.dart' show startupBootstrapProvider;
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/services/app_startup.dart' show AppStartupResult;
import 'package:qcopy_app/services/sync_session.dart'
    show SessionEvent, SessionKeyUnavailable, SessionRevoked, SessionRevocationSource;
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/revoked/revoked_page.dart';
import 'package:qcopy_app/core/router/app.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/domain/seams/share_receiver.dart';
import 'package:qcopy_app/features/pairing/pairing_page.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// -- Platform doubles (same idioms as startup_wiring_test / routes_smoke_test)

class _InMemoryBackend implements SecureStorageBackend {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

class _FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => 'sig=';

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

class _FakeFingerprintStore implements FingerprintStore {
  @override
  Future<String?> getFingerprint() async => null;

  @override
  Future<void> setFingerprint(String fingerprint) async {}

  @override
  Future<void> close() async {}
}

class _FakeLocalStore implements LocalStore {
  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async => [];

  @override
  Future<void> upsert(RecentItem record) async {}

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<void> close() async {}
}

class _FakeScanner implements QrScannerController {
  @override
  Stream<String> get detections => const Stream.empty();

  @override
  Future<bool> requestCameraAccess() async => true;

  @override
  void toggleTorch(bool on) {}
}

class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return const [];
  }
}

class _SilentReceiver implements ShareReceiver {
  @override
  Stream<SharedContent> get shared => const Stream<SharedContent>.empty();

  @override
  Future<List<SharedContent>> consumeColdStart() async =>
      const <SharedContent>[];
}

void main() {
  /// Advances bounded steps until [condition] holds (never pumpAndSettle —
  /// the pairing scan-line animation repeats forever), mirroring the
  /// `_pumpUntil` idiom in startup_wiring_test.
  Future<bool> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    int maxSteps = 100,
  }) async {
    for (var i = 0; i < maxSteps; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      if (condition()) return true;
    }
    return condition();
  }

  testWidgets(
      'production composition: connectionStatusOverrides feeds the live '
      'session stream and MaterialApp hosts the DI messenger key',
      (tester) async {
    // Mobile arm on every host (isDesktopHost() → /pairing landing), so the
    // gate takes the unpaired branch and activates no resident services.
    // The DI dispatch still honours the real OS, so every Windows-reserved
    // seam (share receiver, QR scanner) is overridden below regardless.
    // Reset inside the body: the binding's foundation-var invariant check
    // runs before tearDowns.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await _exerciseProductionComposition(tester, pumpUntil);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  testWidgets(
      'a revoked / lost-key session event navigates '
      'surface, once (US-T08 AC8/AC9 · BR-T08)', (tester) async {
    final events = StreamController<SessionEvent>();
    addTearDown(events.close);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...connectionStatusOverrides(),
            // Paired device: the gate lands on /assistant, a "normal surface".
            needsPairingProvider.overrideWith((ref) async => false),
            startupBootstrapProvider.overrideWith(
              (ref) async => AppStartupResult.unpaired(),
            ),
            sessionEventsProvider.overrideWith((ref) => events.stream),
            secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
            keystoreProvider.overrideWithValue(_FakeKeystore()),
            fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
            syncTransportFactoryProvider.overrideWithValue(
              () => throw StateError('no transport may dial in this test'),
            ),
            shareReceiverProvider.overrideWithValue(_SilentReceiver()),
            qrScannerProvider.overrideWithValue(_FakeScanner()),
            mdnsProvider.overrideWithValue(_FakeMdns()),
          ],
          child: const QCopyApp(),
        ),
      );
      final landed = await pumpUntil(
        tester,
        () => find.byType(AssistantPage).evaluate().isNotEmpty,
      );
      expect(landed, isTrue, reason: 'the gate never reached /assistant');

      events.add(const SessionRevoked(
        source: SessionRevocationSource.authFail, code: 'REVOKED'));
      final navigated = await pumpUntil(
        tester,
        () => find.byType(RevokedPage).evaluate().isNotEmpty,
      );
      expect(navigated, isTrue, reason: 'SessionRevoked did not navigate');

      // A second event on /revoked must not stack a second copy.
      events.add(const SessionKeyUnavailable(message: 'key lost'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(RevokedPage), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
Future<void> _exerciseProductionComposition(
  WidgetTester tester,
  Future<bool> Function(WidgetTester, bool Function()) pumpUntil,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // The production composition main() must mount (US-T11 AC2/AC3).
        ...connectionStatusOverrides(),
        // Unpaired first run: gate routes to /pairing, starts nothing.
        needsPairingProvider.overrideWith((ref) async => true),
        secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
        keystoreProvider.overrideWithValue(_FakeKeystore()),
        fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
        // Heavy seams: nothing may touch a platform channel or dial out.
        syncTransportFactoryProvider.overrideWithValue(
          () => throw StateError('no transport may dial in this test'),
        ),
        shareReceiverProvider.overrideWithValue(_SilentReceiver()),
        qrScannerProvider.overrideWithValue(_FakeScanner()),
        mdnsProvider.overrideWithValue(_FakeMdns()),
      ],
      child: const QCopyApp(),
    ),
  );
  await tester.pump(); // needsPairing resolves → redirect scheduled
  final landed = await pumpUntil(
    tester,
    () => find.byType(PairingPage).evaluate().isNotEmpty,
  );
  expect(landed, isTrue, reason: 'the gate never reached /pairing');
  expect(find.byType(PairingPage), findsOneWidget,
      reason: 'the shell must actually mount through the startup gate');

  final ctx = tester.element(find.byType(QCopyApp));
  final container = ProviderScope.containerOf(ctx);

  // (a) US-T03 AC3 / PM 决议①: the MaterialApp hosts the exact key
  // SnackBarShareFeedback fires through (stable instance per container).
  final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
  expect(
    materialApp.scaffoldMessengerKey,
    same(container.read(scaffoldMessengerKeyProvider)),
    reason:
        'foreground share SnackBars are dropped unless MaterialApp receives '
        'the scaffoldMessengerKeyProvider instance',
  );

  // (b) US-T11 AC2/AC3: the kernel placeholder provider now resolves to the
  // live session status stream, not the placeholder offline snapshot.
  // Populating the bootstrap slots makes the real syncSessionProvider
  // constructible — reading connectionStatusStreamProvider goes through the
  // override and watches it.
  container.read(loadedLocalStoreProvider.notifier).state = _FakeLocalStore();
  container.read(loadedSessionConfigProvider.notifier).state =
      const SyncSessionConfig(
    deviceId: 'device-1',
    host: '192.168.1.10',
    port: 9443,
  );
  expect(
    container.read(connectionStatusStreamProvider),
    equals(container.read(syncSessionProvider).status),
    reason:
        'without connectionStatusOverrides() in the root scope the '
        'connection status strip would be permanently 离线 (kernel '
        'placeholder stream, not MobileSyncSession.status). Note: '
        'equality is controller identity — each `.stream` access wraps '
        'the source controller in a fresh _BroadcastStream, so `same` '
        'would be wrong; the controller IS the status source.',
  );
}
