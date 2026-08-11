// T-23 (§8 / UI §5): Immutable view-state for the settings window notifier.
//
// Holds the host:port input + validation error, the persisted fingerprint,
// the auto-start enabled flag, and the test-connection result. All fields are
// derived from user actions (UI design §5.2/§5.3).
//
// This file is pure Dart (zero Flutter dependency).
library;

import 'package:qcopy_desktop/presentation/pages/settings/settings_providers.dart';

/// Immutable view-state for the settings page (T-23).
class SettingsState {
  /// Creates a settings state snapshot.
  const SettingsState({
    required this.hostPort,
    required this.fingerprint,
    required this.autostartEnabled,
    this.hostPortError,
    this.isTestingConnection = false,
    this.testResult,
  });

  /// The hub `host:port` input text.
  final String hostPort;

  /// Validation error sentinel for [hostPort]. `null` = no error.
  /// The value is a sentinel string ('invalid'), not a user-visible message —
  /// the widget maps it to the l10n error string.
  final String? hostPortError;

  /// Persisted server fingerprint (full hex), or null before first pairing.
  final String? fingerprint;

  /// Whether the LaunchAgent auto-start is currently enabled.
  final bool autostartEnabled;

  /// Whether a connection test probe is in flight.
  final bool isTestingConnection;

  /// Result of the last connection test probe (for Toast display).
  final ConnectionTestResult? testResult;

  /// The first 8 bytes (16 hex chars) of the fingerprint, formatted as two
  /// groups of 8 hex chars separated by a space — e.g. "a1b2c3d4 e5f6a7b8".
  ///
  /// Returns null when no fingerprint is established.
  String? get fingerprintDisplay {
    final fp = fingerprint;
    if (fp == null || fp.length < 16) return null;
    final first8 = fp.substring(0, 8);
    final second8 = fp.substring(8, 16);
    return '$first8 $second8';
  }

  /// Whether the host:port input has a validation error.
  bool get hasHostPortError => hostPortError != null;

  /// Copy with partial overrides (immutable update).
  SettingsState copyWith({
    String? hostPort,
    String? hostPortError,
    String? fingerprint,
    bool? autostartEnabled,
    bool? isTestingConnection,
    ConnectionTestResult? testResult,
    bool clearHostPortError = false,
    bool clearTestResult = false,
  }) {
    return SettingsState(
      hostPort: hostPort ?? this.hostPort,
      hostPortError:
          clearHostPortError ? null : (hostPortError ?? this.hostPortError),
      fingerprint: fingerprint ?? this.fingerprint,
      autostartEnabled: autostartEnabled ?? this.autostartEnabled,
      isTestingConnection:
          isTestingConnection ?? this.isTestingConnection,
      testResult: clearTestResult ? null : (testResult ?? this.testResult),
    );
  }
}
