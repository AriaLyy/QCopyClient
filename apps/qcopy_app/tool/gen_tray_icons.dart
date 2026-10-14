// One-off generator for the macOS tray template icons (run from apps/qcopy_app).
import 'dart:io';
import 'dart:math' as math;
import 'package:image/image.dart' as img;

final _black = img.ColorRgba8(0, 0, 0, 255);
final _clear = img.ColorRgba8(0, 0, 0, 0);
const _size = 36;

typedef _Inside = bool Function(int x, int y);

/// Direct pixel painter — no blending, so alpha 0 truly erases.
void _paint(img.Image im, _Inside inside, img.ColorRgba8 color) {
  for (var y = 0; y < im.height; y++) {
    for (var x = 0; x < im.width; x++) {
      if (inside(x, y)) im.setPixelRgba(x, y, color.r, color.g, color.b, color.a);
    }
  }
}

_Inside _bar(int x1, int y1, int x2, int y2) =>
    (x, y) => x >= x1 && x <= x2 && y >= y1 && y <= y2;

_Inside _disc(int cx, int cy, int r) =>
    (x, y) => (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r;

_Inside _ring(int cx, int cy, int rOuter, int rInner) =>
    (x, y) => _disc(cx, cy, rOuter)(x, y) && !_disc(cx, cy, rInner)(x, y);

_Inside _any(Iterable<_Inside> parts) {
  final list = List<_Inside>.of(parts);
  return (x, y) => list.any((p) => p(x, y));
}

_Inside _all(Iterable<_Inside> parts) {
  final list = List<_Inside>.of(parts);
  return (x, y) => list.every((p) => p(x, y));
}

_Inside _not(_Inside p) => (x, y) => !p(x, y);

/// Stroke-only sheet: four 3px bars over a (x1,y1)-(x2,y2) box.
_Inside _sheet(int x1, int y1, int x2, int y2, [int t = 3]) => _any([
      _bar(x1, y1, x2, y1 + t - 1),
      _bar(x1, y2 - t + 1, x2, y2),
      _bar(x1, y1, x1 + t - 1, y2),
      _bar(x2 - t + 1, y1, x2, y2),
    ]);

void main() {
  final out = Directory('assets/icons');
  out.createSync(recursive: true);

  void write(String name, img.Image icon) {
    File('${out.path}/$name').writeAsBytesSync(img.encodePng(icon));
  }

  write('app_icon_template.png', _base());
  write('tray_online.png', _withMarker(_disc(28, 28, 6)));
  write('tray_offline.png', _withMarker(_ring(28, 28, 7, 4)));
  write('tray_paused.png', _withMarker(_bar(24, 24, 32, 32)));
  write('tray_pairing.png',
      _withMarker(_any([_bar(26, 21, 30, 29), _disc(28, 33, 2)])));
  for (var i = 0; i < 6; i++) {
    write('tray_reconnecting_$i.png', _withMarker(_spinner(i)));
  }
  stdout.writeln('wrote 10 icons to ${out.path}');
}

// Two overlapping sheets — the "copy" glyph. The front sheet carves a 1px gap
// out of the back one so the two read as separate at menu-bar size.
img.Image _base() {
  // RGBA explicitly: the default Image is RGB, where every pixel is opaque —
  // a template icon must carry alpha.
  final im = img.Image(width: _size, height: _size, numChannels: 4);
  _paint(im, _sheet(12, 2, 33, 23), _black);
  _paint(im, _bar(2, 9, 25, 34), _clear);
  _paint(im, _sheet(3, 10, 24, 31), _black);
  return im;
}

/// Base glyph + a status marker at the bottom-right, separated by a halo.
img.Image _withMarker(_Inside marker) {
  final im = _base();
  _paint(im, _disc(28, 28, 10), _clear);
  _paint(im, marker, _black);
  return im;
}

// Six-frame spinner: a lead dot with a fading tail sweeping clockwise.
_Inside _spinner(int frame) {
  final dots = <_Inside>[];
  for (var k = 0; k < 3; k++) {
    final angle = (frame * 60 + k * 90) * math.pi / 180.0;
    final cx = 28 + (7 * math.cos(angle)).round();
    final cy = 28 + (7 * math.sin(angle)).round();
    dots.add(_disc(cx, cy, k == 0 ? 3 : 2));
  }
  return _any(dots);
}
