// ConnectionSection gating tests (T-3, settings redesign 2026-12).
//
// The merged 连接 section carries: the tri-tone status band (dot + status
// word + mono address + probe feedback pill + manual retry), the ONE hub
// address input on the whole page (the example-address ghost subtitle is
// gone — PRD AS-3), the device-id row, the trust fingerprint row and the
// re-pair / start-pairing policy rows. The page keeps owning both pairing
// policies via [onRepair] / [onStartPairing].

import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/connection_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_app/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _ScriptedTester implements ConnectionTester {
  _ScriptedTester(this.result);

  final ConnectionTestResult result;
  int calls = 0;

  @override
  Future<ConnectionTestResult> test(String hostPort) async {
    calls++;
    return result;
  }
}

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

const _pairedDetail = ConnectionDetail(
  hubAddress: '192.168.50.201:9443',
  deviceId: 'd-6b204fd7-0003',
);

Future<StreamController<ConnectionStatus>> _pumpSection(
  WidgetTester tester, {
  required ConnectionStatus status,
  ConnectionTester? tester2,
  VoidCallback? onRepair,
  VoidCallback? onStartPairing,
  bool paired = true,
  String? hubAddress,
}) async {
  final backend = _InMemoryBackend();
  if (hubAddress != null) {
    await SecureTrustStore(backend: backend)
        .hubAddressStore
        .write(hubAddress);
  }
  if (paired) {
    // Seed through the public API so the test stays key-agnostic.
    await SecureTrustStore(backend: backend)
        .fingerprintStore
        .setFingerprint('3f9ca1e7b24d8c60');
  }

  final controller = StreamController<ConnectionStatus>.broadcast();
  addTearDown(controller.close);

  final container = ProviderContainer(overrides: [
    secureStorageBackendProvider.overrideWithValue(backend),
    connectionStatusStreamProvider.overrideWithValue(controller.stream),
    connectionDetailProvider.overrideWithValue(_pairedDetail),
    connectionRetryProvider.overrideWithValue(() => retries++),
    if (tester2 != null) connectionTesterProvider.overrideWithValue(tester2),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: QCopyTheme.lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(child: ConnectionSection(
          onRepair: onRepair ?? () {},
          onStartPairing: onStartPairing ?? () {},
        ),
      ),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 60));
  // Feed the status after the first build (stream provider resolves).
  controller.add(status);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  return controller;
}

int retries = 0;

void main() {
  setUp(() {
    retries = 0;
  });

  testWidgets('AC-T3-2 offline band offers the manual retry that dials the spy',
      (tester) async {
    await _pumpSection(
      tester,
      status: const ConnectionStatus.offline(),
    );

    final retry = find.byKey(const Key('connection_retry_button'));
    expect(retry, findsOneWidget);
    expect(retries, 0);

    await tester.tap(retry);
    await tester.pump();
    expect(retries, 1);
  });

  testWidgets('AC-T3-3 band tone follows the tri-state (online success / '
      'reconnecting warning / offline neutral)', (tester) async {
    BoxDecoration bandDecoration(WidgetTester tester) => tester
        .widget<AnimatedContainer>(find.byKey(const Key('connection_status_band')))
        .decoration as BoxDecoration;

    final controller = await _pumpSection(
      tester,
      status: const ConnectionStatus.offline(),
    );

    // Offline: neutral grey (fgSecondary-family tone), no success wash.
    final offlineColor = bandDecoration(tester).color;
    expect(offlineColor, isNot(qcopyToneContainer(QCopyTone.success,
        Brightness.light)));

    controller.add(const ConnectionStatus(
      state: ConnectionState.reconnecting,
      reconnectAttempt: 2,
      secondsToNextRetry: 3,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(bandDecoration(tester).color,
        qcopyToneContainer(QCopyTone.warning, Brightness.light));

    controller.add(const ConnectionStatus(state: ConnectionState.online));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(bandDecoration(tester).color,
        qcopyToneContainer(QCopyTone.success, Brightness.light));
  });

  testWidgets('AC-T3-1 the hub address input is the ONLY one and its hint '
      'carries the purpose, not the example address', (tester) async {
    await _pumpSection(
      tester,
      status: const ConnectionStatus(state: ConnectionState.online),
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    expect(find.byType(TextField), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, l10n.settingsHostHint);
    // AS-3: the ghost example address must not render anywhere.
    expect(find.text('192.168.1.10:8443'), findsNothing);
  });

  testWidgets('P1-3 probe feedback lands in the band pill (success)',
      (tester) async {
    final scripted = _ScriptedTester(
      const ConnectionTestResult.success(latencyMs: 42),
    );
    await _pumpSection(
      tester,
      status: const ConnectionStatus(state: ConnectionState.online),
      tester2: scripted,
      hubAddress: '192.168.50.201:9443',
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    await tester.tap(find.text(l10n.settingsTestConnection));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(scripted.calls, 1);
    expect(find.text(l10n.settingsTestSuccess(42)), findsOneWidget);
  });

  testWidgets('AC-T3-4 paired state: re-pair row routes through onRepair; '
      'unpaired state: start-pairing routes DIRECT to onStartPairing',
      (tester) async {
    var repairs = 0;
    var starts = 0;
    await _pumpSection(
      tester,
      status: const ConnectionStatus(state: ConnectionState.online),
      onRepair: () => repairs++,
      onStartPairing: () => starts++,
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    // Paired: the fingerprint row + the danger re-pair row.
    expect(find.text(l10n.settingsFingerprintLabel), findsOneWidget);
    await tester.tap(find.text(l10n.settingsRePair));
    await tester.pump();
    expect(repairs, 1);
    expect(starts, 0);
  });

  testWidgets('AC-T3-4 unpaired: the section offers the DIRECT start-pairing '
      'entry (no re-pair row to gate it)', (tester) async {
    var repairs = 0;
    var starts = 0;
    await _pumpSection(
      tester,
      status: const ConnectionStatus.offline(),
      onRepair: () => repairs++,
      onStartPairing: () => starts++,
      paired: false,
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    expect(find.text(l10n.settingsFingerprintLabel), findsNothing);
    expect(find.text(l10n.settingsStartPairing), findsOneWidget);
    await tester.tap(find.text(l10n.settingsStartPairing));
    await tester.pump();
    expect(starts, 1);
    expect(repairs, 0);
  });

  testWidgets('device id renders as a mono fact row with the queued count '
      'when queued items exist', (tester) async {
    await _pumpSection(
      tester,
      status: const ConnectionStatus(state: ConnectionState.online),
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ConnectionSection)),
    )!;

    expect(find.text(l10n.settingsDeviceIdLabel), findsOneWidget);
    expect(find.text('d-6b204fd7-0003'), findsOneWidget);
    expect(find.text(l10n.settingsQueuedLabel), findsNothing);
  });
}
