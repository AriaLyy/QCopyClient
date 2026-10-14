// T-32 (UI design §5.1/§5.2): presentation view-state for the mobile
// pairing guide.
//
// The domain state machine ([PairingMobileState] from
// domain/usecases/pair_via_qr.dart) is the single source of truth for the
// flow; this file adds the manual-fallback FORM state (host:port input,
// six TOTP cells, 30s rolling countdown) that only exists at the UI layer,
// plus the pure [TotpWindow] countdown arithmetic.
//
// This file is pure Dart (zero Flutter dependency).
library;

import 'package:qcopy_app/domain/usecases/pair_via_qr.dart'
    show isValidHostPort, pairingCodePattern, normalizePairingCode;

export 'package:qcopy_app/domain/usecases/pair_via_qr.dart'
    show
        PairingMobileState,
        PairingMobileStep,
        PairingMobileFailure,
        PairingFailureKind;

/// TOTP window arithmetic (RFC 6238: 30s step, T0 = epoch).
abstract final class TotpWindow {
  /// Seconds left in the window containing [now] (1..30).
  static int remainingSeconds(DateTime now, {int step = 30}) {
    final epochSeconds = now.toUtc().millisecondsSinceEpoch ~/ 1000;
    final intoWindow = epochSeconds % step;
    return intoWindow == 0 ? step : step - intoWindow;
  }
}

/// Immutable state of the manual host:port + pairing-code + TOTP form
/// (UI §5.2 step-f1).
class ManualFormState {
  const ManualFormState({
    this.hostPort = '',
    this.hostPortError = false,
    this.pairingCode = '',
    this.pairingCodeError = false,
    this.totp = '',
    this.remainingSeconds = 30,
    this.justExpired = false,
  });

  /// The hub `host:port` text (mono field, focus-loss validation).
  final String hostPort;

  /// Validation sentinel for [hostPort] (danger border + helper text).
  final bool hostPortError;

  /// The hub's 8-char pairing code (contract v1.2.1 §3.4.1: mandatory in the
  /// hello body — the hub does not resolve an invitation from the TOTP alone).
  final String pairingCode;

  /// Validation sentinel for [pairingCode].
  final bool pairingCodeError;

  /// The six TOTP digits typed so far (may be partially filled).
  final String totp;

  /// Seconds left in the current 30s TOTP window.
  final int remainingSeconds;

  /// Set for one rebuild when the window rolled over and the digits were
  /// cleared — drives the "code refreshed" SnackBar (UI §5.3).
  final bool justExpired;

  bool get isTotpComplete => totp.length == 6;

  bool get isPairingCodeComplete => pairingCodePattern.hasMatch(pairingCode);

  /// [开始配对] is enabled only when the address is valid, the pairing code is
  /// complete and all six digits are present (UI §5.3 form rules).
  bool get canSubmit =>
      isValidHostPort(hostPort) && isPairingCodeComplete && isTotpComplete;

  /// One character typed/pasted into the pairing-code field: uppercased and
  /// stripped of anything outside the Crockford alphabet.
  ManualFormState withPairingCode(String raw) => copyWith(
        pairingCode: normalizePairingCode(raw),
        pairingCodeError: false,
      );

  /// Appends one digit (keyboard / cell input); non-digits are ignored.
  ManualFormState withDigit(String digit) {
    final cleaned = digit.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleaned.isEmpty || totp.length >= 6) return this;
    return copyWith(totp: totp + cleaned[0], justExpired: false);
  }

  /// Bulk paste: keeps only digits, truncated to six cells.
  ManualFormState withPastedTotp(String pasted) {
    final digits = pasted.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return this;
    return copyWith(
      totp: digits.length > 6 ? digits.substring(0, 6) : digits,
      justExpired: false,
    );
  }

  /// Backspace on the last filled cell.
  ManualFormState backspace() {
    if (totp.isEmpty) return this;
    return copyWith(totp: totp.substring(0, totp.length - 1));
  }

  /// Window rollover: clears the digits and raises [justExpired].
  ManualFormState expired({required int remainingSeconds}) => copyWith(
        totp: '',
        remainingSeconds: remainingSeconds,
        justExpired: true,
      );

  ManualFormState copyWith({
    String? hostPort,
    bool? hostPortError,
    String? pairingCode,
    bool? pairingCodeError,
    String? totp,
    int? remainingSeconds,
    bool? justExpired,
  }) {
    return ManualFormState(
      hostPort: hostPort ?? this.hostPort,
      hostPortError: hostPortError ?? this.hostPortError,
      pairingCode: pairingCode ?? this.pairingCode,
      pairingCodeError: pairingCodeError ?? this.pairingCodeError,
      totp: totp ?? this.totp,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      justExpired: justExpired ?? this.justExpired,
    );
  }
}

/// Validates the manual host:port field on focus loss (UI §5.3).
bool validateManualHostPort(String value) =>
    value.trim().isEmpty || isValidHostPort(value);
