// T-09 / T-F04: Last-Write-Wins merger for clip records.
// Tech spec §3.5 / contract §2.3.
//
// Records arrive as opaque JSON maps (SYNC_BATCH delivers
// `List<Map<String, dynamic>>`). The merger inspects only the `server_ts`
// (LWW ordering) and `pinned` (TTL exemption) wire fields — it is agnostic
// to the rest of the payload, keeping the codec and merge concerns cleanly
// separated (SRP).
//
// This file is pure Dart (zero host-framework dependency).
library;

/// Wire field names within opaque record maps.
///
/// These mirror the snake_case keys used by SYNC_BATCH / BROADCAST_CLIP on
/// the wire (contract §2.3). Kept as constants to avoid magic strings.
const String _serverTsField = 'server_ts';
const String _pinnedField = 'pinned';

/// Last-Write-Wins merger for clip records (tech spec §3.5).
///
/// Two responsibilities:
/// 1. **LWW merge** — when the same logical record (same `record_id`) arrives
///    twice (e.g. via BROADCAST and SYNC_BATCH), the one with the higher
///    `server_ts` wins. Ties are broken in favour of the incoming record
///    ("last write wins" — the later delivery is treated as the newest write).
/// 2. **TTL eviction** — records older than a cutoff are evicted, except
///    pinned records which are always retained (tech spec: "pinned 项不被
///    TTL 清理").
///
/// The merger is stateless and const-constructible — safe to share across
/// isolates and reuse indefinitely.
class LwwMerger {
  const LwwMerger();

  /// Returns the winning record by server_ts (last-write-wins).
  ///
  /// The record with the higher `server_ts` wins. When `server_ts` is equal,
  /// [incoming] wins (it represents the most recent delivery / "last write").
  ///
  /// A missing `server_ts` field defaults to 0 (oldest possible), so a record
  /// without a timestamp always loses to one that has one.
  ///
  /// The returned map is the winning record instance itself (no copy) — the
  /// caller can use [identical] to detect whether the incoming record won.
  Map<String, dynamic> merge(
    Map<String, dynamic> existing,
    Map<String, dynamic> incoming,
  ) {
    final existingTs = _readServerTs(existing);
    final incomingTs = _readServerTs(incoming);

    // Strictly greater wins; ties go to incoming (last write).
    if (incomingTs >= existingTs) {
      return incoming;
    }
    return existing;
  }

  /// Returns the subset of [records] that survive TTL eviction.
  ///
  /// A record is evicted when its `server_ts` is strictly less than
  /// [cutoffTs]. Pinned records (`pinned == true`) are exempt — they are
  /// always kept regardless of age (tech spec §3.5).
  ///
  /// At the boundary (`server_ts == cutoffTs`) the record is considered fresh
  /// and is retained.
  List<Map<String, dynamic>> evictExpired(
    List<Map<String, dynamic>> records, {
    required int cutoffTs,
  }) {
    return records.where((r) {
      if (_readPinned(r)) return true;
      return _readServerTs(r) >= cutoffTs;
    }).toList(growable: false);
  }

  /// Reads `server_ts` as an int, defaulting to 0 when absent or non-numeric.
  int _readServerTs(Map<String, dynamic> record) {
    final value = record[_serverTsField];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }

  /// Reads `pinned` as a bool, defaulting to false when absent.
  bool _readPinned(Map<String, dynamic> record) {
    final value = record[_pinnedField];
    if (value is bool) return value;
    return false;
  }
}
