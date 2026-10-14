// macOS FFI pasteboard backend (D-F01, Darwin arm).
//
// Two layers, mirroring the Windows arm's test shape:
//  1. URL/TIFF translation — pure Dart, platform-independent, runs anywhere.
//  2. Live NSPasteboard roundtrip (writeText → changeCount/text) — only
//     meaningful on a macOS host, where `flutter test` can message the ObjC
//     runtime directly.
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:qcopy_app/platform/desktop/darwin_pasteboard_backend.dart';

void main() {
  group('DarwinPasteboardBackend URL/TIFF translation (pure Dart)', () {
    test('fileUrlToPath percent-decodes a file URL', () {
      expect(DarwinPasteboardBackend.fileUrlToPath('file:///tmp/a%20b.txt'),
          '/tmp/a b.txt');
    });

    test('fileUrlToPath keeps a bare path that a sender wrote unencoded', () {
      expect(DarwinPasteboardBackend.fileUrlToPath('/tmp/plain.txt'),
          '/tmp/plain.txt');
    });

    test('fileUrlToPath resolves the localhost form some senders write', () {
      expect(DarwinPasteboardBackend.fileUrlToPath('file://localhost/tmp/x.txt'),
          '/tmp/x.txt');
    });

    test('fileUrlToPath reports null for a URL that addresses another host',
        () {
      expect(DarwinPasteboardBackend.fileUrlToPath('file://nas/share.txt'),
          isNull);
    });

    test('fileUrlToPath tolerates a malformed escape instead of throwing', () {
      expect(DarwinPasteboardBackend.fileUrlToPath('file:///%zz'), '/%zz');
    });

    test('fileUrlToPath returns null for the empty string', () {
      expect(DarwinPasteboardBackend.fileUrlToPath(''), isNull);
    });

    test('tiffToPng re-encodes a TIFF payload to a decodable PNG', () {
      // 2x2 RGB, uncompressed — the shape NSPasteboard hands out for a copy
      // from Preview / screenshots after the decoder takes it.
      final image = img.Image(width: 2, height: 2);
      image.setPixelRgba(0, 0, 255, 0, 0, 255);
      image.setPixelRgba(1, 0, 0, 255, 0, 255);
      image.setPixelRgba(0, 1, 0, 0, 255, 255);
      image.setPixelRgba(1, 1, 255, 255, 255, 255);
      final tiff = Uint8List.fromList(img.encodeTiff(image));

      final png = DarwinPasteboardBackend.tiffToPng(tiff);

      expect(png, isNotNull);
      final decoded = img.decodePng(png!);
      expect(decoded, isNotNull);
      expect(decoded!.width, 2);
      expect(decoded.height, 2);
      expect(decoded.getPixel(0, 0).r, 255);
      expect(decoded.getPixel(1, 0).g, 255);
    });

    test('tiffToPng degrades to null instead of throwing on garbage', () {
      expect(
          DarwinPasteboardBackend.tiffToPng(Uint8List.fromList([0, 1, 2, 3])),
          isNull);
    });
  });

  group('DarwinPasteboardBackend live NSPasteboard roundtrip (macOS host only)',
      () {
    final backend = const DarwinPasteboardBackend();

    test('writeText then read back and bump changeCount', () {
      if (!Platform.isMacOS) {
        // Non-Darwin dev/CI hosts: libobjc symbols do not exist.
        return;
      }
      final before = backend.changeCount;
      const marker = 'qcopy-darwin-roundtrip-中文';

      backend.writeText(marker);

      expect(backend.changeCount, greaterThan(before),
          reason: 'NSPasteboard changeCount must advance after a write');
      expect(backend.text, marker);
    });

    test('a text-only clipboard carries no file reference', () {
      if (!Platform.isMacOS) return;
      backend.writeText('qcopy-darwin-text-only');

      expect(backend.filePath, isNull);
    });

    test('reads are repeatable — the pool drains nothing still referenced', () {
      if (!Platform.isMacOS) return;
      backend.writeText('qcopy-darwin-pool-check');

      final first = backend.text;
      for (var i = 0; i < 50; i++) {
        expect(backend.text, first);
        expect(backend.changeCount, greaterThan(0));
      }
    });
  });
}
