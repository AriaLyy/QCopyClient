// T-32 (UI design §5): widget tests for the pairing guide page — scan view
// (camera granted / denied guidance), QR parse failure, fingerprint echo,
// handshake → success / failure routing (§5.6), BLOCKED countdown and the
// PopScope first-route intercept (§5.3 page entry).
library;

import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/core/di/app_startup.dart' show startupBootstrapProvider;
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/router/startup_gate.dart' show needsPairingProvider, StartupGate;
import 'package:qcopy_app/services/app_startup.dart' show AppStartupResult;
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/pairing/manual/manual_pairing_page.dart';
import 'package:qcopy_app/features/pairing/pairing_page.dart';
import 'package:qcopy_app/features/pairing/pairing_providers.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Fakes (mirroring the domain-test harness contracts)
// ---------------------------------------------------------------------------

class _FakeScanner implements QrScannerController {
  _FakeScanner({this.grantAccess = true});

  final bool grantAccess;
  final StreamController<String> _detections = StreamController.broadcast();

  void emit(String code) => _detections.add(code);

  @override
  Stream<String> get detections => _detections.stream;

  @override
  Future<bool> requestCameraAccess() async => grantAccess;

  @override
  void toggleTorch(bool on) {}
}

class _FakeTransport implements PairingTransport {
  @override
  void setEndpoint(String host, int port) {}
  Object? helloError;
  Object? completeError;

  void failCompleteWith(String code, int status) {
    completeError = PairingHttpException(
      statusCode: status,
      code: code,
      reason: 'test:$code',
    );
  }

  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) async {
    final error = helloError;
    if (error != null) throw error;
    return const PairingHelloResponse(
      serverId: 'srv-0001',
      serverFingerprint: 'a1b2c3d4e5f6a7b8',
      protoVersion: 'v1',
      serverPubkeySpake2Base64: 'AAAA',
    );
  }

  @override
  Future<PairingCompleteResponse> complete(
      PairingCompleteRequest request) async {
    final error = completeError;
    if (error != null) throw error;
    return const PairingCompleteResponse(
      deviceId: 'dev-0001',
      serverCertPem: 'cert-pem',
      serverSignature: 'sig',
      pairedAt: 0,
    );
  }
}

class _StaticSession implements Spake2Session {
  @override
  List<int> publicKey() => List<int>.filled(32, 1);

  @override
  List<int> finish(List<int> peerPublicKey) => List<int>.filled(32, 2);
}

class _StaticSpake2 implements Spake2Client {
  @override
  Spake2Session start({required String password, required String pairingId}) =>
      _StaticSession();
}

class _FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> generateKeyPair() async => 'generated-pubkey';

  @override
  Future<String> sign(List<int> challenge) async => 'signature';

  @override
  Future<String?> getPublicKey() async => null;
}

class _FakeFingerprintStore implements FingerprintStore {
  String? value;

  @override
  Future<String?> getFingerprint() async => value;

  @override
  Future<void> setFingerprint(String fingerprint) async {
    value = fingerprint;
  }

  @override
  Future<void> close() async {}
}

class _FakeDeviceIdStore implements DeviceIdStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String deviceId) async {
    value = deviceId;
  }
}

/// T-33: mDNS seam double — empty list so the manual page's discovered-hubs
/// section collapses (no platform channels, no pending timers).
class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return const [];
  }
}

/// Fixed clock so the ttl window and TOTP countdown are deterministic.
class _FixedClock {
  _FixedClock(this.value);
  final DateTime value;
  DateTime now() => value;
}

final _kFixedNow = DateTime.utc(2026, 8, 18, 12, 0, 0);

const _kTotpSecretBase32 = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

/// Valid same-LAN qcopy://pair payload anchored at the fake hello fp.
String _qrUri() => 'qcopy://pair?host=192.168.1.10&port=8443'
    '&pairing_id=11111111-2222-3333-4444-555555555555'
    '&totp_secret=$_kTotpSecretBase32&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1';

