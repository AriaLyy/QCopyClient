// T-14 RED: RFC 6238 TOTP generator (HMAC-SHA1, 6 digits, 30 s step).
//
// The TOTP 6-digit value is the SPAKE2 password during pairing (protocol
// contract §3.4.1). Verification uses the published RFC 6238 Appendix B test
// vectors (truncated to 6 digits).
import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  // RFC 6238 Appendix B SHA-1 test key (20 ASCII bytes).
  final List<int> rfcSecret = utf8.encode('12345678901234567890');

  group('TotpGenerator', () {
    test('produces correct 6-digit value for RFC 6238 time = 59s', () async {
      final totp = const TotpGenerator();
      // T = floor(59 / 30) = 1; RFC 8-digit value = 94287082 → 6-digit = 287082.
      final code = await totp.generate(
        secret: rfcSecret,
        at: DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true),
      );
      expect(code, '287082');
      expect(code.length, 6);
    });

    test('produces correct value for RFC 6238 time = 1111111109s', () async {
      final totp = const TotpGenerator();
      // RFC 8-digit = 07081804 → 6-digit = 081804.
      final code = await totp.generate(
        secret: rfcSecret,
        at: DateTime.fromMillisecondsSinceEpoch(1111111109 * 1000, isUtc: true),
      );
      expect(code, '081804');
    });

    test('produces correct value for RFC 6238 time = 1234567890s', () async {
      final totp = const TotpGenerator();
      // RFC 8-digit = 89005924 → 6-digit = 005924.
      final code = await totp.generate(
        secret: rfcSecret,
        at: DateTime.fromMillisecondsSinceEpoch(1234567890 * 1000, isUtc: true),
      );
      expect(code, '005924');
    });

    test('two codes within the same 30s step are identical', () async {
      final totp = const TotpGenerator();
      // 1000s and 1010s both fall in step floor(·/30) = 33.
      final t0 = DateTime.fromMillisecondsSinceEpoch(1000 * 1000, isUtc: true);
      final t1 = DateTime.fromMillisecondsSinceEpoch(1010 * 1000, isUtc: true);
      expect(
        await totp.generate(secret: rfcSecret, at: t0),
        await totp.generate(secret: rfcSecret, at: t1),
      );
    });

    test('codes differ across step boundaries', () async {
      final totp = const TotpGenerator();
      final t0 = DateTime.fromMillisecondsSinceEpoch(29 * 1000, isUtc: true);
      final t1 = DateTime.fromMillisecondsSinceEpoch(30 * 1000, isUtc: true);
      expect(
        await totp.generate(secret: rfcSecret, at: t0),
        isNot(equals(await totp.generate(secret: rfcSecret, at: t1))),
      );
    });

    test('different secrets yield different codes', () async {
      final totp = const TotpGenerator();
      final at = DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true);
      expect(
        await totp.generate(secret: rfcSecret, at: at),
        isNot(equals(
            await totp.generate(secret: utf8.encode('different-seed'), at: at))),
      );
    });

    test('code is always zero-padded to 6 digits', () async {
      final totp = const TotpGenerator();
      final code = await totp.generate(
        secret: rfcSecret,
        at: DateTime.fromMillisecondsSinceEpoch(1234567890 * 1000, isUtc: true),
      );
      // 005924 has a leading zero — proves padding is preserved.
      expect(code.startsWith('0'), isTrue);
      expect(code.length, 6);
    });

    test('digits parameter is honored (8 digits reproduces the RFC value)',
        () async {
      final totp = const TotpGenerator();
      final code = await totp.generate(
        secret: rfcSecret,
        digits: 8,
        at: DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true),
      );
      expect(code, '94287082');
    });

    test('step parameter is honored (60s step halves the counter)', () async {
      final totp = const TotpGenerator();
      // With a 60s step at t=59, T = floor(59/60) = 0; at t=30 with 30s step
      // T = 1 — these must differ from the default-step value at t=59.
      final code60 = await totp.generate(
        secret: rfcSecret,
        step: 60,
        at: DateTime.fromMillisecondsSinceEpoch(59 * 1000, isUtc: true),
      );
      expect(code60.length, 6);
      expect(
        code60,
        isNot(equals('287082')), // 287082 is the 30s-step value at t=59
      );
    });
  });
}
