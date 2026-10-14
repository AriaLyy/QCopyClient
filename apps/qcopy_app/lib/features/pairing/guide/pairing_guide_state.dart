// T-22 (§8 / UI §6): Immutable view-state for the pairing guide notifier.
//
// Holds the 4-step PageView state machine (discovery → host input →
// fingerprint → handshake → success/failure) over the hub LAN pairing
// protocol (PAIR_BY_CODE), the mDNS results, the server fingerprint from the
// AUTH_CHALLENGE, and the pairing outcome.
//
// This file is pure Dart (zero Flutter dependency).
library;

import 'package:qcopy_sync/qcopy_sync.dart';

/// Steps in the pairing guide (UI design §6.1).
enum PairingStep {
  /// Step 0: mDNS discovery list + manual entry button.
  discovery,

  /// Step 1: manual host:port + pairing-code input.
  hostInput,

  /// Step 2: fingerprint verification from the AUTH_CHALLENGE (BR-P10).
  fingerprint,

  /// Step 3: pairing handshake in-flight (AUTH_PROOF → AUTH_OK).
  handshake,

  /// Step 4: success screen (checkmark + device info).
  success,

  /// Step 3x: failure screen (error code-specific message).
  failure,
}

/// User's fingerprint confirmation choice (UI §6.2 step-2).
enum FingerprintConfirm {
  /// No selection yet (default).
  none,

  /// User confirmed the fingerprint matches the dashboard.
  match,

  /// User reported a mismatch (aborts the flow).
  mismatch,
}

/// Immutable view-state for the pairing guide page (T-22).
class PairingGuideState {
  /// Creates a pairing guide state snapshot.
  const PairingGuideState({
    this.step = PairingStep.discovery,
    this.discoveredServers = const [],
    this.isDiscovering = false,
    this.hostPort = '',
    this.hostPortError,
    this.pairingCode = '',
    this.pairingCodeError,
    this.totp = '',
    this.totpError,
    this.serverFingerprint,
    this.isConnecting = false,
    this.helloError,
    this.fingerprintConfirm = FingerprintConfirm.none,
    this.isHandshaking = false,
    this.failureCode,
    this.failureReason,
    this.blockedMinutes,
    this.result,
  });

  /// Current step in the PageView.
  final PairingStep step;

  /// mDNS discovered hubs (step 0).
  final List<DiscoveredServer> discoveredServers;

  /// Whether mDNS discovery is in-flight (step 0).
  final bool isDiscovering;

  /// The hub `host:port` input text (step 1).
  final String hostPort;

  /// Validation error sentinel for [hostPort]. null = no error.
  final String? hostPortError;

  /// The one-time pairing code from the hub log (step 1).
  final String pairingCode;

  /// Validation error sentinel for [pairingCode]. null = no error.
  final String? pairingCodeError;

  /// The 6-digit TOTP read from the dashboard invite dialog (step 1).
  /// SPAKE2 password seed per contract v1.2.1 §3.4.1.
  final String totp;

  /// Validation error sentinel for [totp]. null = no error.
  final String? totpError;

  /// Server fingerprint = hex(sha256(server_cert_pem))[:16], from the
  /// AUTH_CHALLENGE (contract A8). Shown at step 2 for user confirmation.
  final String? serverFingerprint;

  /// Whether the connect + PAIR_BY_CODE exchange is in-flight
  /// (step 1 → 2 transition).
  final bool isConnecting;

  /// Connect/code error message (step 1 failure).
  final String? helloError;

  /// User's fingerprint confirmation state (step 2).
  final FingerprintConfirm fingerprintConfirm;

  /// Whether the pairing handshake is in-flight (step 3).
  final bool isHandshaking;

  /// Failure error code (step 3x) for message routing.
  final PairingErrorCode? failureCode;

  /// Failure reason text (step 3x).
  final String? failureReason;

  /// Blocked minutes remaining (step 3x when BLOCKED).
  final int? blockedMinutes;

  /// Pairing result on success (step 4).
  final LanPairingResult? result;

  // -- Computed helpers --

  /// Whether the fingerprint is confirmed (match selected).
  bool get isFingerprintConfirmed => fingerprintConfirm == FingerprintConfirm.match;

  /// Whether the host:port and pairing code are both valid for the Next button.
  bool get canProceedFromHostInput =>
      hostPort.isNotEmpty &&
      hostPortError == null &&
      pairingCode.isNotEmpty &&
      pairingCodeError == null &&
      totp.length == 6 &&
      totpError == null;

  /// The first 8 bytes (16 hex chars) of the server fingerprint, formatted as
  /// two groups of 8 hex chars separated by a space.
  String? get fingerprintDisplay {
    final fp = serverFingerprint;
    if (fp == null || fp.length < 16) return null;
    return '${fp.substring(0, 8)} ${fp.substring(8, 16)}';
  }

  /// Copy with partial overrides (immutable update).
  PairingGuideState copyWith({
    PairingStep? step,
    List<DiscoveredServer>? discoveredServers,
    bool? isDiscovering,
    String? hostPort,
    String? hostPortError,
    String? pairingCode,
    String? pairingCodeError,
    String? totp,
    String? totpError,
    String? serverFingerprint,
    bool? isConnecting,
    String? helloError,
    FingerprintConfirm? fingerprintConfirm,
    bool? isHandshaking,
    PairingErrorCode? failureCode,
    String? failureReason,
    int? blockedMinutes,
    LanPairingResult? result,
    bool clearHostPortError = false,
    bool clearPairingCodeError = false,
    bool clearTotpError = false,
    bool clearHelloError = false,
    bool clearFailureCode = false,
    bool clearBlockedMinutes = false,
  }) {
    return PairingGuideState(
      step: step ?? this.step,
      discoveredServers: discoveredServers ?? this.discoveredServers,
      isDiscovering: isDiscovering ?? this.isDiscovering,
      hostPort: hostPort ?? this.hostPort,
      hostPortError:
          clearHostPortError ? null : (hostPortError ?? this.hostPortError),
      pairingCode: pairingCode ?? this.pairingCode,
      pairingCodeError: clearPairingCodeError
          ? null
          : (pairingCodeError ?? this.pairingCodeError),
      totp: totp ?? this.totp,
      totpError: clearTotpError ? null : (totpError ?? this.totpError),
      serverFingerprint: serverFingerprint ?? this.serverFingerprint,
      isConnecting: isConnecting ?? this.isConnecting,
      helloError: clearHelloError ? null : (helloError ?? this.helloError),
      fingerprintConfirm: fingerprintConfirm ?? this.fingerprintConfirm,
      isHandshaking: isHandshaking ?? this.isHandshaking,
      failureCode:
          clearFailureCode ? null : (failureCode ?? this.failureCode),
      failureReason: failureReason ?? this.failureReason,
      blockedMinutes: clearBlockedMinutes
          ? null
          : (blockedMinutes ?? this.blockedMinutes),
      result: result ?? this.result,
    );
  }
}
