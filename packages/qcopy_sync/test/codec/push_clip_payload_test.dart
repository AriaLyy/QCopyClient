// AC-T02-2: PUSH_CLIP four payload variants (text/image/file_small/file_large)
// must align with contract §2.4 field rules.
//
// Contract source: 协议契约 v1 §2.4 PUSH_CLIP payload 详细.
//   - text:           only `text`
//   - image:          thumbnail_b64 (<=64KB) + full_storage_key + width + height
//   - file_small(<=512KB): filename + mime + size + data_b64
//   - file_large(>512KB):  filename + mime + size + storage_key
import 'package:test/test.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  late JsonMessageCodec codec;

  setUp(() {
    codec = JsonMessageCodec();
  });

  PushClipPayload _envelope(PushClipPayload p) => p;

  group('AC-T02-2 PUSH_CLIP four variants (contract §2.4)', () {
    test('text variant carries only `text` body field', () {
      final env = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pushClip,
        msgId: '11111111-1111-4111-8111-111111111111',
        ts: 1690000000000,
        payload: _envelope(PushClipPayload(
          type: ClipType.text,
          body: ClipBody(text: 'hello world'),
          sourceDevice: 'dev-01',
          sourceApp: 'com.qcopy.desktop',
          clientTs: 1690000000001,
        )),
      );

      final decoded = codec.decode(codec.encode(env));
      final p = decoded.payload as PushClipPayload;

      expect(p.type, ClipType.text);
      expect(p.body.text, 'hello world');
      // text variant must NOT carry file fields.
      expect(p.body.dataB64, isNull);
      expect(p.body.storageKey, isNull);
      expect(p.body.filename, isNull);
    });

    test('image variant carries thumbnail + full_storage_key + dimensions', () {
      final env = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pushClip,
        msgId: '11111111-1111-4111-8111-111111111112',
        ts: 1690000000000,
        payload: PushClipPayload(
          type: ClipType.image,
          body: ClipBody(
            thumbnailB64: 'dGh1bWI=',
            fullStorageKey: 'k'.padRight(64, 'k'),
            width: 1920,
            height: 1080,
          ),
          sourceDevice: 'dev-01',
          sourceApp: 'com.qcopy.desktop',
          clientTs: 1690000000002,
        ),
      );

      final decoded = codec.decode(codec.encode(env));
      final p = decoded.payload as PushClipPayload;

      expect(p.type, ClipType.image);
      expect(p.body.thumbnailB64, 'dGh1bWI=');
      expect(p.body.fullStorageKey, 'k'.padRight(64, 'k'));
      expect(p.body.width, 1920);
      expect(p.body.height, 1080);
    });

    test('file_small variant carries data_b64 (inline)', () {
      final env = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pushClip,
        msgId: '11111111-1111-4111-8111-111111111113',
        ts: 1690000000000,
        payload: PushClipPayload(
          type: ClipType.fileSmall,
          body: ClipBody(
            filename: 'report.pdf',
            mime: 'application/pdf',
            size: 524288,
            dataB64: 'ZGF0YQ==',
          ),
          sourceDevice: 'dev-01',
          sourceApp: 'com.qcopy.desktop',
          clientTs: 1690000000003,
        ),
      );

      final decoded = codec.decode(codec.encode(env));
      final p = decoded.payload as PushClipPayload;

      expect(p.type, ClipType.fileSmall);
      // Contract §2.4: file_small carries data_b64 (inline, <=512KB raw).
      expect(p.body.dataB64, 'ZGF0YQ==');
      expect(p.body.filename, 'report.pdf');
      expect(p.body.mime, 'application/pdf');
      expect(p.body.size, 524288);
      // file_small must NOT carry storage_key (that is the file_large path).
      expect(p.body.storageKey, isNull);
    });

    test('file_large variant carries storage_key (out-of-band upload)', () {
      final env = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pushClip,
        msgId: '11111111-1111-4111-8111-111111111114',
        ts: 1690000000000,
        payload: PushClipPayload(
          type: ClipType.fileLarge,
          body: ClipBody(
            filename: 'big.mov',
            mime: 'video/quicktime',
            size: 10485760,
            storageKey: 'm'.padRight(64, 'm'),
          ),
          sourceDevice: 'dev-01',
          sourceApp: 'com.qcopy.desktop',
          clientTs: 1690000000004,
        ),
      );

      final decoded = codec.decode(codec.encode(env));
      final p = decoded.payload as PushClipPayload;

      expect(p.type, ClipType.fileLarge);
      // Contract §2.4: file_large carries storage_key (terminal uploads first).
      expect(p.body.storageKey, 'm'.padRight(64, 'm'));
      expect(p.body.filename, 'big.mov');
      expect(p.body.mime, 'video/quicktime');
      expect(p.body.size, 10485760);
      // file_large must NOT inline data_b64.
      expect(p.body.dataB64, isNull);
    });

    test('dedup_hash is optional and omitted when absent', () {
      final env = MessageEnvelope(
        proto: 'v1',
        type: MessageType.pushClip,
        msgId: '11111111-1111-4111-8111-111111111115',
        ts: 1690000000000,
        payload: PushClipPayload(
          type: ClipType.text,
          body: ClipBody(text: 'no dedup'),
          sourceDevice: 'dev-01',
          sourceApp: 'com.qcopy.desktop',
          clientTs: 1690000000005,
        ),
      );

      final encoded = codec.encode(env);
      // Optional dedup_hash absent => must not appear in wire JSON.
      expect(encoded.contains('dedup_hash'), isFalse);

      final decoded = codec.decode(encoded);
      final p = decoded.payload as PushClipPayload;
      expect(p.dedupHash, isNull);
    });

    test('ClipType wireNames align with contract §2.4', () {
      const expected = ['text', 'image', 'file_small', 'file_large'];
      expect(ClipType.values.map((e) => e.wireName).toList(), expected);
    });
  });
}
