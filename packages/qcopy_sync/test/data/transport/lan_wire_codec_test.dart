// Gateway wire-shape adapter tests.
//
// The hub's LAN gateway does NOT speak the WebSocket contract §2.4 shapes for
// two message families, both verified against the hub source:
//
//  * PUSH_CLIP outbound — bridge.rs:165-192 reads FLAT keys off the payload:
//    `type`, `payload` (a STRING), `data_b64`, `mime`, `client_ts`. The
//    contract model nests the content in a ClipBody object under `payload`
//    (push_clip_payload.g.dart), so a raw contract frame would store a record
//    with no content at all.
//  * BROADCAST_CLIP inbound — connection.rs:104-111 seals the payload as a whole
//    `ClipboardRecord` (domain/src/clipboard.rs:56-79): `id` (not `record_id`),
//    `payload` as a string, `blob_storage_key`, `pinned`, `expires_at`, and NO
//    `source_app`. BroadcastClipPayload requires the contract shape.
//  * ACK inbound — bridge.rs:267/271 replies to PIN/DELETE with `{accepted}` only
//    (no `server_ts`), and bridge.rs:207 emits `code` as Rust's `{:?}` of
//    `RejectCode` ("QuotaExceeded"), not contract §5.2 SCREAMING_SNAKE_CASE.
//
// `LanWireCodec` keeps the kernel's models (PushClipUseCase, Heartbeat,
// CursorReplay) untouched by translating at the codec seam.
import 'dart:convert';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

/// A well-formed content key (protocol addendum §2: 64 lower-case hex chars).
const String kContentKey =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

