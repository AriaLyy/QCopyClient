// One-off generator for the macOS tray template icons (run from apps/qcopy_app).
//
// The glyph itself comes from tool/qcopy_mark.dart — the SAME geometry the app
// icons are drawn from, so the menu bar and the Dock can never drift apart.
// Only the status markers are local to this file.
import 'dart:io';
import 'dart:math' as math;
import 'package:image/image.dart' as img;

import 'qcopy_mark.dart';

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

/// Rendered once: the 1024-unit master costs a full pixel sweep.
final img.Image _monoMaster = renderMonoMaster();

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

// The shared mark, up-left in its cell so the bottom-right stays free for the
// status dot.
img.Image _base() => resize(_monoMaster, _size);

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
