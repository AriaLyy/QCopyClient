// One-off generator for the QCopy app icons (run from apps/qcopy_app).
//
// Writes:
//   macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_{16..1024}.png
//   windows/runner/resources/app_icon.ico
//
// Design: macOS-style rounded tile with a diagonal brand gradient
// (QCopy indigo) and the white two-sheet "copy" glyph — the same mark the
// tray template icons use.
import 'dart:io';
import 'dart:math' as math;
import 'package:image/image.dart' as img;

const _size = 1024;

// QCopy brand: brandDark (lighter) → brandLight (deeper), from ui tokens.
final _top = _rgb(0x81, 0x8C, 0xF8);
final _bottom = _rgb(0x4F, 0x46, 0xE5);

img.ColorRgba8 _rgb(int r, int g, int b) => img.ColorRgba8(r, g, b, 255);

typedef _Inside = bool Function(int x, int y);

/// Direct pixel painter — alpha 0 erases, gradient repaints seamlessly.
void _paint(img.Image im, _Inside inside, img.ColorRgba8 Function(int y) color) {
  for (var y = 0; y < im.height; y++) {
    for (var x = 0; x < im.width; x++) {
      if (inside(x, y)) {
        final c = color(y);
        im.setPixelRgba(x, y, c.r, c.g, c.b, c.a);
      }
    }
  }
}

/// Inside a rounded rect (x0,y0)-(x1,y1) with corner radius [r].
_Inside _rrect(int x0, int y0, int x1, int y1, int r) => (x, y) {
      final cx = x.clamp(x0 + r, x1 - r);
      final cy = y.clamp(y0 + r, y1 - r);
      final dx = x - cx, dy = y - cy;
      return dx * dx + dy * dy <= r * r;
    };

/// Stroke of a rounded rect: outer minus the inset core.
_Inside _sheetStroke(int x0, int y0, int x1, int y1, int r, int t) {
  final outer = _rrect(x0, y0, x1, y1, r);
  final inner = _rrect(x0 + t, y0 + t, x1 - t, y1 - t, math.max(r - t, 1));
  return (x, y) => outer(x, y) && !inner(x, y);
}

img.ColorRgba8 _gradient(int y) {
  final tileTop = 100, tileBottom = _size - 100;
  final t = ((y - tileTop) / (tileBottom - tileTop)).clamp(0.0, 1.0);
  return img.ColorRgba8(
    (_top.r + ((_bottom.r - _top.r) * t)).round(),
    (_top.g + ((_bottom.g - _top.g) * t)).round(),
    (_top.b + ((_bottom.b - _top.b) * t)).round(),
    255,
  );
}

img.Image _master() {
  final im = img.Image(width: _size, height: _size, numChannels: 4);

  // Tile: macOS squircle proportions — 824px tile on 1024 canvas, r≈185.
  final tile = _rrect(100, 100, 924, 924, 185);
  _paint(im, tile, _gradient);

  // Two-sheet glyph, white. Front lower-left, back upper-right.
  final white = img.ColorRgba8(255, 255, 255, 255);
  const t = 52, r = 110;
  _paint(im, _sheetStroke(327, 163, 847, 683, r, t), (_) => white);

  // Gap: repaint the front sheet's footprint (grown) with the gradient so
  // the back sheet reads as interrupted, then draw the front stroke.
  _paint(im, _rrect(147, 283, 727, 863, 120), _gradient);
  _paint(im, _sheetStroke(177, 313, 697, 833, r, t), (_) => white);

  return im;
}

void main() {
  final master = _master();

  final iconset =
      Directory('macos/Runner/Assets.xcassets/AppIcon.appiconset');
  for (final s in [1024, 512, 256, 128, 64, 32, 16]) {
    final resized = s == _size
        ? master
        : img.copyResize(master, width: s, height: s,
            interpolation: img.Interpolation.cubic);
    File('${iconset.path}/app_icon_$s.png')
        .writeAsBytesSync(img.encodePng(resized));
  }

  File('windows/runner/resources/app_icon.ico')
      .writeAsBytesSync(img.encodeIco(img.copyResize(master, width: 256,
          height: 256, interpolation: img.Interpolation.cubic)));

  stdout.writeln('wrote app icons (macos png set + windows ico)');
}
