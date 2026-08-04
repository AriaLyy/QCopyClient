import '../models/messages/message_envelope.dart';

/// The protocol version this codec accepts. Contract §1.2.
const String kSupportedProto = 'v1';

/// Encodes/decodes [MessageEnvelope]s to/from the wire format.
///
/// Implementations MUST enforce the contract proto version guard (§1.2/§5.2)
/// on decode and emit byte-stable wire JSON on encode.
abstract class MessageCodec {
  const MessageCodec();

  /// Serializes [msg] to its wire representation.
  String encode(MessageEnvelope msg);

  /// Parses [raw] into an [MessageEnvelope].
  ///
  /// Throws [ProtoMismatchException] when proto != "v1" (contract §1.2/§5.2).
  MessageEnvelope decode(String raw);
}

/// Raised when an incoming message carries a proto version other than "v1".
///
/// Maps to contract §5.2 `PROTO_MISMATCH` (REST 400 / WS ERROR fatal=true).
class ProtoMismatchException implements Exception {
  const ProtoMismatchException({required this.received, required this.expected});

  /// The proto value received from the peer (may be empty when absent).
  final String received;

  /// The proto value this build supports ("v1").
  final String expected;

  @override
  String toString() =>
      'ProtoMismatchException: expected proto "$expected" but received "$received"';
}
