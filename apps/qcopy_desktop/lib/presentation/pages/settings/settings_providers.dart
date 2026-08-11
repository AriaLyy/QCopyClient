// T-23 (§8 / UI §5): Riverpod providers for the settings window.
//
// This file wires the settings page to its dependencies:
//   [fingerprintStoreProvider]       — FingerprintStore (T-15), override point.
//   [connectionTesterProvider]       — abstract connection-probe seam.
//   [themeModeProvider]              — global ThemeMode (system/light/dark).
//   [fingerprintMismatchProvider]    — flag raised by the auth layer when the
//                                       live fingerprint diverges from the
//                                       persisted value (T-06/T-14).
//   [settingsConnectionStatusProvider] — StreamProvider wrapping the
//                                       connectionStatusStreamProvider so the
//                                       status bar widget can watch it.
//   [settingsNotifierProvider]       — AsyncNotifier managing the host:port
//                                       input, validation, test-connection
//                                       state, autostart toggle, and
//                                       fingerprint load.
//
// This file imports flutter_riverpod (presentation layer dependency).
library;

import 'dart:io' as io show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_desktop/di/platform_providers.dart';
import 'package:qcopy_desktop/presentation/pages/settings/host_port_validator.dart';
import 'package:qcopy_desktop/presentation/pages/settings/settings_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// DI seams
// ---------------------------------------------------------------------------

/// Provides the [FingerprintStore] for the settings page (T-15).
///
/// Production wires a [SqfliteFingerprintStore]; tests override with a fake.
/// The default throws to catch missing wiring early.
final fingerprintStoreProvider = Provider<FingerprintStore>((ref) {
  throw UnimplementedError(
    'fingerprintStoreProvider must be overridden with a FingerprintStore.',
  );
});

/// Result of a connection probe (UI design §5.3 test connection).
sealed class ConnectionTestResult {
  const ConnectionTestResult();

  /// Successful probe with measured latency.
  const factory ConnectionTestResult.success({required int latencyMs}) =
      ConnectionTestSuccess;

  /// Failed probe with a human-readable reason.
  const factory ConnectionTestResult.failure({required String reason}) =
      ConnectionTestFailure;
}

/// Success variant.
class ConnectionTestSuccess extends ConnectionTestResult {
  const ConnectionTestSuccess({required this.latencyMs});

  /// Round-trip latency in milliseconds.
  final int latencyMs;
}

/// Failure variant.
class ConnectionTestFailure extends ConnectionTestResult {
  const ConnectionTestFailure({required this.reason});

  /// Human-readable failure reason (timeout / refused / fingerprint mismatch).
  final String reason;
}

/// Abstract connection-probe seam (UI design §5.2 "test connection").
///
/// Production implementation performs an mDNS / direct-socket probe of the
/// hub address. Tests inject a fake to avoid real I/O.
abstract class ConnectionTester {
  /// Probes [hostPort] and returns success with latency, or failure with a
  /// reason.
  Future<ConnectionTestResult> test(String hostPort);
}

/// Provides the [ConnectionTester] (UI §5.2 test connection).
///
/// The default is a placeholder that always fails with "not configured".
/// Production overrides with a real socket/mDNS probe; tests override with
/// fakes.
final connectionTesterProvider = Provider<ConnectionTester>((ref) {
  return _PlaceholderTester();
});

class _PlaceholderTester implements ConnectionTester {
  @override
  Future<ConnectionTestResult> test(String hostPort) async {
    return const ConnectionTestResult.failure(reason: 'Not configured');
  }
}

// ---------------------------------------------------------------------------
// Theme mode provider
// ---------------------------------------------------------------------------

/// Global app theme mode (UI design §5.2: system / light / dark).
///
/// The root [MaterialApp] (app.dart) reads this provider for its `themeMode`.
/// T-23 owns the provider + the settings UI that mutates it; wiring it into
/// app.dart is a one-line change tracked in the legacy list.
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);

// ---------------------------------------------------------------------------
// Fingerprint mismatch flag
// ---------------------------------------------------------------------------

