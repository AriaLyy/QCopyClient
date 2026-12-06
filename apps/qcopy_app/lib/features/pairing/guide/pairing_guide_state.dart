// T-22 (§8 / UI §6): Immutable view-state for the pairing guide notifier.
//
// Holds the 4-step PageView state machine (discovery → host input →
// fingerprint → handshake → success/failure) over the hub LAN pairing
// protocol (PAIR_BY_CODE), the mDNS results, the server fingerprint from the
// AUTH_CHALLENGE, and the pairing outcome.
//
// This file is pure Dart (zero Flutter dependency).
library;

import 'package:qcopy_app/platform/discovery/local_network_access.dart';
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

/// UI-facing classification of a pairing failure (UI §6.3 message routing).
///
/// Mapped from [LanPairingErrorCode] — the wire codes stay in the kernel,
/// this enum only picks the failure-screen copy.
enum PairingFailureCode {
  /// The pairing code was rejected (wrong/unknown code).
  invalidCode,

  /// The code was already consumed.
  used,

  /// The code (or invitation ttl) expired.
  expired,

  /// IP blocked by the failure ladder.
  blocked,

  /// The hub redeemed the code but the post-pair AUTH start refused: this
  /// pubkey's device row is revoked on the hub (dashboard delete = soft
  /// revoke; the row and its pubkey are preserved by design). Re-pairing
  /// with the SAME identity can never succeed — the failure screen offers an
  /// identity reset (regenerate the keypair) instead of a plain retry.
  revoked,

  /// Everything else — network/protocol/malformed.
  unknown,
}

/// Immutable view-state for the pairing guide page (T-22).
class PairingGuideState {
  /// Creates a pairing guide state snapshot.
  const PairingGuideState({
    this.step = PairingStep.discovery,
    this.discoveredServers = const [],
    this.isDiscovering = false,
    this.lanAccess,
    this.scannedTotp,
    this.scannedFingerprint,
    this.qrFingerprintMismatch = false,
    this.hostPort = '',
    this.hostPortError,
    this.pairingCode = '',
    this.pairingCodeError,
    this.totp = '',
    this.totpError,
    this.serverFingerprint,
    this.isConnecting = false,
    this.connectError,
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

  /// Local-network entitlement seen on the last discovery round (step 0).
  /// Null / granted means nothing to report; a non-granted value replaces the
  /// generic troubleshooting panel with the permission row.
  final LanAccess? lanAccess;

  /// Current 6-digit TOTP code carried by the scanned `qcopy://pair` QR.
  /// Memory-only. The seed is no longer transported, so this cannot be
  /// re-derived later: a wizard left open past the step (+ the server's ±1
  /// step grace) must rescan rather than submit a stale code.
  final String? scannedTotp;

  /// Reference fingerprint (`fp`, hex16 of the hub certificate) read from the
  /// scanned QR, compared against the AUTH_CHALLENGE fingerprint.
  final String? scannedFingerprint;

  /// Set when the scanned QR's [scannedFingerprint] disagrees with the
  /// fingerprint the hub actually presented — surfaced as a warning on the
  /// fingerprint step rather than a hard abort (BR-P10 keeps it the user's call).
  final bool qrFingerprintMismatch;

  /// The hub gateway `host:port` input text (step 1).
  final String hostPort;

  /// Validation error sentinel for [hostPort]. null = no error.
  final String? hostPortError;

  /// The one-time pairing code from the hub log (step 1).
  final String pairingCode;

  /// Validation error sentinel for [pairingCode]. null = no error.
  final String? pairingCodeError;

  /// The dashboard's rotating 6-digit TOTP (step 1). Two-factor for
  /// invitation-backed pairing codes; the hub ignores it for the in-memory
  /// startup code, so the field stays optional.
  final String totp;

  /// Validation error sentinel for [totp]. null = no error.
  final String? totpError;

  /// Server fingerprint = hex(sha256(server_cert_pem))[:16], from the
  /// AUTH_CHALLENGE (contract A8). Shown at step 2 for user confirmation.
  final String? serverFingerprint;

  /// Whether the connect + PAIR_BY_CODE exchange is in-flight
  /// (step 1 → 2 transition).
  final bool isConnecting;

  /// Connect failure message (step 1 inline error). Code rejections (not
  /// found / used / expired / blocked) route to the failure step instead.
  final String? connectError;

  /// User's fingerprint confirmation state (step 2).
  final FingerprintConfirm fingerprintConfirm;

  /// Whether the pairing handshake is in-flight (step 3).
  final bool isHandshaking;

  /// Failure error code (step 3x) for message routing.
  final PairingFailureCode? failureCode;

  /// Failure reason text (step 3x).
  final String? failureReason;

  /// Blocked minutes remaining (step 3x when BLOCKED).
  final int? blockedMinutes;

  /// Pairing result on success (step 4).
  final LanPairingResult? result;

  // -- Computed helpers --

  /// Whether the last discovery round was blocked by the local-network
  /// entitlement rather than by an absent hub.
  bool get localNetworkBlocked =>
      lanAccess != null && !lanAccess!.isGranted;

  /// Whether the host will not show the permission dialog again.
  bool get localNetworkPermanentlyDenied =>
      lanAccess == LanAccess.permanentlyDenied;

  /// Whether the host:port and pairing code are both valid for the Next button.
  bool get canProceedFromHostInput =>
      hostPort.isNotEmpty &&
      hostPortError == null &&
      pairingCode.isNotEmpty &&
      pairingCodeError == null;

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
    LanAccess? lanAccess,
    String? scannedTotp,
    String? scannedFingerprint,
    bool? qrFingerprintMismatch,
    String? hostPort,
    String? hostPortError,
    String? pairingCode,
    String? pairingCodeError,
    String? totp,
    String? totpError,
    String? serverFingerprint,
    bool? isConnecting,
    String? connectError,
    FingerprintConfirm? fingerprintConfirm,
    bool? isHandshaking,
    PairingFailureCode? failureCode,
    String? failureReason,
    int? blockedMinutes,
    LanPairingResult? result,
    bool clearHostPortError = false,
    bool clearPairingCodeError = false,
    bool clearTotpError = false,
    bool clearConnectError = false,
    bool clearFailureCode = false,
    bool clearBlockedMinutes = false,
    bool clearLanAccess = false,
    bool clearScan = false,
    bool clearScannedTotp = false,
  }) {
    return PairingGuideState(
      step: step ?? this.step,
      discoveredServers: discoveredServers ?? this.discoveredServers,
      isDiscovering: isDiscovering ?? this.isDiscovering,
      lanAccess: clearLanAccess ? null : (lanAccess ?? this.lanAccess),
      scannedTotp: (clearScan || clearScannedTotp)
          ? null
          : (scannedTotp ?? this.scannedTotp),
      scannedFingerprint: clearScan
          ? null
          : (scannedFingerprint ?? this.scannedFingerprint),
      qrFingerprintMismatch:
          clearScan ? false : (qrFingerprintMismatch ?? this.qrFingerprintMismatch),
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
      connectError:
          clearConnectError ? null : (connectError ?? this.connectError),
      fingerprintConfirm: fingerprintConfirm ?? this.fingerprintConfirm,
      isHandshaking: isHandshaking ?? this.isHandshaking,
      failureCode: clearFailureCode ? null : (failureCode ?? this.failureCode),
      failureReason: failureReason ?? this.failureReason,
      blockedMinutes:
          clearBlockedMinutes ? null : (blockedMinutes ?? this.blockedMinutes),
      result: result ?? this.result,
    );
  }
}
