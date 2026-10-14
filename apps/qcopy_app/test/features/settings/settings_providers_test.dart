// T-36: provider-seam tests for the settings page notifier and derived
// providers.
//
// Covers (at the Riverpod container seam, no widgets):
//   AC-T36-1 — host:port validation matrix + test-connection result states
//               through a fake ConnectionTester (invalid input never probes).
//   AC-T36-2 — fingerprint load (paired / unpaired), the first-8-byte
//               display formatter, and repairPairing clearing persisted trust.
//   AC-T36-5 — SessionFingerprintMismatch events raising the banner flag.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/platform/mobile/secure_trust_store.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class _FakeFingerprintStore implements FingerprintStore {
  _FakeFingerprintStore({this.value});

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

class _ScriptedTester implements ConnectionTester {
  _ScriptedTester(this.result);

  final ConnectionTestResult result;
  int calls = 0;

  /// The address of the most recent probe (asserts testConnection probes the
  /// NEW edited address, not the endpoint the running session still dials).
  String? lastHostPort;

  @override
  Future<ConnectionTestResult> test(String hostPort) async {
    calls++;
    lastHostPort = hostPort;
    return result;
  }
}

class _InMemoryBackend implements SecureStorageBackend {
  final Map<String, String> data = {};

  /// Per-key write counter — asserts "unchanged address does not rewrite"
  /// at the store seam (a same-value write is invisible in `data`).
  final Map<String, int> writes = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async {
    writes[key] = (writes[key] ?? 0) + 1;
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

Future<SettingsNotifier> _bootNotifier(
  ProviderContainer container, {
  String? fingerprint,
  String? hubAddress,
}) async {
  // Seed the trust store before the notifier's build reads it.
  if (fingerprint != null) {
    await container
        .read(fingerprintStoreProvider)
        .setFingerprint(fingerprint);
  }
  if (hubAddress != null) {
    await container
        .read(secureTrustStoreProvider)
        .hubAddressStore
        .write(hubAddress);
  }
  final notifier = container.read(settingsNotifierProvider.notifier);
  // Let build() settle so valueOrNull is non-null for the action calls.
  await container.read(settingsNotifierProvider.future);
  return notifier;
}

void main() {
  test('AC-T36-1 validation matrix: accepted host:port forms', () async {
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
    ]);
    addTearDown(container.dispose);
    final notifier = await _bootNotifier(container);

    const valid = <String>[
      '192.168.1.10:8443',
      'hub.local:8443',
      '[::1]:8443',
      '192.168.1.10:1',
      '192.168.1.10:65535',
      ' 192.168.1.10:8443 ', // trimmed internally
    ];
    for (final value in valid) {
      notifier.updateHostPort(value);
      final state = container.read(settingsNotifierProvider).valueOrNull!;
      expect(state.hasHostPortError, isFalse, reason: '"$value" is valid');
    }
  });

  test('AC-T36-1 validation matrix: rejected host:port forms', () async {
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
    ]);
    addTearDown(container.dispose);
    final notifier = await _bootNotifier(container);

