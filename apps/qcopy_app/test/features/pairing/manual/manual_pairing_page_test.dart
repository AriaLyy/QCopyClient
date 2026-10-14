// T-32 (UI design §5.2 step-f1): widget tests for the manual host:port + TOTP
// fallback page — form validation sentinels, the six-cell code input with
// paste, submit enablement and the 30s expiry clearing (AC-T32-4).
library;

import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/domain/usecases/pair_via_qr.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/manual/manual_pairing_page.dart';
import 'package:qcopy_app/features/pairing/pairing_page.dart';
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

/// T-33: mDNS seam double for the discovered-hubs section — returns an empty
/// list so the section collapses and these T-32 form tests stay focused on
/// the manual-entry behaviour (no platform channels, no pending timers).
class _FakeMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    return const [];
  }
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

/// Fixed at 47s past the epoch minute → 13s left in the TOTP window.
final _kClock = _FixedClock(
    DateTime.fromMillisecondsSinceEpoch(47_000, isUtc: true));

Future<ProviderContainer> _pumpManual(
  WidgetTester tester, {
  bool overPairingPage = false,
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
    mdnsProvider.overrideWithValue(_FakeMdns()),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: overPairingPage
          ? const PairingPage()
          : const Scaffold(body: SizedBox()),
    ),
  ));
  await tester.pump();

  if (overPairingPage) {
    // Push the manual page over the pairing page (real navigation stack).
    Navigator.of(tester.element(find.byType(PairingPage)))
        .push(MaterialPageRoute(builder: (_) => const ManualPairingPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  } else {
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ManualPairingPage(),
      ),
    ));
    await tester.pump();
  }
  return container;
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(ManualPairingPage)))!;

Future<void> _frames(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 300));
}

/// In-memory clipboard double (same reason as the pairing page tests).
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

  testWidgets(
      'renders the address field, six TOTP cells and a disabled submit',
      (tester) async {
    await _pumpManual(tester);
    final l10n = _l10n(tester);

    expect(find.byKey(const Key('manualHostField')), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      expect(find.byKey(Key('totpCell$i')), findsOneWidget);
    }
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(l10n.pairingManualSubmit),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('focus-loss validation flags an invalid address (§5.3)',
      (tester) async {
    await _pumpManual(tester);
    final l10n = _l10n(tester);

    await tester.enterText(
        find.byKey(const Key('manualHostField')), 'bad host:1');
    FocusManager.instance.primaryFocus?.unfocus();
    await _frames(tester);

    expect(find.text(l10n.pairingManualHostInvalid), findsOneWidget);
  });

  testWidgets(
      'a valid address plus a pasted code enables submit and drives the flow; '
      'the page pops back once the flow leaves scanning', (tester) async {
    await _pumpManual(tester, overPairingPage: true);
    final l10n = _l10n(tester);

    await tester.enterText(
        find.byKey(const Key('manualHostField')), '192.168.1.10:8443');
    await Clipboard.setData(
        const ClipboardData(text: '123456'));
    await tester.tap(find.byKey(const Key('pasteTotp')));
    await _frames(tester);

    FilledButton submitButton() => tester.widget<FilledButton>(
          find.ancestor(
            of: find.text(l10n.pairingManualSubmit),
            matching: find.byType(FilledButton),
          ),
        );

    // Contract v1.2.1 §3.4.1: address + TOTP alone is not enough — the hub
    // resolves the invitation by its 8-char pairing_id.
    expect(submitButton().onPressed, isNull);

    await tester.enterText(
        find.byKey(const Key('manualPairingCodeField')), 'abcd2345');
    await _frames(tester);
    expect(submitButton().onPressed, isNotNull);

    await tester.ensureVisible(find.text(l10n.pairingManualSubmit));
    await tester.pump();
    await tester.tap(find.text(l10n.pairingManualSubmit));
    await _frames(tester);
    // Let the auto-pop exit transition finish (listener fires on the flow
    // emission, maybePop starts on the next frame).
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Manual submit reached the handshake → the page auto-popped back to
    // the pairing page which now shows the fingerprint confirm view.
    expect(find.byType(ManualPairingPage), findsNothing);
    expect(find.byType(PairingPage), findsOneWidget);
    expect(find.text(l10n.pairingFingerprintTitle), findsOneWidget);
  });

  testWidgets(
      'typing digits fills the cells one by one and backspace removes',
      (tester) async {
    await _pumpManual(tester);

    for (var i = 0; i < 3; i++) {
      await tester.enterText(find.byKey(Key('totpCell$i')), '${i + 1}');
      await tester.pump();
    }
    expect(
        find.descendant(
          of: find.byKey(const Key('totpCell0')),
          matching: find.text('1'),
        ),
        findsOneWidget);

    // Backspace in the last filled cell.
    await tester.enterText(find.byKey(const Key('totpCell2')), '');
    await tester.pump();
    final l10n = _l10n(tester);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(l10n.pairingManualSubmit),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets(
      'the 30s window expiry clears the digits and shows the refresh toast',
      (tester) async {
    await _pumpManual(tester);
    final l10n = _l10n(tester);

    await Clipboard.setData(const ClipboardData(text: '123456'));
    await tester.tap(find.byKey(const Key('pasteTotp')));
    await _frames(tester);
    expect(find.text(l10n.pairingManualCountdown(13)), findsOneWidget);

    // Advance past the window boundary (13 ticks to the rollover + one to
    // land inside the fresh window).
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await _frames(tester);

    expect(find.text(l10n.pairingManualExpiredToast), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(l10n.pairingManualSubmit),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });
}