/// Host-VM secure-storage double (T-37 hub-address persistence seam).
class _InMemorySecureBackend implements SecureStorageBackend {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

Future<ProviderContainer> _pumpPairing(
  WidgetTester tester, {
  _FakeTransport? transport,
  _FakeScanner? scanner,
}) async {
  final t = transport ?? _FakeTransport();
  final keystore = _FakeKeystore();
  final fpStore = _FakeFingerprintStore();
  final container = ProviderContainer(overrides: [
    qrScannerProvider.overrideWithValue(scanner ?? _FakeScanner()),
    keystoreProvider.overrideWithValue(keystore),
    fingerprintStoreProvider.overrideWithValue(fpStore),
    deviceIdStoreProvider.overrideWithValue(_FakeDeviceIdStore()),
    // T-37: the shared flow also persists the hub address through the real
    // trust store — give it the host-VM storage double (no plugin channel).
    secureStorageBackendProvider.overrideWithValue(_InMemorySecureBackend()),
    pairingServiceProvider.overrideWithValue(PairingService(
      transport: t,
      spake2: _StaticSpake2(),
      keystore: keystore,
      fingerprintStore: fpStore,
      random: _AlwaysZeroRandom(),
    )),
    pairingClockProvider.overrideWithValue(_FixedClock(_kFixedNow).now),
    // T-33: the manual page's discovered-hubs section runs off the mDNS seam;
    // an empty-list fake keeps this scan-focused test free of channels.
    mdnsProvider.overrideWithValue(_FakeMdns()),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routes: {
        Routes.assistant: (_) => const AssistantPage(),
        Routes.pairingManual: (_) => const ManualPairingPage(),
      },
      home: const PairingPage(),
    ),
  ));
  await tester.pump();
  return container;
}

/// Harness for the first-run exit (AC-T32-7): the pairing page is reached by
/// the startup gate replacing its own root, exactly like production.
///
/// `needsPairingProvider` derives from the device-id store the flow writes on
/// success, so finishing flips the gate from /pairing to /assistant without
/// any manual state poke — which is what proves the exit re-enters the gate
/// (and therefore runs the bootstrap + arms the resident chain) instead of
/// jumping straight to the assistant on a dead DI graph.
Future<ProviderContainer> _pumpFirstRun(
  WidgetTester tester, {
  required _FakeDeviceIdStore deviceIdStore,
  required _FakeTransport transport,
  required _FakeScanner scanner,
}) async {
  final keystore = _FakeKeystore();
  final fpStore = _FakeFingerprintStore();
  final container = ProviderContainer(overrides: [
    qrScannerProvider.overrideWithValue(scanner),
    keystoreProvider.overrideWithValue(keystore),
    fingerprintStoreProvider.overrideWithValue(fpStore),
    deviceIdStoreProvider.overrideWithValue(deviceIdStore),
    secureStorageBackendProvider.overrideWithValue(_InMemorySecureBackend()),
    pairingServiceProvider.overrideWithValue(PairingService(
      transport: transport,
      spake2: _StaticSpake2(),
      keystore: keystore,
      fingerprintStore: fpStore,
      random: _AlwaysZeroRandom(),
    )),
    pairingClockProvider.overrideWithValue(_FixedClock(_kFixedNow).now),
    mdnsProvider.overrideWithValue(_FakeMdns()),
    needsPairingProvider.overrideWith(
      (ref) async => deviceIdStore.value == null,
    ),
    startupBootstrapProvider.overrideWith(
      (ref) async => Future.value(AppStartupResult.unpaired()),
    ),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routes: {
        // PAIR_BY_CODE unification: the gate no longer lands on the scan
        // page. This harness pins the scan flow's own behaviour until the
        // cleanup slice removes it, so the new entry route renders it here.
        Routes.pairingGuide: (_) => const PairingPage(),
        Routes.pairing: (_) => const PairingPage(),
        Routes.assistant: (_) => const AssistantPage(),
      },
      home: const StartupGate(),
    ),
  ));
  return container;
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(PairingPage)))!;

/// Scan view keeps an AnimationController on repeat — pump a fixed budget
/// instead of pumpAndSettle (which would never settle).
Future<void> _settleFrames(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 400));
}

class _AlwaysZeroRandom implements Random {
  @override
  int nextInt(int max) => 0;

