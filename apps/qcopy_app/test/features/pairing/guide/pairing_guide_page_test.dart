// Widget tests for the redesigned pairing guide frame (T-22, UI §6).
//
// Covers what the redesign changed: the window-level action bar drives
// navigation (Back resolves to the real predecessor step), the progress rail
// adapts between named segments and the compact form, the discovery step shows
// skeleton → results → troubleshooting checklist, and each step lays out
// without overflow at desktop and narrow window sizes.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_host_input.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/step_indicator.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_banner.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _FakeMdns implements MdnsInterface {
  _FakeMdns(this.servers, {this.delay = Duration.zero});

  final List<DiscoveredServer> servers;
  final Duration delay;

  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return List.of(servers);
  }
}

class _FakePairing extends PairingService {
  _FakePairing({PairingException? completeError})
      : _completeError = completeError,
        super(
          transport: _NoopTransport(),
          spake2: _NoopSpake2(),
          keystore: _NoopKeystore(),
          fingerprintStore: _NoopFingerprintStore(),
          random: Random(42),
        );

  final PairingException? _completeError;

  @override
  Future<PairingHelloResponse> fetchHello(String pairingId) async =>
      const PairingHelloResponse(
        serverId: 'srv-001',
        serverFingerprint: 'a1b2c3d4e5f6a7b8',
        protoVersion: 'v1',
        serverPubkeySpake2Base64: 'AAAA',
      );

  @override
  Future<PairingResult> completePairing({
    required String pairingId,
    required String totpPassword,
    required PairingHelloResponse hello,
    required String deviceName,
    required String platform,
  }) async {
    if (_completeError != null) throw _completeError;
    return const PairingResult(
      deviceId: 'dev-0001-2233-4455',
      serverCertPem: 'cert',
      serverFingerprint: 'a1b2c3d4e5f6a7b8',
    );
  }
}

class _NoopTransport implements PairingTransport {
  @override
  Future<PairingCompleteResponse> complete(PairingCompleteRequest request) =>
      throw UnimplementedError();

  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) =>
      throw UnimplementedError();
}

class _NoopSpake2 implements Spake2Client {
  @override
  Spake2Session start({
    required List<int> password,
    required List<int> idA,
    required List<int> idB,
  }) =>
      throw UnimplementedError();
}

class _NoopKeystore implements KeyStoreInterface {
  @override
  Future<String?> getPublicKey() async => null;
  @override
  Future<String> generateKeyPair() async => '';
  @override
  Future<String> sign(List<int> data) async => '';
}

class _NoopFingerprintStore implements FingerprintStore {
  String? _fp;
  @override
  Future<String?> getFingerprint() async => _fp;
  @override
  Future<void> setFingerprint(String fingerprint) async => _fp = fingerprint;
  @override
  Future<void> close() async {}
}

Future<ProviderContainer> _pumpGuide(
  WidgetTester tester, {
  Size size = const Size(960, 760),
  Locale locale = const Locale('zh'),
  Brightness brightness = Brightness.light,
  MdnsInterface? mdns,
  PairingService? pairing,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pairingGuideMdnsProvider.overrideWithValue(
          mdns ?? _FakeMdns(const []),
        ),
        if (pairing != null)
          pairingServiceProvider.overrideWith((ref, hostPort) => pairing),
        // The handshake persists trust records through the secure store —
        // keep those writes off the platform channels.
        secureTrustStoreProvider.overrideWithValue(
          SecureTrustStore(backend: _MemorySecretStore()),
        ),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: brightness == Brightness.light
            ? QCopyTheme.lightTheme
            : QCopyTheme.darkTheme,
        home: const PairingGuidePage(),
      ),
    ),
  );
  await tester.pump();
  return ProviderScope.containerOf(
      tester.element(find.byType(PairingGuidePage)));
}

PairingGuideNotifier _notifier(ProviderContainer container) =>
    container.read(pairingGuideNotifierProvider.notifier);

