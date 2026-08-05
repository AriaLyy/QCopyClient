// T-14 / auth PRD §6.3: RFC 6238 TOTP generator (HMAC-SHA1).
//
// The 6-digit TOTP value is the SPAKE2 password during pairing (protocol
// contract §3.4.1). The same-LAN path computes it locally from the QR-carried
// `totp_secret`; the cross-network path takes the value the user reads off the
// dashboard and types in. Either way the terminal submits a single TOTP as the
// SPAKE2 password and the hub handles the ±1-step multi-candidate search
// (contract §3.4.2).
//
// Algorithm (RFC 6238 + RFC 4226 HOTP):
//   T = floor(unix_seconds / step)
//   hmac = HMAC-SHA1(secret, T as 8-byte big-endian)
//   offset = hmac[19] & 0x0f
//   bin = (hmac[offset] & 0x7f) << 24 | hmac[offset+1] << 16 |
//         hmac[offset+2] << 8  | hmac[offset+3]
//   code = (bin % 10^digits), zero-padded to `digits`
//
// Defaults follow the contract (A5): SHA-1, 6 digits, 30 s step, T0 = epoch.
//
// This file is pure Dart (zero host-framework dependency); HMAC-SHA1 comes
// from the `cryptography` package already in dependencies.
library qcopy_sync.data.pairing.totp_generator;

import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// RFC 6238 TOTP generator (HMAC-SHA1, 6 digits, 30 s step).
///
/// Stateless and cheap — prefer `const TotpGenerator()`.
class TotpGenerator {
  /// Stateless generator; prefer `const TotpGenerator()`.
  const TotpGenerator();

  /// Generates a TOTP code from the raw [secret] bytes.
  ///
  /// [at] defaults to `DateTime.now()` (UTC). [step] defaults to 30 s and
  /// [digits] to 6 per contract A5 / BR-P02. Callers that hold a base32
  /// `totp_secret` (same-LAN QR path) decode it to raw bytes before calling.
  ///
  /// Returns the zero-padded decimal string (e.g. `'005924'`).
  Future<String> generate({
    required List<int> secret,
    DateTime? at,
    int step = 30,
    int digits = 6,
  }) async {
    final now = (at ?? DateTime.now()).toUtc();
    final counter = now.millisecondsSinceEpoch ~/ 1000 ~/ step;

    final hmac = await Hmac.sha1().calculateMac(
      _counterBytes(counter),
      secretKey: SecretKey(secret),
    );
    final bytes = hmac.bytes;

    // RFC 4226 dynamic truncation.
    final offset = bytes[bytes.length - 1] & 0x0f;
    final binary =
        ((bytes[offset] & 0x7f) << 24) |
        ((bytes[offset + 1] & 0xff) << 16) |
        ((bytes[offset + 2] & 0xff) << 8) |
        (bytes[offset + 3] & 0xff);

    final mod = _pow10(digits);
    return (binary % mod).toString().padLeft(digits, '0');
  }

  /// Encodes the TOTP counter as an 8-byte big-endian block (RFC 4226).
  Uint8List _counterBytes(int counter) {
    final data = ByteData(8);
    data.setUint64(0, counter & 0xFFFFFFFFFFFFFFFF, Endian.big);
    return data.buffer.asUint8List();
  }

  int _pow10(int digits) {
    var v = 1;
    for (var i = 0; i < digits; i++) {
      v *= 10;
    }
    return v;
  }
}
