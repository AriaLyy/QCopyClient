import 'dart:convert';

/// Raised when an encoded WS frame exceeds the contract single-frame ceiling.
///
/// Maps to contract §2.2 / §5.2: the server would reject the frame and send
/// `ERROR{code: MSG_TOO_LARGE, fatal: true}` followed by WS close code 1009.
/// This exception is the client-side guard that prevents that scenario by
/// failing before the bytes reach the wire.
class FrameTooLargeException implements Exception {
  const FrameTooLargeException({
    required this.byteLength,
    required this.maxBytes,
  });

  /// The actual encoded byte count that triggered the guard.
  final int byteLength;

  /// The maximum allowed bytes (default 4 MB, contract §2.2).
  final int maxBytes;

  @override
  String toString() =>
      'FrameTooLargeException: encoded frame is $byteLength bytes, '
      'exceeds the $maxBytes-byte (4 MB) single-frame ceiling '
      '(contract §2.2 MSG_TOO_LARGE)';
}

/// Enforces the contract single-frame byte ceiling (§2.2: 4 MB including base64
/// inflation) before a frame is written to the wire.
///
/// Counting is performed on the UTF-8 byte representation of the encoded JSON
/// string, not the Dart character count, so multi-byte characters are correctly
/// accounted for.
class FrameGuard {
  const FrameGuard({this.maxBytes = maxFrameBytes});

  /// The contract single-frame payload ceiling: 4 MB (§2.2).
  static const int maxFrameBytes = 4 * 1024 * 1024; // 4,194,304

  /// The byte limit this guard enforces.
  final int maxBytes;

  /// Throws [FrameTooLargeException] if [encoded] exceeds [maxBytes].
  ///
  /// [encoded] is the JSON string produced by [MessageCodec.encode].
  void guard(String encoded) {
    final byteLength = utf8.encode(encoded).length;
    if (byteLength > maxBytes) {
      throw FrameTooLargeException(byteLength: byteLength, maxBytes: maxBytes);
    }
  }
}
