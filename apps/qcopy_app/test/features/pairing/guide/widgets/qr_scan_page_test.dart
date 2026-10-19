// The mobile scan surface: camera permission states, payload extraction, and
// the discovery step's two pairing entries on mobile against the single manual
// entry on desktop.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart' show qrScannerProvider;
import 'package:qcopy_app/domain/seams/qr_scanner.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/qr_scan_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

const _validQr = 'qcopy://pair?host=10.0.0.9&port=9443&api_port=8443'
    '&pairing_id=ABCD2345&totp=246810'
    '&fp=aaaaaaaaaaaaaaaa&ttl=300&proto=v1';

class _FakeScanner implements QrScannerController {
  _FakeScanner({this.granted = true});
  final bool granted;
  final feed = StreamController<String>.broadcast();
  int stopCalls = 0;
  int accessCalls = 0;

  @override
  Stream<String> get detections => feed.stream;

  @override
  Future<bool> requestCameraAccess() async {
    accessCalls++;
    return granted;
  }

  @override
  Future<void> stop() async => stopCalls++;

  @override
  void toggleTorch(bool on) {}
}

/// Opens the scan page through a host button; [result] reads what the push
/// resolved with once the page pops.
Future<({QrPayload? Function() result})> _openScan(
  WidgetTester tester,
  QrScannerController scanner,
) async {
  QrPayload? captured;
  final container = ProviderContainer(overrides: [
    qrScannerProvider.overrideWith((ref) => scanner),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate],
        supportedLocales: const [Locale('en')],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => captured = await showQrScanPage(context),
            child: const Text('open-scanner'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open-scanner'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return (result: () => captured);
}

Future<void> _pumpGuideAt(WidgetTester tester, TargetPlatform host) async {
  debugDefaultTargetPlatformOverride = host;

  final container = ProviderContainer(overrides: [
    pairingGuideMdnsProvider
        .overrideWith((ref) => _IdleMdns()),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate],
        supportedLocales: const [Locale('en')],
        home: const PairingGuidePage(),
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

class _IdleMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      const [];
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('QrScanPage camera states', () {
    testWidgets('a valid pairing QR pops the parsed payload and frees the camera',
        (tester) async {
      final scanner = _FakeScanner();
      final scan = await _openScan(tester, scanner);

      expect(find.text('Scan the pairing QR code'), findsOneWidget);

      scanner.feed.add(_validQr);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(scan.result()?.pairingId, 'ABCD2345');
      expect(scan.result()?.port, 9443);
      expect(scan.result()?.restPort, 8443);
      expect(scan.result()?.totp, '246810');
      expect(scan.result()?.fp, 'aaaaaaaaaaaaaaaa');
      // The camera is freed when the route is really gone, i.e. after the
      // pop transition finishes unmounting the page.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(scanner.stopCalls, 1);
      await scanner.feed.close();
    });

    testWidgets('denied camera shows guidance, not a dead end', (tester) async {
      final scanner = _FakeScanner(granted: false);
      final scan = await _openScan(tester, scanner);

      expect(find.text('Camera permission not granted'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Enter manually instead'), findsOneWidget);
      expect(scanner.accessCalls, 1);

      await tester.tap(find.text('Enter manually instead'));
      await tester.pump();
      expect(scan.result(), isNull);
      await scanner.feed.close();
    });

    testWidgets('a foreign QR keeps scanning and warns', (tester) async {
      final scanner = _FakeScanner();
      final scan = await _openScan(tester, scanner);

      scanner.feed.add('https://example.com/not-a-pairing-code');
      await tester.pump();

      expect(find.text('That was not a QCopy pairing QR — aim at the code on '
          'the hub dashboard.'), findsOneWidget);
      expect(scan.result(), isNull);
      expect(find.byType(QrScanPage), findsOneWidget);
      await scanner.feed.close();
    });
  });

  group('discovery step entries', () {
    // The binding checks foundation debug vars at the end of each test body,
    // before tearDown — so the override is cleared in-body.
    testWidgets('mobile offers scan and manual', (tester) async {
      await _pumpGuideAt(tester, TargetPlatform.android);

      expect(find.text('Scan QR code'), findsOneWidget);
      expect(find.text('Enter address manually'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('desktop keeps the single manual entry', (tester) async {
      await _pumpGuideAt(tester, TargetPlatform.windows);

      expect(find.text('Scan QR code'), findsNothing);
      expect(find.text('Enter address manually'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