void main() {
  const codec = LanWireCodec();

  group('outbound PUSH_CLIP flattening', () {
    MessageEnvelope push(PushClipPayload payload) => MessageEnvelope(
          proto: 'v1',
          type: MessageType.pushClip,
          msgId: 'c-1',
          ts: 1700000000000,
          payload: payload,
        );

    Map<String, dynamic> wireOf(PushClipPayload payload) =>
        (jsonDecode(codec.encode(push(payload))) as Map<String, dynamic>)['payload']
            as Map<String, dynamic>;

    test('text clip: body.text becomes the flat payload string', () {
      final wire = wireOf(const PushClipPayload(
        type: ClipType.text,
        body: ClipBody(text: 'hello world'),
        sourceDevice: 'dev-1',
        sourceApp: 'terminal',
        clientTs: 1699999999000,
      ));

      expect(wire['type'], 'text');
      expect(wire['payload'], 'hello world');
      expect(wire['client_ts'], 1699999999000);
      // The hub reads these five keys and nothing else (bridge.rs:170-191).
      expect(wire.keys, unorderedEquals({'type', 'payload', 'client_ts'}));
    });

    test('file_small: data_b64 + mime are hoisted, no nested object survives',
        () {
      final wire = wireOf(const PushClipPayload(
        type: ClipType.fileSmall,
        body: ClipBody(
          dataB64: 'YWJj',
          mime: 'application/pdf',
          filename: 'doc.pdf',
          size: 3,
        ),
        sourceDevice: 'dev-1',
        sourceApp: 'terminal',
        clientTs: 1699999999000,
      ));

      expect(wire['type'], 'file_small');
      expect(wire['data_b64'], 'YWJj');
      expect(wire['mime'], 'application/pdf');
      expect(wire['client_ts'], 1699999999000);
      expect(wire['payload'], isNot(isA<Map>()));
      expect(wire.containsKey('payload'), isFalse);
    });

    test('image: inline thumbnail travels as data_b64', () {
      final wire = wireOf(const PushClipPayload(
        type: ClipType.image,
        body: ClipBody(thumbnailB64: 'tmb64', mime: 'image/png'),
        sourceDevice: 'dev-1',
        sourceApp: 'terminal',
        clientTs: 1,
      ));
      expect(wire['data_b64'], 'tmb64');
      expect(wire['mime'], 'image/png');
      expect(wire['type'], 'image');
    });

    test('file_large: storage_key passes through (bytes stay on REST)', () {
      final wire = wireOf(const PushClipPayload(
        type: ClipType.fileLarge,
        body: ClipBody(storageKey: 'deadbeef', filename: 'big.zip', size: 999999),
        sourceDevice: 'dev-1',
        sourceApp: 'terminal',
        clientTs: 7,
      ));
      expect(wire['type'], 'file_large');
      expect(wire['storage_key'], 'deadbeef');
      // bridge.rs ignores these three; they are kept for hub-side forward
      // compatibility only, never relied upon by the kernel.
      expect(wire['filename'], 'big.zip');
      expect(wire['size'], 999999);
    });

    test('hub-owned envelope fields are not duplicated into payload', () {
      // bridge.rs:182-186 stamps source_device from the AUTHENTICATED session.
      final wire = wireOf(const PushClipPayload(
        type: ClipType.text,
        body: ClipBody(text: 'x'),
        sourceDevice: 'dev-1',
        sourceApp: 'terminal',
        clientTs: 1,
      ));
      expect(wire.containsKey('source_device'), isFalse);
      expect(wire.containsKey('source_app'), isFalse);
    });

    // Protocol addendum "favorites" §2 / §4.1: dedup_hash is the sender's
    // content key and the hub resolves PIN / DELETE by it. Dropping it here is
    // what kept favorites from ever matching a hub record.
    test('push_clip_forwards_dedup_hash', () {
      final wire = wireOf(const PushClipPayload(
        type: ClipType.text,
        body: ClipBody(text: 'x'),
        sourceDevice: 'dev-1',
        sourceApp: 'terminal',
        clientTs: 1,
        dedupHash: kContentKey,
      ));
      expect(wire['dedup_hash'], kContentKey);
    });

    test('push_clip_without_dedup_hash_still_encodes', () {
      final wire = wireOf(const PushClipPayload(
        type: ClipType.text,
        body: ClipBody(text: 'x'),
        sourceDevice: 'dev-1',
        sourceApp: 'terminal',
        clientTs: 1,
      ));
      expect(wire.containsKey('dedup_hash'), isFalse);
      expect(wire.keys, unorderedEquals({'type', 'payload', 'client_ts'}));
    });

    test('envelope keeps contract field order and its own ts', () {
      final json = jsonDecode(codec.encode(push(const PushClipPayload(
        type: ClipType.text,
        body: ClipBody(text: 'x'),
        sourceDevice: 'dev-1',
        sourceApp: 'terminal',
        clientTs: 1,
      )))) as Map<String, dynamic>;
      expect(json.keys, ['proto', 'type', 'msg_id', 'ts', 'payload']);
      expect(json['msg_id'], 'c-1');
    });

    test('other outbound types are emitted verbatim', () {
      expect(
        codec.decode(codec.encode(const MessageEnvelope(
          proto: 'v1',
          type: MessageType.sync,
          msgId: 's-1',
          ts: 5,
          payload: SyncPayload(lastCursor: 42, limit: 10),
        ))).payload,
        isA<SyncPayload>()
            .having((p) => p.lastCursor, 'lastCursor', 42)
            .having((p) => p.limit, 'limit', 10),
      );

      final ping = jsonDecode(codec.encode(const MessageEnvelope(
        proto: 'v1',
        type: MessageType.ping,
        msgId: 'p-1',
        ts: 6,
        payload: PingPongPayload(),
      ))) as Map<String, dynamic>;
      expect(ping['type'], 'PING');
      expect(ping['payload'], isEmpty);
    });
  });

  group('inbound BROADCAST_CLIP record shape', () {
    // Exactly what connection.rs:104-111 seals: Envelope{BROADCAST_CLIP,
    // payload = serde of ClipboardRecord (snake_case)}.
    Map<String, dynamic> hubRecord({
      String type = 'text',
      String? payload = 'from desktop',
      String? blobStorageKey,
      bool? pinned = false,
      String? dedupHash = 'dh-1',
      String? filename,
      String? mime,
      int? size,
    }) =>
        {
          'proto': 'v1',
          'type': 'BROADCAST_CLIP',
          'msg_id': 'srv-uuid-1',
          'ts': 1700000000900,
          'payload': {
            'id': 'rec-1',
            'server_ts': 1700000000500,
            'source_device': 'dev-2',
            'client_ts': 1700000000400,
            'type': type,
            'payload': payload,
            'blob_storage_key': blobStorageKey,
            if (filename != null) 'filename': filename,
            if (mime != null) 'mime': mime,
            if (size != null) 'size': size,
            if (dedupHash != null) 'dedup_hash': dedupHash,
            if (pinned != null) 'pinned': pinned,
            'expires_at': 1700086400500,
          },
        };

    test('snake_case record fields decode into BroadcastClipPayload', () {
      final env = codec.decode(jsonEncode(hubRecord()));

      expect(env.type, MessageType.broadcastClip);
      final clip = env.payload as BroadcastClipPayload;
      expect(clip.recordId, 'rec-1');
      expect(clip.serverTs, 1700000000500);
      expect(clip.clientTs, 1700000000400);
      expect(clip.sourceDevice, 'dev-2');
      expect(clip.type, ClipType.text);
      expect(clip.body.text, 'from desktop');
      expect(clip.dedupHash, 'dh-1');
      // The envelope's own ts is the hub's broadcast time, not the record's.
      expect(env.ts, 1700000000900);
    });

    test('hub-only fields fall back to safe defaults instead of throwing', () {
      // `source_app` does not exist on the gateway record; `pinned` /
      // `expires_at` have no contract slot.
      final clip = codec.decode(jsonEncode(hubRecord(pinned: true))).payload
          as BroadcastClipPayload;
      expect(clip.sourceApp, isEmpty);
    });

    test('web_url / unknown hub clip types degrade to text (never a decode error)',
        () {
      final url = codec.decode(jsonEncode(hubRecord(
        type: 'web_url',
        payload: 'https://example.com',
      ))).payload as BroadcastClipPayload;
      expect(url.type, ClipType.text);
      expect(url.body.text, 'https://example.com');

      final odd = codec.decode(jsonEncode(hubRecord(type: 'file_large')))
          .payload as BroadcastClipPayload;
      expect(odd.type, ClipType.fileLarge);
    });

    test('blob-backed record exposes storage_key through the body', () {
      final clip = codec.decode(jsonEncode(hubRecord(
        type: 'file_large',
        payload: null,
        blobStorageKey: 'sha256hex',
      ))).payload as BroadcastClipPayload;
      expect(clip.body.text, isNull);
      expect(clip.body.storageKey, 'sha256hex');
    });

    // The record's flat file columns and its dual-purpose inline slot. Before
    // this, filename/mime/size were dropped (every received file row read
    // 'file') and a base64 image slot decoded as TEXT, so a received picture
    // could never preview.
    test('record file columns ride into the body', () {
      final clip = codec.decode(jsonEncode(hubRecord(
        type: 'file_large',
        payload: null,
        blobStorageKey: 'sha256hex',
        filename: 'report.pdf',
        mime: 'application/pdf',
        size: 20480,
      ))).payload as BroadcastClipPayload;

      expect(clip.body.filename, 'report.pdf');
      expect(clip.body.mime, 'application/pdf');
      expect(clip.body.size, 20480);
      expect(clip.body.text, isNull);
    });

    test('inline base64 of an image-shaped record is a thumbnail, not text',
        () {
      final clip = codec.decode(jsonEncode(hubRecord(
        type: 'file_small',
        payload: 'aGk=',
        filename: 'shot.png',
        mime: 'image/png',
        size: 2,
      ))).payload as BroadcastClipPayload;

      expect(clip.type, ClipType.fileSmall);
      expect(clip.body.thumbnailB64, 'aGk=');
      expect(clip.body.text, isNull);
      expect(clip.body.mime, 'image/png');

      final imageClip = codec.decode(jsonEncode(hubRecord(
        type: 'image',
        payload: 'aGk=',
      ))).payload as BroadcastClipPayload;
      expect(imageClip.body.thumbnailB64, 'aGk=');
      expect(imageClip.body.text, isNull);
    });

    test('a contract-shaped broadcast (no id field) is passed through untouched',
        () {
      final env = codec.decode(jsonEncode({
        'proto': 'v1',
        'type': 'BROADCAST_CLIP',
        'msg_id': 'srv-2',
        'ts': 1,
        'payload': {
          'type': 'text',
          'payload': {'text': 'contract'},
          'source_device': 'd',
          'source_app': 'terminal',
          'client_ts': 2,
          'server_ts': 3,
          'record_id': 'r',
        },
      }));
      final clip = env.payload as BroadcastClipPayload;
      expect(clip.recordId, 'r');
      expect(clip.sourceApp, 'terminal');
      expect(clip.body.text, 'contract');
    });

    // The receiver's local key is the hub's key, so a later PIN must be able
    // to send back exactly what arrived (addendum §4.5).
    test('broadcast_clip_keeps_dedup_hash', () {
      final fromRecord = codec
          .decode(jsonEncode(hubRecord(dedupHash: kContentKey)))
          .payload as BroadcastClipPayload;
      expect(fromRecord.dedupHash, kContentKey);

      final fromContract = codec.decode(jsonEncode({
        'proto': 'v1',
        'type': 'BROADCAST_CLIP',
        'msg_id': 'srv-2',
        'ts': 1,
        'payload': {
          'type': 'text',
          'payload': {'text': 'contract'},
          'source_device': 'd',
          'source_app': 'terminal',
          'client_ts': 2,
          'server_ts': 3,
          'record_id': 'r',
          'dedup_hash': kContentKey,
        },
      })).payload as BroadcastClipPayload;
      expect(fromContract.dedupHash, kContentKey);
    });

    // A clip that lands already pinned on the hub must land pinned here too
    // (addendum §4.5, E16) — the field used to be dropped for having no slot.
    test('broadcast_clip_keeps_pinned', () {
      final pinned = codec
          .decode(jsonEncode(hubRecord(pinned: true)))
          .payload as BroadcastClipPayload;
      expect(pinned.pinned, isTrue);

      final unpinned = codec
          .decode(jsonEncode(hubRecord()))
          .payload as BroadcastClipPayload;
      expect(unpinned.pinned, isFalse);

      // A record without the field at all still decodes, as unpinned.
      final absent = codec
          .decode(jsonEncode(hubRecord(pinned: null)))
          .payload as BroadcastClipPayload;
      expect(absent.pinned, isFalse);
    });
  });

  group('inbound ACK normalisation', () {
    test('push ACK accepted: code null stays null, server_ts kept', () {
      final ack = codec.decode(jsonEncode({
        'proto': 'v1',
        'type': 'ACK',
        'msg_id': 'srv-3',
        // Replies echo the REQUEST ts, never the hub clock (bridge.rs:200-209).
        'ts': 1699999000000,
        'payload': {
          'server_ts': 1700000001234,
          'record_id': 'rec-9',
          'accepted': true,
          'code': null,
        },
      })).payload as AckPayload;

      expect(ack.accepted, isTrue);
      expect(ack.code, isNull);
      expect(ack.serverTs, 1700000001234);
    });

    test('Rust Debug reject codes map onto contract §5.2 SCREAMING_SNAKE', () {
      // bridge.rs:207 `ack.code.map(|c| format!("{c:?}"))` → "QuotaExceeded".
      final ack = codec.decode(jsonEncode({
        'proto': 'v1',
        'type': 'ACK',
        'msg_id': 'srv-4',
        'ts': 1,
        'payload': {
          'server_ts': 0,
          'record_id': null,
          'accepted': false,
          'code': 'QuotaExceeded',
        },
      })).payload as AckPayload;
      // PushClipUseCase compares codes against contract literals (kDupPushCode
      // and the surfaced PushClipException.code), so the kernel stays correct.
      expect(ack.code, 'QUOTA_EXCEEDED');
    });

    test('PIN/DELETE ACK has no server_ts — decodes as 0, does not throw', () {
      final ok = codec.decode(jsonEncode({
        'proto': 'v1',
        'type': 'ACK',
        'msg_id': 'srv-5',
        'ts': 1699999000000,
        'payload': {'accepted': true},
      })).payload as AckPayload;
      expect(ok.accepted, isTrue);
      expect(ok.serverTs, 0);

      final missing = codec.decode(jsonEncode({
        'proto': 'v1',
        'type': 'ACK',
        'msg_id': 'srv-6',
        'ts': 1,
        'payload': {
          'accepted': false,
          'code': 'NOT_FOUND',
          'reason': 'no such record',
        },
      })).payload as AckPayload;
      expect(missing.accepted, isFalse);
      // Already contract-shaped: left alone.
      expect(missing.code, 'NOT_FOUND');
    });
  });

  group('inbound passthrough and guards', () {
    test('SYNC_BATCH keeps opaque snake_case records + cursor', () {
      final batch = codec.decode(jsonEncode({
        'proto': 'v1',
        'type': 'SYNC_BATCH',
        'msg_id': 'srv-7',
        'ts': 1,
        'payload': {
          'records': [
            {
              'id': 'r1',
              'server_ts': 10,
              'source_device': 'd1',
              'client_ts': 9,
              'type': 'web_url',
              'payload': 'https://a',
              'blob_storage_key': null,
              'dedup_hash': 'h',
              'pinned': false,
              'expires_at': 20,
            },
          ],
          'has_more': true,
          'next_cursor': 10,
        },
      })).payload as SyncBatchPayload;

      expect(batch.hasMore, isTrue);
      expect(batch.nextCursor, 10);
      // Records stay raw maps, so the hub-only fields survive.
      expect(batch.records.single['id'], 'r1');
      expect(batch.records.single['type'], 'web_url');
      expect(batch.records.single['expires_at'], 20);
    });

    test('PONG with empty payload decodes', () {
      final env = codec.decode(jsonEncode({
        'proto': 'v1',
        'type': 'PONG',
        'msg_id': 'srv-8',
        'ts': 1700000000000,
        'payload': <String, dynamic>{},
      }));
      expect(env.type, MessageType.pong);
      expect(env.payload, isA<PingPongPayload>());
    });

    test('ERROR (SCHEMA_INVALID for a type the gateway does not bridge)', () {
      final err = codec.decode(jsonEncode({
        'proto': 'v1',
        'type': 'ERROR',
        'msg_id': 'srv-9',
        'ts': 1,
        'payload': {
          'code': 'SCHEMA_INVALID',
          'reason': 'unknown type DOWNLOAD_FILE',
          'fatal': false,
        },
      })).payload as ErrorPayload;
      expect(err.code, 'SCHEMA_INVALID');
      expect(err.fatal, isFalse);
    });

    test('proto guard still fires (contract §1.2)', () {
      expect(
        () => codec.decode(jsonEncode({
          'proto': 'v2',
          'type': 'PONG',
          'msg_id': 'x',
          'ts': 1,
          'payload': {},
        })),
        throwsA(isA<ProtoMismatchException>()),
      );
    });

    test('malformed frames surface as decode errors, not crashes', () {
      expect(() => codec.decode('{not json'), throwsA(isA<FormatException>()));
      expect(
        () => codec.decode(jsonEncode({
          'proto': 'v1',
          'type': 'NOT_A_TYPE',
          'msg_id': 'x',
          'ts': 1,
          'payload': {},
        })),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
