// T-33 (Issue #56, AC-T33-2): widget tests for the "hubs discovered on this
// network" section at the top of the manual pairing fallback page.
//
// * renders hostname + ip:port tiles from the kernel DiscoveryRepository
//   (injected through the mdnsProvider seam),
// * tapping a tile pre-fills the host:port input,
// * an empty / timed-out discovery collapses the section (manual path),
// * a pending discovery keeps the page usable.
library;

import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/manual/manual_pairing_page.dart';
import 'package:qcopy_app/features/pairing/pairing_providers.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _FakeScanner implements QrScannerController {
  @override
  Stream<String> get detections => const Stream.empty();

  @override
  Future<bool> requestCameraAccess() async => true;

  @override
  void toggleTorch(bool on) {}
}

class _FakeTransport implements PairingTransport {
  @override
  void setEndpoint(String host, int port) {}
  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) async =>
      const PairingHelloResponse(
        serverId: 'srv-0001',
        serverFingerprint: 'a1b2c3d4e5f6a7b8',
        protoVersion: 'v1',
        serverPubkeySpake2Base64: 'AAAA',
      );

  @override
  Future<PairingCompleteResponse> complete(
          PairingCompleteRequest request) async =>
      const PairingCompleteResponse(
        deviceId: 'dev-0001',
        serverCertPem: 'cert-pem',
        serverSignature: 'sig',
        pairedAt: 0,
      );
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
  @override
  Future<String?> getFingerprint() async => null;

  @override
  Future<void> setFingerprint(String fingerprint) async {}

  @override
  Future<void> close() async {}
}

class _FakeDeviceIdStore implements DeviceIdStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String deviceId) async {}
}

class _FixedClock {
  _FixedClock(this.value);
  final DateTime value;
  DateTime now() => value;
}

class _AlwaysZeroRandom implements Random {
  @override
  int nextInt(int max) => 0;

  @override
  double nextDouble() => 0;

  @override
  bool nextBool() => false;
}

/// mDNS seam double: replies with [servers], or hangs forever when
/// [hang] is set (drives the loading state).
class _FakeMdns implements MdnsInterface {
  _FakeMdns({this.servers = const [], this.hang = false});

  final List<DiscoveredServer> servers;
  final bool hang;

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (hang) {
      // Never completes: the section must keep rendering the searching hint.
      await Completer<void>().future;
    }
    return servers;
  }
}

/// Fixed at 47s past the epoch minute → 13s left in the TOTP window.
final _kClock = _FixedClock(
    DateTime.fromMillisecondsSinceEpoch(47_000, isUtc: true));

const _kHubA = DiscoveredServer(
  hostname: 'QCopy-a1b2c3d4',
  ip: '192.168.1.10',
  port: 8443,
  serverId: 'a1b2c3d4e5f6a7b8',
);

const _kHubB = DiscoveredServer(
  hostname: 'QCopy-ffff000011112222',
  ip: '10.0.0.7',
  port: 9000,
  // Contract v1.2.1 §6: TXT `port` is the LAN gateway, `api_port` is REST —
  // pairing has to prefill the REST one.
  apiPort: 8443,
  serverId: 'ffff000011112222',
);

Future<void> _pumpManual(
  WidgetTester tester, {
  required MdnsInterface mdns,
}) async {
  final keystore = _FakeKeystore();
  final fpStore = _FakeFingerprintStore();
  final container = ProviderContainer(overrides: [
    qrScannerProvider.overrideWithValue(_FakeScanner()),
    keystoreProvider.overrideWithValue(keystore),
    fingerprintStoreProvider.overrideWithValue(fpStore),
    deviceIdStoreProvider.overrideWithValue(_FakeDeviceIdStore()),
    pairingServiceProvider.overrideWithValue(PairingService(
      transport: _FakeTransport(),
      spake2: _StaticSpake2(),
      keystore: keystore,
      fingerprintStore: fpStore,
      random: _AlwaysZeroRandom(),
    )),
    pairingClockProvider.overrideWithValue(_kClock.now),
    mdnsProvider.overrideWithValue(mdns),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const ManualPairingPage(),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets(
      'AC-T33-2: renders the discovered-hub tiles (hostname + ip:port) at '
      'the top of the manual page', (tester) async {
    await _pumpManual(
      tester,
      mdns: _FakeMdns(servers: [_kHubA, _kHubB]),
    );

    expect(find.byKey(const Key('discoveredHubsSection')), findsOneWidget);
    // Scoped to the section: the host input's hint text is also
    // "192.168.1.10:8443", so tile assertions must not leak to the page.
    final section = find.byKey(const Key('discoveredHubsSection'));
    expect(
      find.descendant(of: section, matching: find.text('QCopy-a1b2c3d4')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: section, matching: find.text('192.168.1.10:8443')),
      findsOneWidget,
    );
    expect(
      find.descendant(
          of: section, matching: find.text('QCopy-ffff000011112222')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: section, matching: find.text('10.0.0.7:9000')),
      findsOneWidget,
    );
    // The manual form itself stays intact below the section.
    expect(find.byKey(const Key('manualHostField')), findsOneWidget);
  });

  testWidgets(
      'AC-T33-2: tapping a discovered hub pre-fills host:port into the '
      'address input', (tester) async {
    await _pumpManual(
      tester,
      mdns: _FakeMdns(servers: [_kHubA, _kHubB]),
    );

    await tester.tap(find.byKey(const Key('discoveredHubTile1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final field = tester.widget<TextField>(
      find.byKey(const Key('manualHostField')),
    );
    expect(field.controller!.text, '10.0.0.7:8443');

    // The prefill flows through the shared form state: a valid host:port
    // plus a pasted code must enable submit (existing T-32 logic untouched).
    expect(
      tester.widget<FilledButton>(
        find.ancestor(
          of: find.text(
              AppLocalizations.of(tester.element(
                      find.byKey(const Key('manualHostField'))))!
                  .pairingManualSubmit),
          matching: find.byType(FilledButton),
        ),
      ).onPressed,
      isNull, // No TOTP digits yet → still disabled.
    );
  });

  testWidgets(
      'AC-T33-1: an empty / timed-out discovery collapses the section so the '
      'manual path stays the only route', (tester) async {
    await _pumpManual(tester, mdns: _FakeMdns(servers: const []));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('discoveredHubsSection')), findsNothing);
    expect(find.byKey(const Key('manualHostField')), findsOneWidget);
  });

  testWidgets(
      'a pending discovery shows the searching hint without breaking the '
      'manual form', (tester) async {
    await _pumpManual(tester, mdns: _FakeMdns(hang: true));

    expect(find.byKey(const Key('discoveredHubsSearching')), findsOneWidget);
    expect(find.byKey(const Key('manualHostField')), findsOneWidget);
  });
}
