// T-32 (AC-T32-4): view-state unit tests for the manual fallback form —
// 6-digit TOTP cells, 30s rolling window countdown (fake-free pure logic).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/features/pairing/pairing_state.dart';

void main() {
  group('TotpWindow.remainingSeconds', () {
    test('start of a window has the full 30s remaining', () {
      final now = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      expect(TotpWindow.remainingSeconds(now), 30);
    });

    test('mid-window counts down to the boundary', () {
      final now = DateTime.fromMillisecondsSinceEpoch(29000, isUtc: true);
      expect(TotpWindow.remainingSeconds(now), 1);
    });

    test('the boundary itself rolls into the next window', () {
      final now = DateTime.fromMillisecondsSinceEpoch(30000, isUtc: true);
      expect(TotpWindow.remainingSeconds(now), 30);
    });

    test('arbitrary time lands in the correct sub-window', () {
      // 47s sits 17s into the [30,60) window → 13s remain until 60.
      final now = DateTime.fromMillisecondsSinceEpoch(47_000, isUtc: true);
      expect(TotpWindow.remainingSeconds(now), 13);
    });
  });

  group('ManualFormState TOTP cells', () {
    test('sequential digit input fills the six cells in order', () {
      var s = const ManualFormState();
      for (final d in '123456'.split('')) {
        s = s.withDigit(d);
      }
      expect(s.totp, '123456');
      expect(s.isTotpComplete, isTrue);
    });

    test('non-digit input is ignored', () {
      var s = const ManualFormState().withDigit('1');
      s = s.withDigit('a');
      s = s.withDigit('');
      expect(s.totp, '1');
    });

    test('a 6-digit paste fills all cells at once', () {
      final s = const ManualFormState().withPastedTotp('654321');
      expect(s.totp, '654321');
      expect(s.isTotpComplete, isTrue);
    });

    test('a longer paste is truncated to six digits', () {
      final s = const ManualFormState().withPastedTotp('1234567890');
      expect(s.totp, '123456');
    });

    test('a paste containing non-digits keeps only digits', () {
      final s = const ManualFormState().withPastedTotp('12 34-56');
      expect(s.totp, '123456');
    });

    test('backspace removes the last entered digit', () {
      var s = const ManualFormState().withPastedTotp('123456');
      s = s.backspace();
      expect(s.totp, '12345');
      expect(s.isTotpComplete, isFalse);
    });

    test('backspace on an empty form is a no-op (boundary)', () {
      final s = const ManualFormState().backspace();
      expect(s.totp, '');
    });

    test('expiry clears the digits and flags the refresh notice', () {
      final s = const ManualFormState().withPastedTotp('123456');
      final expired = s.expired(remainingSeconds: 30);
      expect(expired.totp, '');
      expect(expired.justExpired, isTrue);
      expect(expired.isTotpComplete, isFalse);
    });
  });

  group('ManualFormState submit readiness', () {
    test('submit requires a valid host:port, pairing code and TOTP', () {
      const base = ManualFormState();
      expect(base.canSubmit, isFalse);

      final hostOnly = base.copyWith(hostPort: '192.168.1.10:8443');
      expect(hostOnly.canSubmit, isFalse);

      final totpOnly = base.withPastedTotp('123456');
      expect(totpOnly.canSubmit, isFalse);

      final ready = hostOnly
          .withPairingCode('abcd2345')
          .withPastedTotp('123456');
      expect(ready.canSubmit, isTrue);
      // Typing is Crockford-normalized on the way in.
      expect(ready.pairingCode, 'ABCD2345');
    });

    test('an incomplete or out-of-alphabet pairing code blocks submission',
        () {
      final host = const ManualFormState().copyWith(hostPort: '10.0.0.5:8443');
      final withTotp = host.withPastedTotp('123456');

      expect(withTotp.withPairingCode('ABC').canSubmit, isFalse);
      // I L O U are not in the alphabet — they are stripped, leaving 4 chars.
      expect(withTotp.withPairingCode('ILOU1234').canSubmit, isFalse);
      expect(withTotp.withPairingCode('ABCD2345').canSubmit, isTrue);
    });

    test('an invalid host:port sentinel blocks submission', () {
      final s = const ManualFormState()
          .copyWith(hostPort: 'bad host:8443')
          .withPastedTotp('123456');
      expect(s.canSubmit, isFalse);
    });
  });
}
