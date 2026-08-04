import 'dart:async';

import 'package:cryptography/cryptography.dart';

/// Content-addressed SHA-256 hasher.
///
/// Produces lowercase-hex SHA-256 digests used as `dedup_hash` and
/// `storage_key` across the sync core. Aligns with the protocol contract:
///
///   `storage_key = hex(sha256(raw body))`   (contract §4.3.1)
///
/// Two entry points:
/// - [hashBytes]: hashes an in-memory byte list in one shot.
/// - [hashStream]: hashes a chunked [Stream] **incrementally** without
///   buffering the whole payload, so large file uploads/downloads keep a
///   bounded memory footprint.
///
/// Both return the same lowercase-hex 64-character digest for identical
/// input bytes (AC-T03-2). The class is stateless and cheap; prefer
/// `const Sha256Hasher()`.
///
/// Design notes:
/// - Uses `Sha256().toSync()` for the streaming sink so chunks are fed to
///   an incremental pure-Dart engine rather than concatenated in memory.
/// - Hex encoding is implemented locally to avoid depending on a
///   non-public cryptography helper; output is always lowercase.

/// SHA-256 hasher for content addressing (T-03 / T-F05).
class Sha256Hasher {
  /// Stateless hasher; prefer `const Sha256Hasher()`.
  const Sha256Hasher();

  /// Hashes [data] and returns `hex(sha256(data))`.
  ///
  /// Matches contract §4.3.1 `storage_key = hex(sha256(raw body))`.
  Future<String> hashBytes(List<int> data) async {
    final digest = await Sha256().hash(data);
    return _toHex(digest.bytes);
  }

  /// Hashes [data] incrementally and returns `hex(sha256(data))`.
  ///
  /// The stream is consumed chunk by chunk via an incremental hash sink,
  /// so the full payload is never buffered. Result is identical to
  /// [hashBytes] for the same bytes (AC-T03-2).
  Future<String> hashStream(Stream<List<int>> data) async {
    final sink = Sha256().toSync().newHashSink();
    await for (final chunk in data) {
      sink.add(chunk);
    }
    sink.close();
    final digest = await sink.hash();
    return _toHex(digest.bytes);
  }

  /// Encodes [bytes] as a lowercase hex string (no separators).
  static String _toHex(List<int> bytes) {
    final out = StringBuffer();
    for (final b in bytes) {
      out.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return out.toString();
  }
}
