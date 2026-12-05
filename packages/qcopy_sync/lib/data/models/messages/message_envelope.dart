import 'ack_payload.dart';
import 'auth_payloads.dart';
import 'broadcast_clip_payload.dart';
import 'control_payloads.dart';
import 'error_payload.dart';
import 'favorites_payloads.dart';
import 'file_payloads.dart';
import 'message_payload.dart';
import 'message_type.dart';
import 'push_clip_payload.dart';
import 'sync_payloads.dart';

/// The universal WS message envelope. Contract §2.1.
///
/// Field order is fixed to the contract wire order
/// (proto, type, msg_id, ts, payload) so encode/decode is byte-stable.
///
/// proto validation (== "v1") is owned by the codec layer, not this model;
/// the envelope only performs structural deserialization and payload
/// dispatch by [MessageType].
class MessageEnvelope {
  const MessageEnvelope({
    required this.proto,
    required this.type,
    required this.msgId,
    required this.ts,
    required this.payload,
  });

  /// Protocol version. Contract §1.2: must be "v1".
  final String proto;

  final MessageType type;

  /// Request-response correlation id (uuid v4).
  final String msgId;

  /// unix_ms timestamp.
  final int ts;

  final MessagePayload payload;

  /// Deserializes an envelope map, dispatching the payload by [MessageType].
  ///
  /// Assumes proto validation has already been performed by the codec.
  factory MessageEnvelope.fromJson(Map<String, dynamic> json) {
    final typeWire = json['type'];
    if (typeWire is! String) {
      throw const FormatException('Missing or invalid "type" field');
    }
    final type = MessageType.fromWireName(typeWire);

    final rawPayload = json['payload'];
    if (rawPayload is! Map<String, dynamic>) {
      throw const FormatException('Invalid "payload": expected a JSON object');
    }

    return MessageEnvelope(
      proto: json['proto'] as String,
      type: type,
      msgId: json['msg_id'] as String,
      ts: json['ts'] as int,
      payload: _dispatchPayload(type, rawPayload),
    );
  }

  /// Serializes in the contract wire field order (§2.1).
  Map<String, dynamic> toJson() => <String, dynamic>{
        'proto': proto,
        'type': type.wireName,
        'msg_id': msgId,
        'ts': ts,
        'payload': payload.toJson(),
      };

  /// Dispatches payload deserialization by message type (§2.3).
  static MessagePayload _dispatchPayload(
    MessageType type,
    Map<String, dynamic> json,
  ) {
    switch (type) {
      case MessageType.auth:
        return AuthPayload.fromJson(json);
      case MessageType.authChallenge:
        return AuthChallengePayload.fromJson(json);
      case MessageType.authProof:
        return AuthProofPayload.fromJson(json);
      case MessageType.authOk:
        return AuthOkPayload.fromJson(json);
      case MessageType.authFail:
        return AuthFailPayload.fromJson(json);
      case MessageType.pushClip:
        return PushClipPayload.fromJson(json);
      case MessageType.ack:
        return AckPayload.fromJson(json);
      case MessageType.broadcastClip:
        return BroadcastClipPayload.fromJson(json);
      case MessageType.sync:
        return SyncPayload.fromJson(json);
      case MessageType.syncBatch:
        return SyncBatchPayload.fromJson(json);
      case MessageType.downloadFile:
        return DownloadFilePayload.fromJson(json);
      case MessageType.fileChunk:
        return FileChunkPayload.fromJson(json);
      case MessageType.pin:
        return PinPayload.fromJson(json);
      case MessageType.delete:
        return DeletePayload.fromJson(json);
      case MessageType.broadcastPin:
      case MessageType.broadcastDelete:
        return BroadcastChangePayload.fromJson(json);
      case MessageType.ping:
      case MessageType.pong:
        return PingPongPayload.fromJson(json);
      case MessageType.kicked:
        return KickedPayload.fromJson(json);
      case MessageType.error:
        return ErrorPayload.fromJson(json);
      case MessageType.favoritesQuery:
        return FavoritesQueryPayload.fromJson(json);
      case MessageType.favoritesSnapshot:
        return FavoritesSnapshotPayload.fromJson(json);
    }
  }
}