    const invalid = <String>[
      'abc', // no host:port shape
      '192.168.1.10', // missing port
      ':8443', // empty host
      '192.168.1.10:', // empty port
      '192.168.1.10:0', // port below range
      '192.168.1.10:65536', // port above range
      '192.168.1.10:abc', // non-numeric port
      'bad-.host:8443', // label ends with a hyphen (RFC 1123)
      'bad_host:8443', // underscore not RFC 1123
      '[::1]', // bracketed without port
    ];
    for (final value in invalid) {
      notifier.updateHostPort(value);
      final state = container.read(settingsNotifierProvider).valueOrNull!;
      expect(state.hasHostPortError, isTrue, reason: '"$value" is invalid');
    }
  });

  test('AC-T36-1 empty input stays neutral; recovery clears the error',
      () async {
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
    ]);
    addTearDown(container.dispose);
    final notifier = await _bootNotifier(container);

    notifier.updateHostPort('');
    expect(
      container.read(settingsNotifierProvider).valueOrNull!.hasHostPortError,
      isFalse,
      reason: 'an empty draft shows no error until submitted',
    );

    notifier.updateHostPort('not-a-host');
    expect(
      container.read(settingsNotifierProvider).valueOrNull!.hasHostPortError,
      isTrue,
    );

    notifier.updateHostPort('192.168.1.10:8443');
    expect(
      container.read(settingsNotifierProvider).valueOrNull!.hasHostPortError,
      isFalse,
      reason: 'live validation must clear the error once the input is valid',
    );
  });

  test('AC-T36-1 testConnection stores a success result with the latency',
      () async {
    final tester = _ScriptedTester(
      const ConnectionTestResult.success(latencyMs: 42),
    );
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
      connectionTesterProvider.overrideWithValue(tester),
    ]);
    addTearDown(container.dispose);
    final notifier = await _bootNotifier(container);

    notifier.updateHostPort('192.168.1.10:8443');
    await notifier.testConnection();

    final state = container.read(settingsNotifierProvider).valueOrNull!;
    expect(state.isTestingConnection, isFalse);
    final result = state.testResult;
    expect(result, isA<ConnectionTestSuccess>());
    expect((result as ConnectionTestSuccess).latencyMs, 42);
    expect(tester.calls, 1);
  });

  test('AC-T36-1 testConnection stores a failure result with the reason',
      () async {
    final tester = _ScriptedTester(
      const ConnectionTestResult.failure(reason: 'timeout'),
    );
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
      connectionTesterProvider.overrideWithValue(tester),
    ]);
    addTearDown(container.dispose);
    final notifier = await _bootNotifier(container);

    notifier.updateHostPort('192.168.1.10:8443');
    await notifier.testConnection();

    final state = container.read(settingsNotifierProvider).valueOrNull!;
    final result = state.testResult;
    expect(result, isA<ConnectionTestFailure>());
    expect((result as ConnectionTestFailure).reason, 'timeout');
  });

  test('AC-T36-1 testConnection never probes an invalid address',
      () async {
    final tester = _ScriptedTester(
      const ConnectionTestResult.success(latencyMs: 1),
    );
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
      connectionTesterProvider.overrideWithValue(tester),
    ]);
    addTearDown(container.dispose);
    final notifier = await _bootNotifier(container);

    notifier.updateHostPort('not-a-host');
    await notifier.testConnection();

    expect(tester.calls, 0);
    expect(
      container.read(settingsNotifierProvider).valueOrNull!.testResult,
      isNull,
    );
  });

  // -------------------------------------------------------------------------
  // AC-T36-1 (PRD §2 配置中枢地址 / §8): hub gateway address pre-load +
  // focus-loss persistence. The persisted record is the LAN GATEWAY
  // `host:port` (contract v1.2.1 §6) — NOT the REST `api_port` record.
  // -------------------------------------------------------------------------

  test('AC-T36-1 build pre-loads the draft from the persisted hub gateway '
      'address', () async {
    final container = ProviderContainer(overrides: [
      secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
    ]);
    addTearDown(container.dispose);

    await _bootNotifier(container, hubAddress: '192.168.1.10:9443');

    final state = container.read(settingsNotifierProvider).valueOrNull!;
    expect(state.hostPort, '192.168.1.10:9443',
        reason: 'the field opens showing what pairing stored');
    expect(state.hasHostPortError, isFalse);
  });

  test('AC-T36-1 build seeds an empty draft when no address is persisted',
      () async {
    final container = ProviderContainer(overrides: [
      secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
    ]);
    addTearDown(container.dispose);

    await _bootNotifier(container);

    expect(
      container.read(settingsNotifierProvider).valueOrNull!.hostPort,
      '',
    );
  });

  test('AC-T36-1 commitHostPort persists a valid changed address verbatim',
      () async {
    final backend = _InMemoryBackend();
    final container = ProviderContainer(overrides: [
      secureStorageBackendProvider.overrideWithValue(backend),
    ]);
    addTearDown(container.dispose);
    final notifier =
        await _bootNotifier(container, hubAddress: '192.168.1.10:9443');
    final hubStore = container.read(secureTrustStoreProvider).hubAddressStore;
    // Drop the seeding write so the counter only reflects commitHostPort.
    backend.writes.clear();

    notifier.updateHostPort('10.0.0.5:8443');
    await notifier.commitHostPort();
    expect(await hubStore.read(), '10.0.0.5:8443');
    expect(backend.writes[SecureHubAddressStore.hubAddressKey], 1);

    // Bracketed IPv6 keeps its exact bracket-encoded form — the write path
    // preserves what passed validation and never reformats.
    notifier.updateHostPort('[2001:db8::1]:9000');
    await notifier.commitHostPort();
    expect(await hubStore.read(), '[2001:db8::1]:9000');
  });

  test('AC-T36-1 commitHostPort never persists an invalid or empty draft',
      () async {
    final backend = _InMemoryBackend();
    final container = ProviderContainer(overrides: [
      secureStorageBackendProvider.overrideWithValue(backend),
    ]);
    addTearDown(container.dispose);
    final notifier =
        await _bootNotifier(container, hubAddress: '192.168.1.10:9443');
    final hubStore = container.read(secureTrustStoreProvider).hubAddressStore;
    // Drop the seeding write so the counter only reflects commitHostPort.
    backend.writes.clear();

    notifier.updateHostPort('not-a-host');
    await notifier.commitHostPort();
    expect(await hubStore.read(), '192.168.1.10:9443',
        reason: 'an invalid address must not clobber the persisted gateway');

    notifier.updateHostPort('');
    await notifier.commitHostPort();
    expect(backend.writes, isEmpty,
        reason: 'an empty draft stays neutral — nothing to persist');
  });

  test('AC-T36-1 commitHostPort does not rewrite an unchanged address',
      () async {
    final backend = _InMemoryBackend();
    final container = ProviderContainer(overrides: [
      secureStorageBackendProvider.overrideWithValue(backend),
    ]);
    addTearDown(container.dispose);
    final notifier =
        await _bootNotifier(container, hubAddress: '192.168.1.10:9443');
    // Drop the seeding write so the counter only reflects commitHostPort.
    backend.writes.clear();

    // Focus loss without edits: no write at all.
    await notifier.commitHostPort();
    expect(backend.writes, isEmpty);

    // Re-typing the identical address still counts as unchanged.
    notifier.updateHostPort('192.168.1.10:9443');
    await notifier.commitHostPort();
    expect(backend.writes, isEmpty);
    expect(
      await container.read(secureTrustStoreProvider).hubAddressStore.read(),
      '192.168.1.10:9443',
    );
  });

  test('AC-T36-1 testConnection probes the new (edited) address', () async {
    final tester = _ScriptedTester(
      const ConnectionTestResult.success(latencyMs: 7),
    );
    final container = ProviderContainer(overrides: [
      secureStorageBackendProvider.overrideWithValue(_InMemoryBackend()),
      connectionTesterProvider.overrideWithValue(tester),
    ]);
    addTearDown(container.dispose);
    final notifier =
        await _bootNotifier(container, hubAddress: '192.168.1.10:9443');

    notifier.updateHostPort('10.0.0.5:8443');
    await notifier.testConnection();

    expect(tester.lastHostPort, '10.0.0.5:8443',
        reason: 'the probe targets the NEW address, not the running '
            'session endpoint');
  });

  test('AC-T36-2 build loads the persisted fingerprint when paired',
      () async {
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider
          .overrideWithValue(_FakeFingerprintStore(value: 'a1b2c3d4e5f6a7b8ff')),
    ]);
    addTearDown(container.dispose);

    await _bootNotifier(container);

    expect(
      container.read(settingsNotifierProvider).valueOrNull!.fingerprint,
      'a1b2c3d4e5f6a7b8ff',
    );
  });

  test('AC-T36-2 build reports null fingerprint when unpaired', () async {
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
    ]);
    addTearDown(container.dispose);

    await _bootNotifier(container);

    final state = container.read(settingsNotifierProvider).valueOrNull!;
    expect(state.fingerprint, isNull);
    expect(state.fingerprintDisplay, isNull);
  });

  test('AC-T36-2 fingerprintDisplay formats the first 8 bytes as two groups',
      () async {
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider
          .overrideWithValue(_FakeFingerprintStore(value: '0011223344556677aabb')),
    ]);
    addTearDown(container.dispose);

    await _bootNotifier(container);

    expect(
      container.read(settingsNotifierProvider).valueOrNull!.fingerprintDisplay,
      '00112233 44556677',
    );
  });

  test('AC-T36-2 fingerprintDisplay stays null for a truncated fingerprint',
      () async {
    final container = ProviderContainer(overrides: [
      fingerprintStoreProvider
          .overrideWithValue(_FakeFingerprintStore(value: '0011')),
    ]);
    addTearDown(container.dispose);

    await _bootNotifier(container);

    expect(
      container.read(settingsNotifierProvider).valueOrNull!.fingerprintDisplay,
      isNull,
    );
  });

  test('AC-T36-2 repairPairing clears persisted trust and the state flag',
      () async {
    final backend = _InMemoryBackend();
    final container = ProviderContainer(overrides: [
      secureStorageBackendProvider.overrideWithValue(backend),
    ]);
    addTearDown(container.dispose);

    await _bootNotifier(container, fingerprint: 'a1b2c3d4e5f6a7b8ff');
    expect(
      container.read(settingsNotifierProvider).valueOrNull!.fingerprint,
      isNotNull,
    );

    await container.read(settingsNotifierProvider.notifier).repairPairing();

    expect(
      container.read(settingsNotifierProvider).valueOrNull!.fingerprint,
      isNull,
      reason: 'the unpaired copy must render after a repair',
    );
    // The underlying secure-storage record is gone, not just the view state.
    expect(
      await container.read(fingerprintStoreProvider).getFingerprint(),
      isNull,
    );
  });

  test('AC-T36-5 a fingerprint-mismatch session event raises the banner flag',
      () async {
    final events = StreamController<SessionEvent>.broadcast();
    final container = ProviderContainer(overrides: [
      sessionEventsProvider.overrideWith((ref) => events.stream),
    ]);
    addTearDown(container.dispose);

    final sub = container.listen(
      settingsFingerprintMismatchProvider,
      (_, __) {},
    );
    expect(
      container.read(settingsFingerprintMismatchProvider),
      isFalse,
      reason: 'no event yet — the banner stays hidden',
    );

    events.add(const SessionFingerprintMismatch(detail: 'rotated cert'));
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(
      container.read(settingsFingerprintMismatchProvider),
      isTrue,
    );
    sub.close();
    await events.close();
  });

  test('AC-T36-5 other session events never raise the banner flag', () async {
    final events = StreamController<SessionEvent>.broadcast();
    final container = ProviderContainer(overrides: [
      sessionEventsProvider.overrideWith((ref) => events.stream),
    ]);
    addTearDown(container.dispose);

    final sub = container.listen(
      settingsFingerprintMismatchProvider,
      (_, __) {},
    );

    events.add(const SessionRevoked(source: SessionRevocationSource.kicked));
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(
      container.read(settingsFingerprintMismatchProvider),
      isFalse,
    );
    sub.close();
    await events.close();
  });
}
