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
  });
}
