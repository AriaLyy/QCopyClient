/// Common base for every WS message payload (contract §2.3).
///
/// Concrete payloads live alongside this file and each expose a
/// json_serializable-generated `fromJson` factory and `toJson` method.
/// The envelope dispatches deserialization by [MessageType] and relies on
/// the polymorphic [toJson] for serialization.
abstract class MessagePayload {
  const MessagePayload();

  /// Serializes this payload to its contract wire shape.
  Map<String, dynamic> toJson();
}
