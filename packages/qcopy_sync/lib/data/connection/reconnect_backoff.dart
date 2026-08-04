// T-08 / T-F08: Reconnect backoff calculator.
//
// Computes the delay before the next reconnect attempt as a pure function of
// the consecutive-failure count (zero-based). Contract BR-T06 / tech spec
// §3.9 / AC-T08-1.
//
//   normal tier  (attempt < threshold):
//     delay = min(base * 2^attempt, max), then ±jitter, clamped to [0, max]
//   slow tier    (attempt >= threshold):
//     delay = slowModeDelay, then ±jitter (NOT clamped to max — slow mode
//     deliberately exceeds the normal cap so retries back off to ~5min)
//
// Defaults honour BR-T06: base=1s, max=30s, jitter=20%, threshold=10,
// slow=5min. A deterministic [Random] seed makes the sequence reproducible
// (used by tests and by the connection orchestrator for logging).
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:math';

/// Reconnect backoff strategy. Stateless aside from the injected RNG — the
/// caller owns the attempt counter (the connection state machine).
class ReconnectBackoff {
  /// Creates a backoff with BR-T06 defaults.
  ///
  /// Pass a seeded [random] for reproducible delay sequences (tests, recorded
  /// sessions). When omitted a non-deterministic [Random] is used.
  ReconnectBackoff({
    Duration baseDelay = const Duration(seconds: 1),
    Duration maxDelay = const Duration(seconds: 30),
    Duration slowModeDelay = const Duration(minutes: 5),
    double jitter = 0.20,
    int slowModeThreshold = 10,
    Random? random,
  })  : assert(jitter >= 0 && jitter <= 1, 'jitter must be in [0, 1]'),
        assert(slowModeThreshold >= 0, 'threshold must be >= 0'),
        _baseDelayMs = baseDelay.inMilliseconds,
        _maxDelayMs = maxDelay.inMilliseconds,
        _slowModeDelayMs = slowModeDelay.inMilliseconds,
        _jitter = jitter,
        _slowModeThreshold = slowModeThreshold,
        _random = random ?? Random();

  final int _baseDelayMs;
  final int _maxDelayMs;
  final int _slowModeDelayMs;
  final double _jitter;
  final int _slowModeThreshold;
  final Random _random;

  /// Upper bound on the bit-shift to prevent int64 overflow for absurdly
  /// large attempt counts. 1<<40 ms ≈ 39 years, far beyond any sane cap.
  static const int _maxShift = 40;

  /// Returns the delay to wait before the (attempt+1)-th reconnect try.
  ///
  /// [attempt] is the zero-based consecutive-failure count (0 = first
  /// failure). Negative values are treated as 0.
  Duration nextDelay(int attempt) {
    final a = attempt < 0 ? 0 : attempt;

    // Slow tier: 5min/attempt after the threshold consecutive failures.
    if (a >= _slowModeThreshold) {
      return _jittered(_slowModeDelayMs, clampToMax: false);
    }

    // Normal tier: exponential base * 2^attempt, capped at max.
    final shift = a < _maxShift ? a : _maxShift;
    final exp = _baseDelayMs << shift;
    final raw = exp > _maxDelayMs ? _maxDelayMs : exp;
    return _jittered(raw, clampToMax: true);
  }

  /// Applies uniform ±[_jitter] to [centerMs] and returns the result.
  ///
  /// When [clampToMax] is true the result is clamped to [0, _maxDelayMs] so
  /// the normal-tier delay never exceeds the configured maximum even after
  /// jitter. Slow mode skips the clamp because its delay is intentionally
  /// larger than the normal cap.
  Duration _jittered(int centerMs, {required bool clampToMax}) {
    // factor ∈ [-jitter, +jitter)
    final factor = (_random.nextDouble() * 2 - 1) * _jitter;
    var ms = (centerMs * (1 + factor)).round();
    if (ms < 0) ms = 0;
    if (clampToMax && ms > _maxDelayMs) ms = _maxDelayMs;
    return Duration(milliseconds: ms);
  }
}
