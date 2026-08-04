// ignore_for_file: lines_longer_than_80

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

/// T-10 (T-F06): N-second dedup guard — broadcast loop prevention.
///
/// Covers:
/// - AC-T10-1: default 10s window — same sha256 shouldSkip=true inside the
///   window, false once it expires.
/// - AC-T10-2: content this device just PUSHed (markSeen) that is broadcast
///   back hits the guard (shouldSkip=true) so it is not re-written to the
///   clipboard / re-notified (BR-M04 / US-T06).
/// - AC-T10-3: window is configurable.
///
/// Time is controlled via an injectable clock so window expiry is exercised
/// deterministically without real sleeps.

/// A controllable wall clock used to advance time in window-expiry tests.
class _FakeClock {
  _FakeClock([DateTime? start]) : _now = start ?? _initialEpoch;
  static final DateTime _initialEpoch = DateTime.utc(2026, 1, 1, 0, 0, 0);
  DateTime _now;
  DateTime call() => _now;
  void advance(Duration d) => _now = _now.add(d);
}

void main() {
  group('DedupGuard — default window (AC-T10-1)', () {
    test('shouldSkip is false for a never-seen hash (normal path)', () {
      final clock = _FakeClock();
      final guard = DedupGuard(now: clock.call);
      expect(guard.shouldSkip('aaa'), isFalse);
    });

    test('shouldSkip is true inside the default 10s window, false after', () {
      final clock = _FakeClock();
      final guard = DedupGuard(now: clock.call);

      guard.markSeen('hash-1');

      // Inside the window.
      clock.advance(const Duration(seconds: 5));
      expect(guard.shouldSkip('hash-1'), isTrue);

      // Advance past the default 10s window boundary.
      clock.advance(const Duration(seconds: 6)); // total 11s
      expect(guard.shouldSkip('hash-1'), isFalse);
    });

    test('shouldSkip is false exactly at the window boundary (10s)', () {
      final clock = _FakeClock();
      final guard = DedupGuard(now: clock.call);

      guard.markSeen('hash-edge');
      clock.advance(const Duration(seconds: 10));
      // A 10s window covers [0, 10s); at exactly 10s the entry has expired.
      expect(guard.shouldSkip('hash-edge'), isFalse);
    });

    test(
      'shouldSkip on empty sha256 returns false (unseen, no format coupling)',
      () {
        final guard = DedupGuard();
        // DedupGuard intentionally does not validate sha256 shape (SRP: the
        // hash format is owned by Sha256Hasher); an empty key is simply an
        // unseen key.
        expect(guard.shouldSkip(''), isFalse);
      },
    );
  });

  group('DedupGuard — broadcast loop prevention (AC-T10-2)', () {
    test(
      'content this device PUSHed and got BROADCAST back is deduped',
      () {
        // Scenario: device PUSHes content →中枢 broadcasts it back (should not
        // happen per BR-M04, but the guard is the safety net). markSeen on
        // push → incoming broadcast shouldSkip=true.
        final clock = _FakeClock();
        final guard = DedupGuard(now: clock.call);

        // Push path marks the hash as seen.
        guard.markSeen('broadcast-hash');

        // Broadcast returns within the window.
        clock.advance(const Duration(milliseconds: 500));
        expect(guard.shouldSkip('broadcast-hash'), isTrue);
      },
    );

    test('two distinct hashes do not collide', () {
      final clock = _FakeClock();
      final guard = DedupGuard(now: clock.call);

      guard.markSeen('hash-a');
      // hash-b was never marked.
      expect(guard.shouldSkip('hash-a'), isTrue);
      expect(guard.shouldSkip('hash-b'), isFalse);
    });

    test('re-marking refreshes the window', () {
      final clock = _FakeClock();
      final guard = DedupGuard(now: clock.call);

      guard.markSeen('refresh-hash');
      clock.advance(const Duration(seconds: 8));
      // Still inside the original 10s window.
      expect(guard.shouldSkip('refresh-hash'), isTrue);

      // Re-mark resets the deadline to now (8s).
      guard.markSeen('refresh-hash');
      clock.advance(const Duration(seconds: 5)); // 13s absolute, 5s since re-mark
      expect(guard.shouldSkip('refresh-hash'), isTrue);

      // Past the refreshed 10s window.
      clock.advance(const Duration(seconds: 6)); // 19s absolute, 11s since re-mark
      expect(guard.shouldSkip('refresh-hash'), isFalse);
    });

    test('expired entry is evicted and treated as unseen (boundary)', () {
      final clock = _FakeClock();
      final guard = DedupGuard(now: clock.call);

      guard.markSeen('expire-hash');
      clock.advance(const Duration(seconds: 11));
      expect(guard.shouldSkip('expire-hash'), isFalse);
      // Re-marking after expiry works as a fresh entry.
      guard.markSeen('expire-hash');
      expect(guard.shouldSkip('expire-hash'), isTrue);
    });
  });

  group('DedupGuard — configurable window (AC-T10-3)', () {
    test('custom window of 3s dedupes inside and expires outside', () {
      final clock = _FakeClock();
      final guard = DedupGuard(
        window: const Duration(seconds: 3),
        now: clock.call,
      );

      guard.markSeen('custom-hash');
      clock.advance(const Duration(seconds: 2));
      expect(guard.shouldSkip('custom-hash'), isTrue);

      clock.advance(const Duration(seconds: 2)); // 4s total, past 3s window
      expect(guard.shouldSkip('custom-hash'), isFalse);
    });

    test('default window is 10 seconds (BR-T02)', () {
      final guard = DedupGuard();
      expect(guard.window, const Duration(seconds: 10));
    });

    test('zero-duration window never dedupes (degenerate boundary)', () {
      final clock = _FakeClock();
      final guard = DedupGuard(
        window: Duration.zero,
        now: clock.call,
      );
      guard.markSeen('zero-hash');
      // With a zero window even immediate lookup is at/after the boundary.
      expect(guard.shouldSkip('zero-hash'), isFalse);
    });
  });
}