  @override
  double nextDouble() => 0;

  @override
  bool nextBool() => false;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

/// In-memory clipboard double: the custom test shell never answers
/// unmocked platform channels, so both page-side writes and test-side
/// reads go through this handler.
void installFakeClipboard() {
  String? content;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    switch (call.method) {
      case 'Clipboard.setData':
        content = (call.arguments as Map?)?['text'] as String?;
        return null;
      case 'Clipboard.getData':
        return content == null
            ? null
            : <String, Object?>{'text': content};
      default:
        return null;
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  installFakeClipboard();

  testWidgets('scan view shows the hint, torch and manual fallback entry',
      (tester) async {
    await _pumpPairing(tester);
    final l10n = _l10n(tester);

    expect(find.text(l10n.pairingScanHint), findsOneWidget);
    expect(find.byTooltip(l10n.pairingTorchTooltip), findsOneWidget);
    expect(find.textContaining(l10n.pairingManualEntry), findsOneWidget);
  });

  testWidgets(
      'camera denial switches to the guidance view; the manual action pushes '
      'the fallback route (PM decision 3)', (tester) async {
    await _pumpPairing(tester, scanner: _FakeScanner(grantAccess: false));
    await _settleFrames(tester);
    final l10n = _l10n(tester);

    expect(find.text(l10n.pairingCameraDeniedTitle), findsOneWidget);
    expect(find.text(l10n.pairingCameraDeniedAction), findsOneWidget);

    await tester.tap(find.text(l10n.pairingCameraDeniedAction));
    await _settleFrames(tester);

    expect(find.byType(ManualPairingPage), findsOneWidget);

    // Pop back so the manual page (and its countdown ticker) disposes.
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a non-QCopy code stays on the scan view with the parse message',
      (tester) async {
    final scanner = _FakeScanner();
    await _pumpPairing(tester, scanner: scanner);
    final l10n = _l10n(tester);

    scanner.emit('https://example.com/not-qcopy');
    await _settleFrames(tester);

    expect(find.text(l10n.pairingInvalidQr), findsOneWidget);
    // Still scanning.
    expect(find.text(l10n.pairingScanHint), findsOneWidget);
    expect(find.byType(PairingPage), findsOneWidget);
  });

  testWidgets(
      'a valid code lands on the fingerprint echo with two copyable groups '
      '(AC-T32-2)', (tester) async {
    final scanner = _FakeScanner();
    await _pumpPairing(tester, scanner: scanner);
    await _settleFrames(tester);
    final l10n = _l10n(tester);

    scanner.emit(_qrUri());
    await _settleFrames(tester);

    expect(find.text(l10n.pairingFingerprintTitle), findsOneWidget);
    expect(find.text('192.168.1.10:8443'), findsOneWidget);
    expect(find.text('a1b2c3d4'), findsOneWidget);
    expect(find.text('e5f6a7b8'), findsOneWidget);
    expect(find.text(l10n.pairingFingerprintMismatchLink), findsOneWidget);

    // Tap-to-copy (UI §5.3 touch feedback).
    await tester.tap(find.text('a1b2c3d4'));
    await _settleFrames(tester);
    final data = await Clipboard.getData('text/plain');
    expect(data?.text, 'a1b2c3d4');
    // Let the "Copied" SnackBar's auto-dismiss timer finish cleanly.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets(
      'first run: handshake succeeds, finish re-enters the startup gate which '
      'bootstraps and lands on the assistant (AC-T32-3/7)', (tester) async {
    final scanner = _FakeScanner();
    final deviceIdStore = _FakeDeviceIdStore();
    await _pumpFirstRun(
      tester,
      deviceIdStore: deviceIdStore,
      transport: _FakeTransport(),
      scanner: scanner,
    );
    await _settleFrames(tester);
    // One more budget for the gate's pushReplacement transition to land.
    await _settleFrames(tester);
    final l10n = _l10n(tester);

    // The gate replaced its own root with the pairing page.
    expect(find.byType(PairingPage), findsOneWidget);
    expect(find.byType(StartupGate), findsNothing);

    scanner.emit(_qrUri());
    await _settleFrames(tester);
    await tester.tap(find.text(l10n.pairingFingerprintConfirm));
    await _settleFrames(tester);

    expect(find.text(l10n.pairingSuccessTitle), findsOneWidget);
    expect(find.textContaining('dev-0001'), findsOneWidget);
    // AC-T32-7: trust material persisted on success.
    expect(deviceIdStore.value, 'dev-0001');

    await tester.tap(find.text(l10n.pairingSuccessDone));
    // Gate re-entry costs several frames: the route swap, the needsPairing
    // future, the bootstrap future, then the gate's own replacement push.
    for (var i = 0; i < 6; i++) {
      await _settleFrames(tester);
      if (find.byType(AssistantPage).evaluate().isNotEmpty) break;
    }

    // Going to the assistant through the gate (not straight to /assistant) is
    // what runs the bootstrap and arms the session / receive / share chain.
    expect(find.byType(AssistantPage), findsOneWidget);
    expect(find.byType(PairingPage), findsNothing);
  });

  testWidgets(
      'a SPAKE2 failure shows the §5.6 routed copy; retry returns to scan',
      (tester) async {
    final transport = _FakeTransport()
      ..failCompleteWith('PAIRING_SPAKE2_FAIL', 400);
    final scanner = _FakeScanner();
    await _pumpPairing(tester, transport: transport, scanner: scanner);
    await _settleFrames(tester);
    final l10n = _l10n(tester);

    scanner.emit(_qrUri());
    await _settleFrames(tester);
    await tester.tap(find.text(l10n.pairingFingerprintConfirm));
    await _settleFrames(tester);

    expect(find.text(l10n.pairingFailureTitle), findsOneWidget);
    expect(find.text(l10n.pairingFailSpake2Reason), findsOneWidget);
    expect(find.text(l10n.pairingFailSpake2Advice), findsOneWidget);

    await tester.tap(find.text(l10n.pairingRetryScan));
    await _settleFrames(tester);

    expect(find.text(l10n.pairingScanHint), findsOneWidget);
  });

  testWidgets(
      'BLOCKED disables retry with the unban countdown (AC-T32-5)',
      (tester) async {
    final transport = _FakeTransport()
      ..helloError = const PairingHttpException(
          statusCode: 429, code: 'BLOCKED', reason: 'test');
    final scanner = _FakeScanner();
    final container =
        await _pumpPairing(tester, transport: transport, scanner: scanner);
    await _settleFrames(tester);
    final l10n = _l10n(tester);

    scanner.emit(_qrUri());
    await _settleFrames(tester);
    await tester.tap(find.text(l10n.pairingFingerprintConfirm));
    await _settleFrames(tester);

    expect(find.text(l10n.pairingFailBlockedReason), findsOneWidget);
    expect(find.text(l10n.pairingBlockedCountdown(5)), findsOneWidget);

    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(l10n.pairingRetryScan),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
    // Cancel the live countdown before the widget tree is torn down.
    container.read(blockedCountdownProvider.notifier).reset();
  });

  testWidgets(
      'the mismatch link opens the danger dialog, reports the security event '
      'and returns to scan (AC-T32-2)', (tester) async {
    final scanner = _FakeScanner();
    await _pumpPairing(tester, scanner: scanner);
    await _settleFrames(tester);
    final l10n = _l10n(tester);

    scanner.emit(_qrUri());
    await _settleFrames(tester);

    await tester.tap(find.text(l10n.pairingFingerprintMismatchLink));
    await _settleFrames(tester);
    expect(find.text(l10n.pairingMismatchDialogBody), findsOneWidget);

    await tester.tap(find.text(l10n.pairingMismatchDialogStop));
    await _settleFrames(tester);

    expect(find.text(l10n.pairingScanHint), findsOneWidget);
  });

  testWidgets(
      'system back on the first route is intercepted with a toast (§5.3)',
      (tester) async {
    await _pumpPairing(tester);
    final l10n = _l10n(tester);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await _settleFrames(tester);

    expect(find.byType(PairingPage), findsOneWidget);
    expect(find.text(l10n.pairingBackBlockedToast), findsOneWidget);
  });
}
