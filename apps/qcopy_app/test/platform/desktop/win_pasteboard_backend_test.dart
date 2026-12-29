// T-41: Win32 FFI pasteboard backend.
//
// Two layers are tested:
//  1. DIB→PNG re-encoding — pure Dart, platform-independent, runs anywhere.
//  2. Live Win32 roundtrip (writeText → changeCount/text) — only meaningful
//     on a Windows host, where `flutter test` can call user32 FFI directly.
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:qcopy_app/platform/desktop/win_pasteboard_backend.dart';

Uint8List _buildDib32bpp(int width, int height, List<int> bgra) {
  final header = ByteData(40);
  header.setUint32(0, 40, Endian.little); // biSize
  header.setInt32(4, width, Endian.little);
  header.setInt32(8, height, Endian.little); // positive = bottom-up
  header.setUint16(12, 1, Endian.little); // planes
  header.setUint16(14, 32, Endian.little); // bitCount
  header.setUint32(16, 0, Endian.little); // BI_RGB
  final rowSize = width * 4;
  final pixels = Uint8List(rowSize * height);
  // bottom-up: first stored row is the bottom scanline
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final src = (y * width + x) * 4;
      final dst = ((height - 1 - y) * rowSize) + x * 4;
      pixels.setRange(dst, dst + 4, bgra.sublist(src, src + 4));
    }
  }
  return Uint8List.fromList([...header.buffer.asUint8List(), ...pixels]);
}

