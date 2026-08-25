// T-36 (UI design §6): immutable view-state for the mobile settings page
// notifier.
//
// Holds the hub host:port draft + validation error sentinel, the persisted
// server fingerprint, and the test-connection result. All fields derive from
// user actions; every change applies immediately (no save button, per UI §6).
//
// This file is pure Dart (zero Flutter dependency).
library;

import 'package:qcopy_mobile/presentation/pages/settings/settings_providers.dart'
    show ConnectionTestResult;

/// Immutable view-state for the settings page (T-36).
class SettingsState {
  /// Creates a settings state snapshot.
  const SettingsState({
    required this.hostPort,
    required this.fingerprint,
    this.hostPortError,
    this.isTestingConnection = false,
    this.testResult,
  });

  /// The hub `host:port` input text.
  final String hostPort;

  /// Validation error sentinel for [hostPort]. `null` = no error. The value
  /// is a sentinel ('invalid'), not a user-visible message — the widget maps
  /// it to the l10n error string.
  final String? hostPortError;

  /// Persisted server fingerprint (full hex), or null before first pairing.
  final String? fingerprint;

  /// Whether a connection test probe is in flight.
  final bool isTestingConnection;

  /// Result of the last connection test probe (for the SnackBar).
  final ConnectionTestResult? testResult;

  /// The first 8 bytes (16 hex chars) of the fingerprint, formatted as two
  /// groups of 8 hex chars separated by a space — e.g. "a1b2c3d4 e5f6a7b8".
  ///
  /// Returns null when no fingerprint is established (or it is too short).
  String? get fingerprintDisplay {
    final fp = fingerprint;
    if (fp == null || fp.length < 16) return null;
    return '${fp.substring(0, 8)} ${fp.substring(8, 16)}';
  }

  /// Whether the host:port input has a validation error (red border).
  bool get hasHostPortError => hostPortError != null;

  /// Copy with partial overrides (immutable update).
  SettingsState copyWith({
    String? hostPort,
    String? hostPortError,
    String? fingerprint,
    bool? isTestingConnection,
    ConnectionTestResult? testResult,
    bool clearHostPortError = false,
    bool clearFingerprint = false,
    bool clearTestResult = false,
  }) {
    return SettingsState(
      hostPort: hostPort ?? this.hostPort,
      hostPortError:
          clearHostPortError ? null : (hostPortError ?? this.hostPortError),
      fingerprint: clearFingerprint ? null : (fingerprint ?? this.fingerprint),
      isTestingConnection: isTestingConnection ?? this.isTestingConnection,
      testResult: clearTestResult ? null : (testResult ?? this.testResult),
    );
  }
}
