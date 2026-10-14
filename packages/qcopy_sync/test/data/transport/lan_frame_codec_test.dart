// Shared LAN gateway frame codec tests (hub `gateway/src/frame.rs` parity).
//
// Wire format: [4-byte BIG-ENDIAN payload length][payload]. The length counts
// the payload only — the 4-byte header is excluded (frame.rs:73).
// MAX_FRAME_BYTES = 4 MiB; len == 0 is an error; len > cap is rejected before
// the payload is buffered.
import 'dart:convert';
import 'dart:typed_data';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('encodeLanFrame', () {
    test('prefixes the payload length big-endian, header excluded', () {
      final frame = encodeLanFrame(utf8.encode('hello'));
      expect(frame, hasLength(4 + 5));
      expect(frame.sublist(0, 4), [0, 0, 0, 5]);
      expect(utf8.decode(frame.sublist(4)), 'hello');
    });

    test('encodes a length above 0xFF correctly (big-endian order)', () {
      final payload = List<int>.filled(0x010203, 0x41);
      final frame = encodeLanFrame(payload);
      expect(frame.sublist(0, 4), [0x00, 0x1, 0x2, 0x3]);
    });

    test('empty payload is rejected — zero-length frames are not on the wire',
        () {
      expect(() => encodeLanFrame(<int>[]),
          throwsA(isA<LanFrameException>()));
    });

    test('payload exactly at the cap is accepted', () {
      final payload = Uint8List(kLanMaxFrameBytes);
      expect(() => encodeLanFrame(payload), returnsNormally);
    });

    test('payload one byte over the cap is rejected', () {
      final payload = Uint8List(kLanMaxFrameBytes + 1);
      expect(
        () => encodeLanFrame(payload),
        throwsA(isA<LanFrameException>().having(
            (e) => e.message, 'message', contains('frame too large'))),
      );
    });

    test('custom maxBytes cap is honoured (sealed-plaintext budget)', () {
      expect(
        () => encodeLanFrame(List<int>.filled(100, 7), maxBytes: 64),
        throwsA(isA<LanFrameException>()),
      );
    });
  });

  group('LanFrameDecoder', () {
    late LanFrameDecoder decoder;

    setUp(() => decoder = LanFrameDecoder());

    test('roundtrips a single frame', () {
      decoder.add(encodeLanFrame(utf8.encode('{"a":1}')));
      final frames = decoder.takeFrames();
      expect(frames, hasLength(1));
      expect(jsonDecode(utf8.decode(frames.single)), {'a': 1});
    });

    test('reassembles a frame split across socket chunks', () {
      final frame = encodeLanFrame(utf8.encode('split-across-writes'));
      decoder.add(frame.sublist(0, 2)); // partial header
      expect(decoder.takeFrames(), isEmpty);
      decoder.add(frame.sublist(2, 7)); // rest of header + part of body
      expect(decoder.takeFrames(), isEmpty);
      decoder.add(frame.sublist(7));
      final frames = decoder.takeFrames();
      expect(frames, hasLength(1));
      expect(utf8.decode(frames.single), 'split-across-writes');
    });

    test('splits several frames coalesced into one chunk, in order', () {
      final bytes = Uint8List.fromList([
        ...encodeLanFrame(utf8.encode('one')),
        ...encodeLanFrame(utf8.encode('two-two')),
        ...encodeLanFrame(utf8.encode('three')),
      ]);

      decoder.add(bytes);
      final frames = decoder.takeFrames();
      expect(frames.map((f) => utf8.decode(f)), ['one', 'two-two', 'three']);
      expect(decoder.takeFrames(), isEmpty);
    });

    test('takeFrames is idempotent — drained bytes are not re-delivered', () {
      decoder.add(encodeLanFrame(utf8.encode('x')));
      expect(decoder.takeFrames(), hasLength(1));
      expect(decoder.takeFrames(), isEmpty);
    });

    test('zero-length payload announces a hard framing error', () {
      decoder.add([0, 0, 0, 0]);
      expect(
        () => decoder.takeFrames(),
        throwsA(isA<LanFrameException>().having(
            (e) => e.message, 'message', contains('empty frame'))),
      );
    });

    test('oversized announced length is rejected before buffering', () {
      decoder.add([0xFF, 0xFF, 0xFF, 0xFF]);
      expect(
        () => decoder.takeFrames(),
        throwsA(isA<LanFrameException>()
            .having((e) => e.length, 'length', 4294967295)),
      );
    });

    test('an announced length above the cap rejects even with no body', () {
      decoder.add([
        ..._be(kLanMaxFrameBytes + 1),
        ...utf8.encode('trailing'),
      ]);
      expect(() => decoder.takeFrames(), throwsA(isA<LanFrameException>()));
    });

    test('pending bytes stay buffered after an error is raised', () {
      // The hub tears the socket down on any framing error; the decoder must
      // not silently consume the offending header.
      decoder.add([0, 0, 0, 0]);
      expect(() => decoder.takeFrames(), throwsA(isA<LanFrameException>()));
      expect(() => decoder.takeFrames(), throwsA(isA<LanFrameException>()));
    });

    test('decoder instances are independent', () {
      final other = LanFrameDecoder();
      decoder.add(encodeLanFrame(utf8.encode('mine')));
      expect(other.takeFrames(), isEmpty);
      expect(decoder.takeFrames(), hasLength(1));
    });
  });
}

List<int> _be(int length) => [
      (length >> 24) & 0xff,
      (length >> 16) & 0xff,
      (length >> 8) & 0xff,
      length & 0xff,
    ];
