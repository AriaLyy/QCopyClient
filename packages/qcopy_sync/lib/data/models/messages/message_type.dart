/// All 22 WebSocket message types: the 20 of contract §2.3 plus
/// FAVORITES_QUERY / FAVORITES_SNAPSHOT of the favorites addendum (§4.7/§4.8).
///
/// Each value exposes its contract wire name (uppercase) so the codec can
/// emit/parse the exact strings the Rust hub and Vue dashboard exchange.
enum MessageType {
  auth,
  authChallenge,
  authProof,
  authOk,
  authFail,
  pushClip,
  ack,
  broadcastClip,
  sync,
  syncBatch,
  downloadFile,
  fileChunk,
  pin,
  delete,
  broadcastPin,
  broadcastDelete,
  ping,
  pong,
  kicked,
  error,
  favoritesQuery,
  favoritesSnapshot;

  /// Contract §2.3 wire name (uppercase, stable across stacks).
  String get wireName {
    switch (this) {
      case MessageType.auth:
        return 'AUTH';
      case MessageType.authChallenge:
        return 'AUTH_CHALLENGE';
      case MessageType.authProof:
        return 'AUTH_PROOF';
      case MessageType.authOk:
        return 'AUTH_OK';
      case MessageType.authFail:
        return 'AUTH_FAIL';
      case MessageType.pushClip:
        return 'PUSH_CLIP';
      case MessageType.ack:
        return 'ACK';
      case MessageType.broadcastClip:
        return 'BROADCAST_CLIP';
      case MessageType.sync:
        return 'SYNC';
      case MessageType.syncBatch:
        return 'SYNC_BATCH';
      case MessageType.downloadFile:
        return 'DOWNLOAD_FILE';
      case MessageType.fileChunk:
        return 'FILE_CHUNK';
      case MessageType.pin:
        return 'PIN';
      case MessageType.delete:
        return 'DELETE';
      case MessageType.broadcastPin:
        return 'BROADCAST_PIN';
      case MessageType.broadcastDelete:
        return 'BROADCAST_DELETE';
      case MessageType.ping:
        return 'PING';
      case MessageType.pong:
        return 'PONG';
      case MessageType.kicked:
        return 'KICKED';
      case MessageType.error:
        return 'ERROR';
      case MessageType.favoritesQuery:
        return 'FAVORITES_QUERY';
      case MessageType.favoritesSnapshot:
        return 'FAVORITES_SNAPSHOT';
    }
  }

  static final Map<String, MessageType> _byWireName = {
    for (final v in MessageType.values) v.wireName: v,
  };

  /// Resolves a contract wire name into a [MessageType].
  ///
  /// Throws [FormatException] for an unknown value, surfacing a
  /// schema-validation error at the codec boundary.
  static MessageType fromWireName(String wire) {
    final v = _byWireName[wire];
    if (v == null) {
      throw FormatException('Unknown MessageType: "$wire"');
    }
    return v;
  }
}
