// T-22 (§8 / UI §6): Immutable view-state for the pairing guide notifier.
//
// Holds the 5-step PageView state machine (discovery → host input →
// fingerprint → TOTP → handshake → success/failure), the mDNS results,
// the hello response, the TOTP digits, and the handshake outcome.
//
// This file is pure Dart (zero Flutter dependency).
library;

import 'package:qcopy_sync/qcopy_sync.dart';

/// Steps in the pairing guide (UI design §6.1).
enum PairingStep {
  /// Step 0: mDNS discovery list + manual entry button.
  discovery,

  /// Step 1: manual host:port + pairing ID input.
  hostInput,

  /// Step 2: fingerprint verification (BR-P10 mandatory single-select).
  fingerprint,

  /// Step 3: 6-digit TOTP input + 30s countdown.
  totp,

  /// Step 4: SPAKE2 handshake in-flight.
  handshake,

  /// Step 5: success screen (checkmark + device info).
  success,

  /// Step 4x: failure screen (error code-specific message).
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
    this.pairingId = '',
    this.pairingIdError,
    this.helloResponse,
    this.isFetchingHello = false,
    this.helloError,
    this.fingerprintConfirm = FingerprintConfirm.none,
    this.totp = '',
    this.totpRemainingSeconds = 30,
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

  /// The pairing ID copied from the dashboard (step 1).
  final String pairingId;

  /// Validation error sentinel for [pairingId]. null = no error.
  final String? pairingIdError;

  /// Hello response from POST /api/pairing/hello (step 2).
  final PairingHelloResponse? helloResponse;

  /// Whether the hello request is in-flight (step 1 → 2 transition).
  final bool isFetchingHello;

  /// Hello error message (step 1 failure).
  final String? helloError;

  /// User's fingerprint confirmation state (step 2).
  final FingerprintConfirm fingerprintConfirm;

  /// 6-digit TOTP code input (step 3). Empty until the user types.
  final String totp;

  /// Remaining seconds in the current TOTP window (step 3 countdown).
  final int totpRemainingSeconds;

  /// Whether the SPAKE2 handshake is in-flight (step 4).
  final bool isHandshaking;

  /// Failure error code (step 4x) for message routing.
  final PairingErrorCode? failureCode;

  /// Failure reason text (step 4x).
  final String? failureReason;

  /// Blocked minutes remaining (step 4x when BLOCKED).
  final int? blockedMinutes;

  /// Pairing result on success (step 5).
  final PairingResult? result;

  // -- Computed helpers --

  /// Whether all 6 TOTP digits are entered.
  bool get isTotpComplete => totp.length == 6;

  /// Whether the fingerprint is confirmed (match selected).
  bool get isFingerprintConfirmed => fingerprintConfirm == FingerprintConfirm.match;

  /// Whether the host:port and pairing ID are both valid for the Next button.
  bool get canProceedFromHostInput =>
      hostPort.isNotEmpty &&
      hostPortError == null &&
      pairingId.isNotEmpty &&
      pairingIdError == null;

  /// The first 8 bytes (16 hex chars) of the server fingerprint, formatted as
  /// two groups of 8 hex chars separated by a space.
  String? get fingerprintDisplay {
    final fp = helloResponse?.serverFingerprint;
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
    String? pairingId,
    String? pairingIdError,
    PairingHelloResponse? helloResponse,
    bool? isFetchingHello,
    String? helloError,
    FingerprintConfirm? fingerprintConfirm,
    String? totp,
    int? totpRemainingSeconds,
    bool? isHandshaking,
    PairingErrorCode? failureCode,
    String? failureReason,
    int? blockedMinutes,
    PairingResult? result,
    bool clearHostPortError = false,
    bool clearPairingIdError = false,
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
      pairingId: pairingId ?? this.pairingId,
      pairingIdError: clearPairingIdError
          ? null
          : (pairingIdError ?? this.pairingIdError),
      helloResponse: helloResponse ?? this.helloResponse,
      isFetchingHello: isFetchingHello ?? this.isFetchingHello,
      helloError: clearHelloError ? null : (helloError ?? this.helloError),
      fingerprintConfirm: fingerprintConfirm ?? this.fingerprintConfirm,
      totp: totp ?? this.totp,
      totpRemainingSeconds: totpRemainingSeconds ?? this.totpRemainingSeconds,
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
