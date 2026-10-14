// Length-prefixed frame codec for the hub's raw-TCP LAN gateway.
//
// Extracted verbatim from `lan_pairing_client.dart`'s private `_FrameChannel`
// so the pairing flow and the resident session transport share ONE framing
// implementation (hub ground truth: `gateway/src/frame.rs`).
//
// Wire format (contract §2.2 / frame.rs):
//
//   [4-byte BIG-ENDIAN unsigned payload length][payload bytes]
//
// The length counts the payload ONLY — the 4-byte header is excluded
// (`frame.rs:73` writes `(payload.len() as u32).to_be_bytes()` then the
// payload). Payload ceiling is 4 MiB (frame.rs:16 MAX_FRAME_BYTES).
//
// Error semantics, mirrored from the hub reader:
//   * `len == 0`        → empty frame (frame.rs:51 FrameError::Empty)
//   * `len > cap`       → rejected **before** the body is buffered
//                         (frame.rs:54 — guards a 4 GiB allocation from one
//                         header)
//   * oversized write   → rejected locally (frame.rs:70)
//
// The hub treats ANY framing error as a hard socket teardown — it never sends
// an error frame first (connection.rs:137 breaks the loop on every
// `FrameError` variant). Callers must therefore close the connection when
// [LanFrameException] escapes [LanFrameDecoder.takeFrames].
//
// This file is pure Dart (zero host-framework dependency).
library qcopy_sync.data.transport.lan_frame_codec;

import 'dart:typed_data';

/// Wire length-prefix ceiling (contract §2.2: 4 MiB; frame.rs:16).
const int kLanMaxFrameBytes = 4 * 1024 * 1024;

/// Size of the big-endian length header, excluded from the payload count.
const int kLanFrameHeaderBytes = 4;

/// Raised on any framing violation — both locally-generated (write) and
/// peer-announced (read). Terminal: the socket must be torn down.
class LanFrameException implements Exception {
  const LanFrameException(this.message, {this.length});

  /// Human-readable description, worded after the hub's `FrameError` Display.
  final String message;

  /// The offending payload length, when known.
  final int? length;

  @override
  String toString() => 'LanFrameException: $message';
}

/// Wraps [payload] in the gateway's `[4-byte BE length][payload]` framing.
///
/// Throws [LanFrameException] for an empty payload (never valid on the wire)
/// or one exceeding [maxBytes]. The default [maxBytes] is the wire cap; callers
/// that add per-frame overhead on top of the payload (the sealed session codec
/// prepends a 24-byte nonce and appends a 16-byte tag) pass a smaller budget so
/// the framed write can never breach the hub cap.
Uint8List encodeLanFrame(List<int> payload, {int maxBytes = kLanMaxFrameBytes}) {
  if (payload.isEmpty) {
    throw const LanFrameException('empty frame', length: 0);
  }
  if (payload.length > maxBytes) {
    throw LanFrameException(
      'frame too large: ${payload.length} bytes (max $maxBytes)',
      length: payload.length,
    );
  }
  final length = payload.length;
  final frame = Uint8List(kLanFrameHeaderBytes + length);
  frame[0] = (length >> 24) & 0xff;
  frame[1] = (length >> 16) & 0xff;
  frame[2] = (length >> 8) & 0xff;
  frame[3] = length & 0xff;
  frame.setRange(kLanFrameHeaderBytes, frame.length, payload);
  return frame;
}

/// Incremental reader that reassembles gateway frames from arbitrary socket
/// chunk boundaries (TCP may split or coalesce: frame.rs's Rust test
/// `partial_header_then_rest_is_assembled` covers the same behaviour).
///
/// Feed every received chunk to [add], then drain whole payloads with
/// [takeFrames]. The decoder preserves frame boundaries and never delivers a
/// partial payload.
class LanFrameDecoder {
  /// Creates a decoder, optionally with a non-default payload ceiling.
  LanFrameDecoder({this.maxBytes = kLanMaxFrameBytes});

  /// Maximum accepted payload length (announced lengths above it throw).
  final int maxBytes;

  final BytesBuilder _buffer = BytesBuilder(copy: true);

  /// Buffers one raw socket chunk.
  void add(List<int> chunk) {
    if (chunk.isEmpty) return;
    _buffer.add(chunk);
  }

  /// Removes and returns every complete payload currently buffered.
  ///
  /// Throws [LanFrameException] when the next announced length is zero or above
  /// [maxBytes]; the offending header is left in the buffer so the error is
  /// reproducible for logging, and the caller is expected to tear the socket
  /// down (the hub does exactly the same).
  List<Uint8List> takeFrames() {
    if (_buffer.isEmpty) return const <Uint8List>[];
    final bytes = _buffer.takeBytes();

    final frames = <Uint8List>[];
    var offset = 0;
    while (bytes.length - offset >= kLanFrameHeaderBytes) {
      final length = (bytes[offset] << 24) |
          (bytes[offset + 1] << 16) |
          (bytes[offset + 2] << 8) |
          bytes[offset + 3];

      if (length == 0) {
        _keepFrom(bytes, offset);
        throw const LanFrameException('empty frame', length: 0);
      }
      if (length > maxBytes) {
        _keepFrom(bytes, offset);
        throw LanFrameException(
          'frame too large: $length bytes (max $maxBytes)',
          length: length,
        );
      }
      if (bytes.length - offset < kLanFrameHeaderBytes + length) {
        // Incomplete body — wait for the next chunk.
        break;
      }

      frames.add(Uint8List.fromList(bytes.sublist(
        offset + kLanFrameHeaderBytes,
        offset + kLanFrameHeaderBytes + length,
      )));
      offset += kLanFrameHeaderBytes + length;
    }

    if (offset < bytes.length) {
      _buffer.add(bytes.sublist(offset));
    }
    return frames;
  }

  /// Any buffered byte count not yet consumed as a whole frame.
  int get pendingBytes => _buffer.length;

  void _keepFrom(Uint8List bytes, int offset) {
    if (offset < bytes.length) _buffer.add(bytes.sublist(offset));
  }
}