/// Whether the auth layer detected a fingerprint mismatch (T-06/T-14).
///
/// Raised to `true` by the connection/auth orchestrator when the live server
/// fingerprint diverges from the persisted value. Drives the warning bar
/// (UI §5.3, AC-T23-4). Default is `false`.
final fingerprintMismatchProvider = StateProvider<bool>((ref) => false);

// ---------------------------------------------------------------------------
// Connection status stream (for settings status bar)
// ---------------------------------------------------------------------------

/// Wraps [connectionStatusStreamProvider] into a watchable [AsyncValue] for
/// the settings status bar.
final settingsConnectionStatusProvider =
    StreamProvider<ConnectionStatus>((ref) {
  return ref.watch(connectionStatusStreamProvider);
});

// ---------------------------------------------------------------------------
// SettingsNotifier
// ---------------------------------------------------------------------------

/// Manages the settings page state (T-23).
///
/// Responsibilities:
///   * **load** — reads the persisted fingerprint + autostart status.
///   * **setHostPort** — updates the input (no validation until unfocus).
///   * **validateHostPort** — runs focus-loss validation.
///   * **testConnection** — probes the hub via [ConnectionTester] and stores
///     the result for Toast display.
///   * **toggleAutostart** — flips the LaunchAgent on/off.
///   * **clearTestResult** — dismisses the current Toast.
class SettingsNotifier extends AsyncNotifier<SettingsState> {
  @override
  Future<SettingsState> build() async {
    final fpStore = ref.read(fingerprintStoreProvider);
    final autostart = ref.read(autostartProvider);

    String? fingerprint;
    bool autostartEnabled = false;

    try {
      fingerprint = await fpStore.getFingerprint();
    } catch (_) {
      fingerprint = null;
    }

    try {
      autostartEnabled = await autostart.isEnabled();
    } catch (_) {
      autostartEnabled = false;
    }

    return SettingsState(
      hostPort: '',
      fingerprint: fingerprint,
      autostartEnabled: autostartEnabled,
    );
  }

  /// Updates the host:port input text (no validation — deferred to unfocus).
  void setHostPort(String value) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(hostPort: value, clearHostPortError: true),
      );
    }
  }

  /// Validates the host:port on focus loss (UI §5.2).
  void validateHostPort() {
    final current = state.valueOrNull;
    if (current == null) return;
    final value = current.hostPort;
    final isValid = value.isEmpty || isValidHostPort(value);
    state = AsyncData(current.copyWith(
      hostPortError: isValid ? null : 'invalid',
    ));
  }

  /// Probes the hub address and stores the result (UI §5.2 test connection).
  Future<void> testConnection() async {
    final current = state.valueOrNull;
    if (current == null) return;
    if (!isValidHostPort(current.hostPort)) return;

    state = AsyncData(current.copyWith(isTestingConnection: true));

    final tester = ref.read(connectionTesterProvider);
    final result = await tester.test(current.hostPort);

    final latest = state.valueOrNull;
    if (latest != null) {
      state = AsyncData(latest.copyWith(
        isTestingConnection: false,
        testResult: result,
      ));
    }
  }

  /// Clears the last test-connection result (dismiss Toast).
  void clearTestResult() {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(clearTestResult: true));
    }
  }

  /// Toggles auto-start on/off via [AutostartService] (D-F05 / T-21).
  Future<void> toggleAutostart(bool enabled) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final autostart = ref.read(autostartProvider);
    if (enabled) {
      try {
        await autostart.enable(executablePath: io.Platform.resolvedExecutable);
        state = AsyncData(current.copyWith(autostartEnabled: true));
      } catch (_) {
        state = AsyncData(current.copyWith(autostartEnabled: false));
      }
    } else {
      try {
        await autostart.disable();
        state = AsyncData(current.copyWith(autostartEnabled: false));
      } catch (_) {
        state = AsyncData(current.copyWith(autostartEnabled: true));
      }
    }
  }
}

/// The settings notifier provider consumed by [SettingsPage].
final settingsNotifierProvider =
    AsyncNotifierProvider<SettingsNotifier, SettingsState>(SettingsNotifier.new);
