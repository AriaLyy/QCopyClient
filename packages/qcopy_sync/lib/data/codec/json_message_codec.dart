import 'dart:convert';

import '../models/messages/message_envelope.dart';
import 'message_codec.dart';

/// JSON implementation of [MessageCodec]. Contract §1.2 / §2.1.
///
/// - decode enforces the proto=="v1" guard (§1.2/§5.2 PROTO_MISMATCH) before
///   structural parsing, so an unsupported proto never reaches the envelope.
/// - encode emits compact JSON in the contract field order, which keeps
///   decode -> encode byte-stable for cross-stack fixtures (§9).
class JsonMessageCodec extends MessageCodec {
  const JsonMessageCodec();

  @override
  String encode(MessageEnvelope msg) => jsonEncode(msg.toJson());

  @override
  MessageEnvelope decode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('Message is not valid JSON');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Message must be a JSON object');
    }

    // proto guard (§1.2) takes priority over all other validation.
    final proto = decoded['proto'];
    if (proto != kSupportedProto) {
      throw ProtoMismatchException(
        received: proto?.toString() ?? '',
        expected: kSupportedProto,
      );
    }

    return MessageEnvelope.fromJson(decoded);
  }
}
