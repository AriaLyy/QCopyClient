// Generates the Windows tray icon set (assets/icons/win/*.ico).
//
// tray_manager's Windows backend loads icons with LoadImage(LR_LOADFROMFILE)
// from a REAL FILE PATH — and LoadImage reads .ico/.bmp/.cur only, **NOT
// .png**: a PNG silently registers an INVISIBLE tray icon. The set is
// therefore encoded as .ico, shipped as bundled assets, and extracted to disk
// at runtime (WindowsTray._extractedPath). Single source of the artwork: run
// from apps/qcopy_app with `dart run tool/gen_tray_icons.dart`.
//
// 32×32 RGBA: a brand disc + a white "Q" drawn from primitives (ring + tail),
// plus per-state overlays (status dot / pause bars / rotating reconnect arc).
library;

import 'dart:io';
import 'dart:math';

import 'package:image/image.dart' as img;

const int _size = 32;
final img.Color _blue = img.ColorRgba8(47, 107, 255, 255);
final img.Color _white = img.ColorRgba8(255, 255, 255, 255);
final img.Color _gray = img.ColorRgba8(107, 114, 128, 255);
final img.Color _amber = img.ColorRgba8(245, 158, 11, 255);
final img.Color _green = img.ColorRgba8(34, 197, 94, 255);

void main() {
  final outDir = Directory('assets/icons/win');
  outDir.createSync(recursive: true);

  // Remove stale .png variants from earlier attempts (LoadImage can't read
  // them; shipping dead assets only confuses the next reader).
  for (final stale in outDir.listSync().whereType<File>()) {
    if (stale.path.endsWith('.png')) stale.deleteSync();
  }

  void write(String name, img.Image icon) {
    final bytes = img.IcoEncoder().encode(icon);
    File('${outDir.path}/$name').writeAsBytesSync(bytes, flush: true);
    stdout.writeln('wrote ${outDir.path}/$name (${bytes.length} B)');
  }

  write('tray_base.ico', _base());
  write('tray_online.ico', _withDot(_base(), _green));
  write('tray_offline.ico', _withQ(_filled(_gray)));
  write('tray_pairing.ico', _withQ(_filled(_amber)));
  write('tray_paused.ico', _paused());
  for (var frame = 0; frame < 6; frame++) {
    write('tray_reconnecting_$frame.ico', _reconnecting(frame));
  }
}

img.Image _filled(img.Color color) {
  final image = img.Image(width: _size, height: _size, numChannels: 4);
  _fillCircle(image, 16, 16, 14, color);
  return image;
}

img.Image _base() => _withQ(_filled(_blue));

/// White ring + tail — reads as the app's "Q" at tray sizes.
img.Image _withQ(img.Image image) {
  // Ring: 5 ≤ dist ≤ 7 from (15, 15).
  for (var y = 0; y < _size; y++) {
    for (var x = 0; x < _size; x++) {
      final dx = x - 15.0;
      final dy = y - 15.0;
      final d = sqrt(dx * dx + dy * dy);
      if (d >= 5 && d <= 7) {
        image.setPixelRgba(x, y, _white.r, _white.g, _white.b, _white.a);
      }
    }
  }
  // Tail: 2px diagonal from (18, 19) towards (23, 24).
  for (var t = 0; t <= 5; t++) {
    for (var w = 0; w < 2; w++) {
      final x = 17 + t + w;
      final y = 18 + t;
      if (x < _size && y < _size) {
        image.setPixelRgba(x, y, _white.r, _white.g, _white.b, _white.a);
      }
    }
  }
  return image;
}

img.Image _withDot(img.Image image, img.Color color) {
  _fillCircle(image, 25, 7, 4, color);
  return image;
}

img.Image _paused() {
  final image = _filled(_blue);
  for (var y = 9; y <= 23; y++) {
    for (var x = 10; x <= 12; x++) {
      image.setPixelRgba(x, y, _white.r, _white.g, _white.b, _white.a);
    }
    for (var x = 19; x <= 21; x++) {
      image.setPixelRgba(x, y, _white.r, _white.g, _white.b, _white.a);
    }
  }
  return image;
}

/// Rotating quarter arc (one frame per 60°) over the brand disc.
img.Image _reconnecting(int frame) {
  final image = _filled(_blue);
  final start = frame * (pi / 3);
  for (var y = 0; y < _size; y++) {
    for (var x = 0; x < _size; x++) {
      final dx = x - 16.0;
      final dy = y - 16.0;
      final d = sqrt(dx * dx + dy * dy);
      if (d < 9 || d > 13) continue;
      var angle = atan2(dy, dx);
      if (angle < 0) angle += 2 * pi;
      final phase = (angle - start) % (2 * pi);
      if (phase < pi / 2) {
        image.setPixelRgba(x, y, _white.r, _white.g, _white.b, _white.a);
      }
    }
  }
  return image;
}

void _fillCircle(img.Image image, int cx, int cy, int radius, img.Color color) {
  final r2 = radius * radius;
  for (var y = cy - radius; y <= cy + radius; y++) {
    for (var x = cx - radius; x <= cx + radius; x++) {
      if (x < 0 || y < 0 || x >= _size || y >= _size) continue;
      final dx = x - cx;
      final dy = y - cy;
      if (dx * dx + dy * dy <= r2) {
        image.setPixelRgba(x, y, color.r, color.g, color.b, color.a);
      }
    }
  }
}
