// AC-T02-1: All 20 MessageType values must survive encode -> decode -> encode
// and produce byte-identical output plus preserved scalar fields.
//
// Contract source: 协议契约 v1 §2.3 (20 MessageType enum) / §9 (PUSH_CLIP test point).
import 'package:test/test.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Builds a representative, fully-typed [MessagePayload] for every
/// [MessageType]. Each payload is filled with the contract fields so the
/// roundtrip exercises real serialization rather than empty shells.
MessagePayload _payloadFor(MessageType t) {
  switch (t) {
    case MessageType.auth:
      return AuthPayload(
        deviceId: 'dev-01',
        clientChallenge: 'a'.padRight(64, 'a'),
      );
    case MessageType.authChallenge:
      return AuthChallengePayload(
        serverChallenge: 'b'.padRight(64, 'b'),
        serverCertPem: '-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----',
        ts: 1690000000001,
        nonce: 'c'.padRight(32, 'c'),
      );
    case MessageType.authProof:
      return AuthProofPayload(signature: 'c2lnbmF0dXJl');
    case MessageType.authOk:
      return AuthOkPayload(deviceId: 'dev-01', serverTs: 1690000000002);
    case MessageType.authFail:
      return AuthFailPayload(code: 'SIG_INVALID', reason: 'bad signature');
    case MessageType.pushClip:
      return PushClipPayload(
        type: ClipType.text,
        body: ClipBody(text: 'hello'),
        sourceDevice: 'dev-01',
        sourceApp: 'com.qcopy.desktop',
        clientTs: 1690000000003,
        dedupHash: 'd'.padRight(64, 'd'),
      );
    case MessageType.ack:
      return AckPayload(
        serverTs: 1690000000004,
        storageKey: 'e'.padRight(64, 'e'),
        accepted: true,
      );
    case MessageType.broadcastClip:
      return BroadcastClipPayload(
        type: ClipType.text,
        body: ClipBody(text: 'hi'),
        sourceDevice: 'dev-02',
        sourceApp: 'com.qcopy.desktop',
        clientTs: 1690000000005,
        serverTs: 1690000000006,
        recordId: 'rec-01',
      );
    case MessageType.sync:
      return SyncPayload(lastCursor: 1690000000000, limit: 100);
    case MessageType.syncBatch:
      return SyncBatchPayload(
        records: [
          {'record_id': 'rec-01', 'server_ts': 1690000000010},
        ],
        hasMore: false,
        nextCursor: 1690000000010,
      );
    case MessageType.downloadFile:
      return DownloadFilePayload(
        storageKey: 'f'.padRight(64, 'f'),
        range: DownloadRange(start: 0, end: 1023),
      );
    case MessageType.fileChunk:
      return FileChunkPayload(
        storageKey: 'g'.padRight(64, 'g'),
        seq: 1,
        totalSeq: 3,
        dataBase64: 'Y2h1bmsx',
        eof: false,
      );
    case MessageType.pin:
      return PinPayload(recordId: 'rec-01', pinned: true);
    case MessageType.delete:
      return DeletePayload(recordId: 'rec-01');
    case MessageType.broadcastPin:
      return BroadcastChangePayload(
        recordId: 'rec-01',
        serverTs: 1690000000007,
        byDevice: 'dev-03',
      );
    case MessageType.broadcastDelete:
      return BroadcastChangePayload(
        recordId: 'rec-02',
        serverTs: 1690000000008,
        byDevice: 'dev-03',
      );
    case MessageType.ping:
      return PingPongPayload();
    case MessageType.pong:
      return PingPongPayload();
    case MessageType.kicked:
      return KickedPayload(reason: 'revoked');
    case MessageType.error:
      return ErrorPayload(code: 'CURSOR_OUT_OF_TTL', reason: 'cursor too old', fatal: false);
    case MessageType.favoritesQuery:
      return const FavoritesQueryPayload(keys: ['a'], deletedSince: 1690000000019);
    case MessageType.favoritesSnapshot:
      return const FavoritesSnapshotPayload(
        pinned: ['a'],
        missing: ['b'],
        deleted: [DeletedKeyPayload(recordId: 'b', deletedAt: 1690000000019)],
        deletedCursor: 1690000000019,
      );
  }
}

void main() {
  late JsonMessageCodec codec;

  setUp(() {
    codec = JsonMessageCodec();
  });

  // 20 of the base contract + FAVORITES_QUERY / FAVORITES_SNAPSHOT of the
  // favorites addendum (§4.7 / §4.8).
  group('AC-T02-1 MessageType roundtrip (all 22)', () {
    test('MessageType has exactly 22 values', () {
      expect(MessageType.values, hasLength(22));
    });

    for (final t in MessageType.values) {
      test('roundtrip ${t.wireName} preserves type and is byte-identical', () {
        final env = MessageEnvelope(
          proto: 'v1',
          type: t,
          msgId: '11111111-1111-4111-8111-111111111111',
          ts: 1690000000000,
          payload: _payloadFor(t),
        );

        final encoded1 = codec.encode(env);
        final decoded = codec.decode(encoded1);
        final encoded2 = codec.encode(decoded);

        // Value preservation of scalar envelope fields.
        expect(decoded.proto, 'v1');
        expect(decoded.type, t);
        expect(decoded.msgId, env.msgId);
        expect(decoded.ts, env.ts);

        // Byte-identical stability: encode(decode(encode(x))) == encode(x).
        expect(encoded2, encoded1);
      });
    }

    test('MessageType wireNames align with contract §2.3', () {
      const expected = <String>[
        'AUTH',
        'AUTH_CHALLENGE',
        'AUTH_PROOF',
        'AUTH_OK',
        'AUTH_FAIL',
        'PUSH_CLIP',
        'ACK',
        'BROADCAST_CLIP',
        'SYNC',
        'SYNC_BATCH',
        'DOWNLOAD_FILE',
        'FILE_CHUNK',
        'PIN',
        'DELETE',
        'BROADCAST_PIN',
        'BROADCAST_DELETE',
        'PING',
        'PONG',
        'KICKED',
        'ERROR',
        'FAVORITES_QUERY',
        'FAVORITES_SNAPSHOT',
      ];
      expect(MessageType.values.map((e) => e.wireName).toList(), expected);
    });
  });
}
