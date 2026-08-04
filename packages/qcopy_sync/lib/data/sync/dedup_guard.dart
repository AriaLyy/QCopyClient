import 'dart:collection';

/// A wall-clock provider used to read the current time.
///
/// Injected so window expiry can be exercised deterministically in tests
/// without real sleeps. Defaults to [DateTime.now] in production.
typedef TimeProvider = DateTime Function();

/// N-second dedup guard that prevents the broadcast loop (T-10 / T-F06).
///
/// When this device PUSHes clipboard content, the push path calls
/// [markSeen] with the content's sha256. The中枢 then broadcasts that
/// content to other devices and (as a safety net, even though contract
/// BR-M04 forbids echoing back to the source) it may arrive back here.
/// Before writing the clipboard / firing a notification, the broadcast
/// handler calls [shouldSkip]; if the hash was seen within the dedup
/// window the write is suppressed, avoiding an infinite copy loop
/// (terminal PRD BR-T02 / US-T06).
///
/// Semantics:
/// - The default window is **10 seconds** (BR-T02) and is configurable.
/// - A hash is considered "seen" while `now - seenAt < window`. At exactly
///   the window boundary the entry has expired (the window is half-open
///   `[0, window)`), so a 10s window dedupes for strictly less than 10s of
///   elapsed time.
/// - [markSeen] is idempotent and refreshes the deadline to the current
///   time, so repeated pushes of identical content keep extending the
///   guard window.
/// - Expired entries are swept lazily on each lookup to keep the table
///   bounded; the clipboard is a low-frequency signal so this is cheap.
///
/// This class is synchronous, framework-free (pure Dart), and performs no
/// sha256 formatting — the hash is treated as an opaque key (SRP: hash
/// shape is owned by [Sha256Hasher]).
class DedupGuard {
  /// Creates a dedup guard.
  ///
  /// [window] is how long a seen hash keeps suppressing writes; defaults to
  /// 10s per BR-T02. [now] is the wall-clock source, injectable for tests;
  /// defaults to [DateTime.now].
  DedupGuard({
    Duration window = const Duration(seconds: 10),
    TimeProvider? now,
  })  : _window = window,
        _now = now ?? DateTime.now;

  final Duration _window;
  final TimeProvider _now;

  /// sha256 -> moment it was last seen.
  final HashMap<String, DateTime> _seen = HashMap<String, DateTime>();

  /// The configured dedup window (exposed for diagnostics / assertions).
  Duration get window => _window;

  /// Returns `true` when [sha256] was marked seen and is still within the
  /// dedup window — i.e. the caller should skip the clipboard write /
  /// notification to avoid a loop.
  ///
  /// Read-only: a lookup does not refresh the deadline. Only [markSeen]
  /// does. An unseen or expired hash returns `false`.
  bool shouldSkip(String sha256) {
    _sweep();
    final seenAt = _seen[sha256];
    if (seenAt == null) {
      return false;
    }
    if (_now().difference(seenAt) >= _window) {
      // Expired — drop so future lookups are cheap and the table stays
      // bounded.
      _seen.remove(sha256);
      return false;
    }
    return true;
  }

  /// Records [sha256] as seen at the current time, (re)starting its dedup
  /// window. Called from the push path right before/after sending
  /// PUSH_CLIP so the inbound BROADCAST of the same content is suppressed.
  void markSeen(String sha256) {
    _sweep();
    _seen[sha256] = _now();
  }

  /// Drops entries whose window has elapsed. Called lazily on every public
  /// operation so the table cannot grow unbounded across a long session.
  void _sweep() {
    if (_seen.isEmpty) {
      return;
    }
    final cutoff = _now().subtract(_window);
    _seen.removeWhere((_, seenAt) => seenAt.isBefore(cutoff));
  }
}