void main() {
  group('PNG → CF_DIB encoding (writeImage arm, issue #202)', () {
    test('a decoded image encodes as a 40-byte-header 32bpp bottom-up DIB',
        () {
      final image = img.Image(width: 2, height: 2);
      image.setPixelRgba(0, 0, 255, 0, 0, 255); // red (top-left)
      image.setPixelRgba(1, 0, 0, 255, 0, 255); // green
      image.setPixelRgba(0, 1, 0, 0, 255, 255); // blue
      image.setPixelRgba(1, 1, 255, 255, 255, 255); // white

      final dib = WinPasteboardBackend.dibFromImage(image);

      expect(dib, isNotNull);
      expect(dib!.lengthInBytes, 40 + 2 * 2 * 4);
      final bd = ByteData.sublistView(dib);
      expect(bd.getUint32(0, Endian.little), 40); // biSize
      expect(bd.getInt32(4, Endian.little), 2); // biWidth
      expect(bd.getInt32(8, Endian.little), 2); // biHeight (bottom-up)
      expect(bd.getUint16(14, Endian.little), 32); // biBitCount
      // Bottom-up: the first stored row is the BOTTOM scanline, BGRA order.
      expect(dib.sublist(40, 44), [255, 0, 0, 255]); // blue → B,G,R,A
      expect(dib.sublist(44, 48), [255, 255, 255, 255]); // white
      expect(dib.sublist(48, 52), [0, 0, 255, 255]); // red
      expect(dib.sublist(52, 56), [0, 255, 0, 255]); // green
      // …and the dibToPng decoder accepts it back with pixels intact.
      final round = WinPasteboardBackend.dibToPng(dib);
      expect(round, isNotNull);
      final decoded = img.decodePng(round!)!;
      expect(decoded.getPixel(0, 0).r, 255); // red back at top-left
      expect(decoded.getPixel(1, 0).g, 255); // green
      expect(decoded.getPixel(0, 1).b, 255); // blue
    });

    test('zero-sized images are rejected', () {
      expect(
        WinPasteboardBackend.dibFromImage(img.Image(width: 0, height: 4)),
        isNull,
      );
    });
  });

  group('WinPasteboardBackend DIB re-encoding (pure Dart)', () {
    test('AC-T41-1: 32bpp BI_RGB DIB converts to a decodable PNG', () {
      // 2x2: red / green / blue / white
      final dib = _buildDib32bpp(2, 2, [
        0, 0, 255, 255, // red (B,G,R,A)
        0, 255, 0, 255, // green
        255, 0, 0, 255, // blue
        255, 255, 255, 255, // white
      ]);

      final png = WinPasteboardBackend.dibToPng(dib);

      expect(png, isNotNull);
      final decoded = img.decodePng(png!);
      expect(decoded, isNotNull);
      expect(decoded!.width, 2);
      expect(decoded.height, 2);
      // bottom-up DIB: the first logical row (red/green) restores at the top.
      expect(decoded.getPixel(0, 0).r.toInt(), 255); // red
      expect(decoded.getPixel(1, 0).g.toInt(), 255); // green
      expect(decoded.getPixel(0, 1).b.toInt(), 255); // blue
    });

    test('AC-T41-2: negative height (top-down) DIB converts with order kept',
        () {
      // Hand-built top-down 1x2: pixel data IS the visual order.
      final header = ByteData(40);
      header.setUint32(0, 40, Endian.little);
      header.setInt32(4, 1, Endian.little);
      header.setInt32(8, -2, Endian.little); // negative = top-down
      header.setUint16(12, 1, Endian.little);
      header.setUint16(14, 32, Endian.little);
      header.setUint32(16, 0, Endian.little);
      final dib = Uint8List.fromList([
        ...header.buffer.asUint8List(),
        10, 20, 30, 255, // row 0 → r=30
        40, 50, 60, 255, // row 1 → r=60
      ]);

      final png = WinPasteboardBackend.dibToPng(dib);

      final decoded = img.decodePng(png!)!;
      expect(decoded.getPixel(0, 0).r.toInt(), 30); // first row first
      expect(decoded.getPixel(0, 1).r.toInt(), 60);
    });

    test('AC-T41-3: unsupported DIBs return null (treated as no image)', () {
      expect(WinPasteboardBackend.dibToPng(Uint8List(10)), isNull);

      final truncated = _buildDib32bpp(2, 2, List.filled(16, 255));
      // claim 4x4 but provide 2x2 pixel data → pixel bounds check
      final bd = ByteData.sublistView(truncated);
      bd.setInt32(4, 4, Endian.little);
      bd.setInt32(8, 4, Endian.little);
      expect(WinPasteboardBackend.dibToPng(truncated), isNull);
    });
  });

  group('WinPasteboardBackend live Win32 roundtrip (Windows host only)', () {
    final backend = const WinPasteboardBackend();

    test('AC-T41-4: writeText then read back and bump changeCount',
        () async {
      if (!Platform.isWindows) {
        // Non-Windows dev/CI hosts: FFI bindings would fail to resolve.
        return;
      }
      final before = backend.changeCount;

      const marker = 'qcopy-t41-roundtrip-中文';
      backend.writeText(marker);

      expect(backend.changeCount, greaterThan(before),
          reason: 'sequence number must advance after a write');
      expect(backend.text, marker);
    });

    test('AC-T41-5: filePath/imageBytes on a text-only clipboard are null',
        () async {
      if (!Platform.isWindows) return;
      backend.writeText('qcopy-t41-negative');
      expect(backend.filePath, isNull);
      // Note: imageBytes is not asserted — the shared clipboard may
      // legitimately retain a PNG format from earlier user activity.
    });

    test('AC-#202: writeImage lands PNG+DIB; imageBytes reads it back',
        () {
      if (!Platform.isWindows) return;
      final image = img.Image(width: 2, height: 2);
      image.setPixelRgba(0, 0, 12, 34, 56, 255);
      image.setPixelRgba(1, 0, 200, 210, 220, 255);
      image.setPixelRgba(0, 1, 1, 2, 3, 255);
      image.setPixelRgba(1, 1, 254, 253, 252, 255);
      final png = Uint8List.fromList(img.encodePng(image));
      final before = backend.changeCount;

      expect(backend.writeImage(png), isTrue);
      expect(backend.changeCount, greaterThan(before),
          reason: 'sequence number must advance after an image write');

      final readBack = backend.imageBytes;
      expect(readBack, isNotNull);
      final round = img.decodePng(Uint8List.fromList(readBack!))!;
      expect(round.getPixel(0, 0).r, 12);
      expect(round.getPixel(1, 0).r, 200);
      expect(round.getPixel(0, 1).b, 3);
      expect(round.getPixel(1, 1).r, 254);
    });

    test('AC-#202: undecodable image bytes land nothing (false)', () {
      if (!Platform.isWindows) return;
      expect(backend.writeImage([1, 2, 3, 4]), isFalse);
    });

    test(
        'AC-#203: writeSnapshot restores text+image in ONE cycle '
        '(sequential writes would lose the first)', () {
      if (!Platform.isWindows) return;
      final image = img.Image(width: 2, height: 2);
      image.setPixelRgba(0, 0, 9, 8, 7, 255);
      image.setPixelRgba(1, 1, 7, 8, 9, 255);
      final png = Uint8List.fromList(img.encodePng(image));

      expect(
        backend.writeSnapshot(text: 'qcopy-202-snapshot', png: png),
        isTrue,
      );
      expect(backend.text, 'qcopy-202-snapshot');
      final readBack = backend.imageBytes;
      expect(readBack, isNotNull);
      expect(img.decodePng(Uint8List.fromList(readBack!))!.getPixel(0, 0).r, 9);

      // A text-only snapshot is the single-format special case.
      expect(backend.writeSnapshot(text: 'only-text'), isTrue);
      expect(backend.text, 'only-text');

      // Nothing to write lands nothing.
      expect(backend.writeSnapshot(), isFalse);
    });
  });
}