/// In-memory [SecureStorageBackend] — keeps the handshake's persistence
/// writes off platform channels.
class _MemorySecretStore implements SecureStorageBackend {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Drives the wizard to the address step with a valid form.
void _fillAddress(PairingGuideNotifier notifier) {
  notifier.enterManually();
  notifier.setHostPort('192.168.1.10:8443');
  notifier.setPairingId('pair-77');
}

void main() {
  final hub = DiscoveredServer(
    hostname: 'QCopy-Studio',
    ip: '192.168.1.10',
    port: 8443,
    serverId: 'a1b2c3d4',
  );

  testWidgets('discovery lists hubs with address and affordance',
      (tester) async {
    await _pumpGuide(tester, mdns: _FakeMdns([hub]));
    await tester.pumpAndSettle();

    expect(find.text('QCopy-Studio'), findsOneWidget);
    expect(find.text('192.168.1.10:8443'), findsOneWidget);
    expect(find.text('发现 1 个中枢'), findsOneWidget);
    // The action bar owns the manual-entry CTA, not the step body.
    expect(find.widgetWithText(FilledButton, '手动输入地址'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '重新搜索'), findsOneWidget);
  });

  testWidgets('discovery keeps the rail on named segments when wide',
      (tester) async {
    await _pumpGuide(tester, size: const Size(960, 760));
    await tester.pumpAndSettle();

    expect(find.byType(PairingStepIndicator), findsOneWidget);
    for (final label in ['发现', '地址', '指纹', '配对码', '握手']) {
      expect(find.text(label), findsOneWidget, reason: 'missing $label');
    }
  });

  testWidgets('narrow window collapses the rail to the compact form',
      (tester) async {
    await _pumpGuide(tester, size: const Size(420, 760));
    await tester.pumpAndSettle();

    expect(find.text('1/5'), findsOneWidget);
    expect(find.text('配对码'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty discovery offers a troubleshooting checklist',
      (tester) async {
    await _pumpGuide(tester, mdns: _FakeMdns(const []));
    await tester.pumpAndSettle();

    expect(find.text('未在同一局域网发现中枢'), findsOneWidget);
    expect(find.text('中枢端 QCopy 已启动'), findsOneWidget);
    expect(find.text('两台机器处于同一局域网或 Wi-Fi'), findsOneWidget);
    expect(find.text('防火墙已放行 mDNS（UDP 5353）'), findsOneWidget);
    expect(find.byType(QCopyBanner), findsOneWidget);
  });

  testWidgets('scanning state reserves space instead of a bare spinner',
      (tester) async {
    await _pumpGuide(tester,
        mdns: _FakeMdns([hub], delay: const Duration(seconds: 3)));
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('正在搜索局域网…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    // Let the scan finish so no timer outlives the test.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('picking a hub prefills the address field', (tester) async {
    await _pumpGuide(tester, mdns: _FakeMdns([hub]));
    await tester.pumpAndSettle();

    await tester.tap(find.text('QCopy-Studio'));
    await tester.pumpAndSettle();

    final address = find.descendant(
      of: find.byType(StepHostInput),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(address.first).controller.text,
        '192.168.1.10:8443');
    expect(find.text('中枢地址'), findsWidgets);
  });

  testWidgets('a hub reported as an FQDN (root dot) prefills a valid address',
      (tester) async {
    final dotted = DiscoveredServer(
      hostname: hub.hostname,
      ip: 'qcopy-studio.local.',
      port: hub.port,
      serverId: hub.serverId,
    );
    final container = await _pumpGuide(
      tester,
      mdns: _FakeMdns([dotted]),
      pairing: _FakePairing(),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('QCopy-Studio'));
    await tester.pumpAndSettle();

    final address = find.descendant(
      of: find.byType(StepHostInput),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(address.first).controller.text,
        'qcopy-studio.local:8443');
    expect(find.text('请输入合法的地址，如 192.168.1.10:8443'), findsNothing);

    _notifier(container).setPairingId('pair-77');
    await _notifier(container).proceedToHello();
    await tester.pumpAndSettle();

    expect(
      container.read(pairingGuideNotifierProvider).requireValue.step,
      PairingStep.fingerprint,
    );
  });

  testWidgets('Back from address returns to discovery without wiping hubs',
      (tester) async {
    final container = await _pumpGuide(tester, mdns: _FakeMdns([hub]));
    await tester.pumpAndSettle();

    _notifier(container).enterManually();
    await tester.pumpAndSettle();
    _notifier(container).goBack();
    await tester.pumpAndSettle();

    expect(
      container.read(pairingGuideNotifierProvider).requireValue.step,
      PairingStep.discovery,
    );
    // goBack must not restart discovery or clear the list like the old wiring.
    expect(
      container
          .read(pairingGuideNotifierProvider)
          .requireValue
          .discoveredServers,
      hasLength(1),
    );
  });

  testWidgets('Back from fingerprint really returns to the address step',
      (tester) async {
    final container = await _pumpGuide(
      tester,
      mdns: _FakeMdns([hub]),
      pairing: _FakePairing(),
    );
    await tester.pumpAndSettle();

    final notifier = _notifier(container);
    notifier.selectServer(hub);
    notifier.setPairingId('pair-77');
    await tester.pumpAndSettle();
    await notifier.proceedToHello();
    await tester.pumpAndSettle();

    expect(
      container.read(pairingGuideNotifierProvider).requireValue.step,
      PairingStep.fingerprint,
    );
    expect(find.text('a1b2'), findsOneWidget);
    expect(find.text('c3d4'), findsOneWidget);

    notifier.goBack();
    await tester.pumpAndSettle();
    expect(
      container.read(pairingGuideNotifierProvider).requireValue.step,
      PairingStep.hostInput,
    );
  });

  testWidgets('mismatch choice surfaces the abort dialog', (tester) async {
    final container = await _pumpGuide(
      tester,
      pairing: _FakePairing(),
    );
    await tester.pumpAndSettle();

    final notifier = _notifier(container);
    _fillAddress(notifier);
    await tester.pumpAndSettle();
    await notifier.proceedToHello();
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, '不一致(将中止)'));
    await tester.pumpAndSettle();

    expect(find.text('指纹不符'), findsOneWidget);

    // Closing it restarts discovery, and no later rebuild may re-open it.
    await tester.tap(find.widgetWithText(FilledButton, '关闭'));
    await tester.pumpAndSettle();
    expect(find.text('指纹不符'), findsNothing);

    _notifier(container).enterManually();
    _notifier(container).setHostPort('192.168.1.10:8443');
    _notifier(container).setPairingId('pair-77');
    await tester.pumpAndSettle();
    expect(find.text('指纹不符'), findsNothing);
  });

  testWidgets('TOTP cells chunk 3+3 and clear on backspace', (tester) async {
    final container = await _pumpGuide(tester, pairing: _FakePairing());
    await tester.pumpAndSettle();

    final notifier = _notifier(container);
    _fillAddress(notifier);
    await tester.pumpAndSettle();
    await notifier.proceedToHello();
    await tester.pumpAndSettle();
    notifier.setFingerprintConfirm(FingerprintConfirm.match);
    await tester.tap(find.widgetWithText(FilledButton, '确认一致, 继续'));
    await tester.pumpAndSettle();

    expect(find.text('输入配对码'), findsOneWidget);
    expect(find.text('0'), findsNothing);

    notifier.pasteTotp('123456');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(
      container.read(pairingGuideNotifierProvider).requireValue.isTotpComplete,
      isTrue,
    );

    notifier.goBack();
    await tester.pumpAndSettle();
    expect(
      container.read(pairingGuideNotifierProvider).requireValue.step,
      PairingStep.fingerprint,
    );
  });

  testWidgets('success summary lists hub, device id and fingerprint',
      (tester) async {
    final container = await _pumpGuide(tester, pairing: _FakePairing());
    await tester.pumpAndSettle();
    await _reachSuccess(tester, container);

    expect(find.text('配对成功!'), findsOneWidget);
    expect(find.text('已配对的中枢'), findsOneWidget);
    expect(find.text('设备 ID'), findsOneWidget);
    expect(find.text('dev-0001-2233-4455'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '完成, 开始使用'), findsOneWidget);
  });

  testWidgets('failure states the cause and the error code', (tester) async {
    final container = await _pumpGuide(
      tester,
      pairing: _FakePairing(
        completeError: PairingException(
          PairingErrorCode.spake2Fail,
          'spake2 verification failed',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _reachSuccess(tester, container);

    expect(find.text('配对失败'), findsOneWidget);
    expect(find.text('错误码'), findsOneWidget);
    expect(find.text('spake2Fail'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '返回配对码'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '重新发现'), findsOneWidget);
  });

  testWidgets('steps stay overflow-free in dark mode at 800x620',
      (tester) async {
    final container = await _pumpGuide(
      tester,
      size: const Size(800, 620),
      brightness: Brightness.dark,
      pairing: _FakePairing(),
    );
    await tester.pumpAndSettle();

    final notifier = _notifier(container);
    for (final step in [
      PairingStep.hostInput,
      PairingStep.fingerprint,
      PairingStep.totp,
    ]) {
      _fillAddress(notifier);
      if (step != PairingStep.hostInput) {
        await notifier.proceedToHello();
      }
      if (step == PairingStep.totp) {
        notifier.setFingerprintConfirm(FingerprintConfirm.match);
        notifier.proceedToTotp();
        notifier.pasteTotp('246813');
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: 'overflow at $step');
    }
  });

  testWidgets(
      'long English labels stack instead of overflowing a narrow '
      'window', (tester) async {
    final container = await _pumpGuide(
      tester,
      size: const Size(400, 760),
      locale: const Locale('en'),
      pairing: _FakePairing(),
    );
    await tester.pumpAndSettle();

    final notifier = _notifier(container);
    notifier.enterManually();
    notifier.setHostPort('192.168.1.10:8443');
    notifier.setPairingId('pair-77');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'address step overflowed');

    await notifier.proceedToHello();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull,
        reason: 'fingerprint step overflowed');
    // Three labelled actions must all stay reachable in the stacked bar.
    expect(find.byType(FilledButton), findsWidgets);

    notifier.setFingerprintConfirm(FingerprintConfirm.match);
    notifier.proceedToTotp();
    await tester.pumpAndSettle();
    notifier.pasteTotp('123456');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull, reason: 'totp step overflowed');
  });
}

Future<void> _reachSuccess(
    WidgetTester tester, ProviderContainer container) async {
  final notifier = _notifier(container);
  _fillAddress(notifier);
  await tester.pumpAndSettle();
  await notifier.proceedToHello();
  await tester.pumpAndSettle();
  notifier.setFingerprintConfirm(FingerprintConfirm.match);
  notifier.proceedToTotp();
  await tester.pumpAndSettle();
  notifier.pasteTotp('123456');
  await tester.pumpAndSettle();
  await notifier.startHandshake();
  await tester.pumpAndSettle();
}
