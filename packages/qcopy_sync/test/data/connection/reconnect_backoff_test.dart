// T-08 RED: ReconnectBackoff tests. Contract BR-T06 / tech spec §3.9 / AC-T08-1.
//
// Seam under test: ReconnectBackoff.nextDelay(attempt) — a pure function of the
// consecutive-failure count. We assert the delay tier and jitter bounds by
// sampling many times with a seeded Random (deterministic and reproducible).
//
// AC-T08-1: base=1s, max=30s, jitter=20%; after 10 consecutive failures the
// backoff enters slow mode at 5min/attempt.
import 'dart:math';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('ReconnectBackoff', () {
    // ── AC-T08-1: exponential tiers (jitter-free centerline) ─────────────

    test(
      'AC-T08-1: exponential base sequence is 1,2,4,8,16 before the 30s cap',
      () {
        // Deterministic backoff: jitter disabled by sampling the centerline
        // via a no-op-jitter configuration is not available, so instead we
        // assert that the *minimum* observed delay (jitter lower bound) for
        // each un-capped tier matches base*2^attempt*0.8.
        final backoff = ReconnectBackoff(random: Random(1234));

        // Expected centerline (pre-jitter, pre-cap): 1,2,4,8,16 seconds.
        const centers = [1, 2, 4, 8, 16];
        for (var attempt = 0; attempt < centers.length; attempt++) {
          final min = _minOver(backoff, attempt, samples: 500);
          final max = _maxOver(backoff, attempt, samples: 500);
          final centerMs = centers[attempt] * 1000;
          // ±20% window around the centerline.
          expect(min, closeTo(centerMs * 0.8, centerMs * 0.05),
              reason: 'attempt $attempt lower bound');
          expect(max, closeTo(centerMs * 1.2, centerMs * 0.05),
              reason: 'attempt $attempt upper bound');
        }
      },
    );

    test('AC-T08-1: exponential growth is capped at 30s', () {
      final backoff = ReconnectBackoff(random: Random(99));
      // Attempts 5..9 are all in the capped tier.
      for (var attempt = 5; attempt < 10; attempt++) {
        for (var i = 0; i < 500; i++) {
          final d = backoff.nextDelay(attempt);
          expect(d.inMilliseconds, lessThanOrEqualTo(30000),
              reason: 'attempt $attempt must never exceed 30s max');
          expect(d.inMilliseconds, greaterThanOrEqualTo(24000),
              reason: 'attempt $attempt lower bound (30s*0.8)');
        }
      }
    });

    // ── AC-T08-1: jitter = 20% bounds ────────────────────────────────────

    test('AC-T08-1: every normal-tier delay stays within ±20% of centerline',
        () {
      final backoff = ReconnectBackoff(random: Random(7));
      // attempt 0: center 1s -> [800, 1200] ms
      for (var i = 0; i < 1000; i++) {
        final ms = backoff.nextDelay(0).inMilliseconds;
        expect(ms, inInclusiveRange(800, 1200));
      }
    });

    test('AC-T08-1: attempt 1 center is 2s -> [1600, 2400] ms', () {
      final backoff = ReconnectBackoff(random: Random(7));
      for (var i = 0; i < 1000; i++) {
        final ms = backoff.nextDelay(1).inMilliseconds;
        expect(ms, inInclusiveRange(1600, 2400));
      }
    });

    test('AC-T08-1: attempt 4 center is 16s -> [12800, 19200] ms', () {
      final backoff = ReconnectBackoff(random: Random(7));
      for (var i = 0; i < 1000; i++) {
        final ms = backoff.nextDelay(4).inMilliseconds;
        expect(ms, inInclusiveRange(12800, 19200));
      }
    });

    // ── AC-T08-1: slow mode after 10 consecutive failures ────────────────

    test(
      'AC-T08-1: attempt >= 10 enters slow mode at 5min ±20% per attempt',
      () {
        final backoff = ReconnectBackoff(random: Random(2024));
        const slowMs = 5 * 60 * 1000; // 300_000 ms
        for (final attempt in [10, 11, 15, 50, 1000]) {
          for (var i = 0; i < 500; i++) {
            final ms = backoff.nextDelay(attempt).inMilliseconds;
            expect(ms, inInclusiveRange(slowMs - slowMs ~/ 5, slowMs + slowMs ~/ 5),
                reason: 'slow-mode attempt $attempt must be ~5min ±20%');
          }
        }
      },
    );

    test('AC-T08-1: threshold boundary — attempt 9 is still 30s, not 5min', () {
      final backoff = ReconnectBackoff(random: Random(2024));
      for (var i = 0; i < 500; i++) {
        final ms = backoff.nextDelay(9).inMilliseconds;
        expect(ms, lessThanOrEqualTo(30000),
            reason: 'attempt 9 is the last capped tier, not slow mode');
      }
    });

    // ── Determinism ──────────────────────────────────────────────────────

    test('same seed produces identical delay sequences', () {
      final a = ReconnectBackoff(random: Random(42));
      final b = ReconnectBackoff(random: Random(42));
      for (var attempt = 0; attempt <= 12; attempt++) {
        expect(a.nextDelay(attempt), b.nextDelay(attempt),
            reason: 'seeded sequences must match at attempt $attempt');
      }
    });

    // ── Configurability ──────────────────────────────────────────────────

    test('custom base/max/slow/threshold are respected', () {
      final backoff = ReconnectBackoff(
        baseDelay: const Duration(seconds: 2),
        maxDelay: const Duration(seconds: 10),
        slowModeDelay: const Duration(minutes: 1),
        slowModeThreshold: 3,
        random: Random(1),
      );
      // attempt 0: center 2s -> [1600, 2400]
      for (var i = 0; i < 200; i++) {
        expect(backoff.nextDelay(0).inMilliseconds, inInclusiveRange(1600, 2400));
      }
      // attempt 3 (>= threshold 3): slow mode 1min ±20% -> [48000, 72000]
      for (var i = 0; i < 200; i++) {
        expect(
          backoff.nextDelay(3).inMilliseconds,
          inInclusiveRange(48000, 72000),
        );
      }
    });
  });
}

/// Minimum delay (ms) observed over [samples] draws at [attempt].
int _minOver(ReconnectBackoff b, int attempt, {required int samples}) {
  var min = 1 << 60;
  for (var i = 0; i < samples; i++) {
    final ms = b.nextDelay(attempt).inMilliseconds;
    if (ms < min) min = ms;
  }
  return min;
}

/// Maximum delay (ms) observed over [samples] draws at [attempt].
int _maxOver(ReconnectBackoff b, int attempt, {required int samples}) {
  var max = 0;
  for (var i = 0; i < samples; i++) {
    final ms = b.nextDelay(attempt).inMilliseconds;
    if (ms > max) max = ms;
  }
  return max;
}
