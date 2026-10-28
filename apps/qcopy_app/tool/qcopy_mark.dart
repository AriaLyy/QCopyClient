/// The QCopy mark — ONE geometry source for every host icon.
///
/// Two tilted cards (clipboard history) with a knockout check (auto-fill
/// landed). Everything is painted from inside-tests in a 1024-unit design
/// space, so each canvas mode and each size from 16px to 1024px comes out of
/// the SAME numbers — a glyph that only survives as a resized bitmap drifts
/// between hosts, and the drift is invisible until it is in the Dock.
///
/// Why it replaced the clipboard (2026-10): a rounded rect with a tab on top IS
/// the battery silhouette, and the tab was the only part still legible at 16px.
/// Solid cards separated by a wide gap are what survive that reduction — a
/// hairline outline is 0.4px there, i.e. gone.
///
/// Used by: tool/gen_app_icon.dart (macOS tile, Windows ico, iOS + Android
/// full-bleed) and the two tray generators (monochrome template).
library;

import 'dart:math' as math;
import 'package:image/image.dart' as img;

/// Every constant in this file is expressed in this design space.
const int kDesignSize = 1024;

/// Brand blue, lit from above: the theme's #2563EB straddled by blue-500 →
/// blue-700 (the rail logo is a white mark on #2563EB, so the tile agrees).
final img.ColorRgba8 brandTop = img.ColorRgba8(0x3B, 0x82, 0xF6, 255);
final img.ColorRgba8 brandBottom = img.ColorRgba8(0x1D, 0x4E, 0xD8, 255);
final img.ColorRgba8 inkWhite = img.ColorRgba8(255, 255, 255, 255);
final img.ColorRgba8 inkBlack = img.ColorRgba8(0, 0, 0, 255);
final img.ColorRgba8 inkClear = img.ColorRgba8(0, 0, 0, 0);

/// Inside-test over canvas pixels.
typedef Inside = bool Function(int x, int y);

/// Paints [inside] with [at] — alpha 0 truly erases (a knockout, not a blend).
void paint(img.Image im, Inside inside, img.ColorRgba8 Function(int y) at) {
  for (var y = 0; y < im.height; y++) {
    for (var x = 0; x < im.width; x++) {
      if (inside(x, y)) {
        final c = at(y);
        im.setPixelRgba(x, y, c.r, c.g, c.b, c.a);
      }
    }
  }
}

/// Axis-aligned rounded box (x0,y0)-(x1,y1), corner [r].
Inside rrect(int x0, int y0, int x1, int y1, int r) => (x, y) {
      final cx = x.clamp(x0 + r, x1 - r);
      final cy = y.clamp(y0 + r, y1 - r);
      final dx = x - cx, dy = y - cy;
      return dx * dx + dy * dy <= r * r;
    };

/// Linear brand gradient over the tile band [span0]..[span1].
img.ColorRgba8 Function(int y) gradient(int span0, int span1) => (int y) {
      final t = ((y - span0) / (span1 - span0)).clamp(0.0, 1.0);
      // image's Color channels are `num`, not `int`.
      int mix(num a, num b) => (a + ((b - a) * t)).round();
      return img.ColorRgba8(
        mix(brandTop.r, brandBottom.r),
        mix(brandTop.g, brandBottom.g),
        mix(brandTop.b, brandBottom.b),
        255,
      );
    };

// ---------------------------------------------------------------------------
// The mark
// ---------------------------------------------------------------------------

/// ≈ -8°: a stack of cards, not a fan of random ones. Both cards share the
/// angle so their edges stay parallel at every size.
const double _tilt = -0.14;
const double _cardW = 330, _cardH = 400, _cardR = 70;
const double _backCx = 452, _backCy = 438;
const double _frontCx = 578, _frontCy = 592;

/// Tile-gap between the two cards, and the check's stroke weight. Both are
/// sized for the 16px end of the range, not the 1024 one.
const double _gap = 38, _checkWeight = 66;

/// The check, in the front card's own (pre-rotation) frame.
const List<(double, double)> _checkPoints = [(-92, 4), (-28, 70), (94, -58)];

/// The mark's bounding-box centre in design units — the anchor every canvas
/// mode scales around, so the glyph lands centred whatever surface it is
/// drawn into. It sits at the same coordinate on both axes.
const double _markCentre = 515;

/// Point (x, y) in the local frame of a shape centred on (cx, cy), turned by
/// [angle] — the single transform every tilted shape shares.
(double, double) _local(double cx, double cy, double angle, int x, int y) {
  final dx = x - cx, dy = y - cy;
  final c = math.cos(-angle), s = math.sin(-angle);
  return (dx * c - dy * s, dx * s + dy * c);
}

/// Rounded box [w]×[h] (corner [r]) centred on (cx, cy), tilted by [angle],
/// grown by [grow].
Inside tiltedCard({
  required double cx,
  required double cy,
  required double w,
  required double h,
  required double r,
  required double angle,
  double grow = 0,
}) {
  final hw = w / 2 + grow, hh = h / 2 + grow;
  final rr = math.min(r + grow, math.min(hw, hh));
  return (x, y) {
    final (lx, ly) = _local(cx, cy, angle, x, y);
    final ax = lx.abs(), ay = ly.abs();
    if (ax > hw || ay > hh) return false;
    // The straight band along either axis is always inside; only the corner
    // quadrants are cut by the radius.
    if (ax <= hw - rr || ay <= hh - rr) return true;
    final dx = ax - (hw - rr), dy = ay - (hh - rr);
    return dx * dx + dy * dy <= rr * rr;
  };
}

/// Polyline stroke (round caps/joins) of full width [thickness]. [points] live
/// in the same tilted local frame as the card they are knocked out of, i.e.
/// relative to (cx, cy) before the rotation.
Inside tiltedStroke({
  required double cx,
  required double cy,
  required double angle,
  required List<(double, double)> points,
  required double thickness,
}) {
  final radius = thickness / 2;
  return (x, y) {
    final (lx, ly) = _local(cx, cy, angle, x, y);
    for (var i = 0; i < points.length - 1; i++) {
      final (ax, ay) = points[i];
      final (bx, by) = points[i + 1];
      final vx = bx - ax, vy = by - ay;
      final len2 = vx * vx + vy * vy;
      final t = len2 == 0
          ? 0.0
          : (((lx - ax) * vx + (ly - ay) * vy) / len2).clamp(0.0, 1.0);
      final dx = lx - (ax + vx * t), dy = ly - (ay + vy * t);
      if (dx * dx + dy * dy <= radius * radius) return true;
    }
    return false;
  };
}

/// Uniform scale of one design-space number about the mark's own centre.
double _u(double v, double k) => (v - _markCentre) * k + _markCentre;
double _s(double v, double k) => v * k;

/// Draws the mark onto [im]: [card] is the paper, [behind] what shows through
/// the gap and the check (the tile gradient on a colour master, transparent on
/// a template master). [k] scales the glyph about its own centre, [dx]/[dy]
/// shift it — the tray masters slide up-left so the status dot keeps a corner.
///
/// [k] scales the glyph about its own centre, [dx]/[dy] shift it — the tray
/// masters slide up-left so the status dot keeps a corner.
void paintMark(
  img.Image im, {
  required img.ColorRgba8 Function(int y) card,
  required img.ColorRgba8 Function(int y) behind,
  double k = 1,
  double dx = 0,
  double dy = 0,
}) {
  double cx(double v) => _u(v, k) + dx;
  double cy(double v) => _u(v, k) + dy;
  final back = tiltedCard(
    cx: cx(_backCx),
    cy: cy(_backCy),
    w: _s(_cardW, k),
    h: _s(_cardH, k),
    r: _s(_cardR, k),
    angle: _tilt,
  );
  final front = tiltedCard(
    cx: cx(_frontCx),
    cy: cy(_frontCy),
    w: _s(_cardW, k),
    h: _s(_cardH, k),
    r: _s(_cardR, k),
    angle: _tilt,
  );
  final ring = tiltedCard(
    cx: cx(_frontCx),
    cy: cy(_frontCy),
    w: _s(_cardW, k),
    h: _s(_cardH, k),
    r: _s(_cardR, k),
    angle: _tilt,
    grow: _s(_gap, k),
  );
  final check = tiltedStroke(
    cx: cx(_frontCx),
    cy: cy(_frontCy),
    angle: _tilt,
    points: [
      for (final p in _checkPoints) (_s(p.$1, k), _s(p.$2, k)),
    ],
    thickness: _s(_checkWeight, k),
  );

  paint(im, back, card);
  // The ring is repainted with what is BEHIND the cards, so the two never
  // merge into one blob at small sizes.
  paint(im, ring, behind);
  paint(im, front, card);
  paint(im, check, behind);
}

/// The bare mark on a transparent canvas — for hosts that composite it onto
/// their own shape (the Windows tray paints it white on a brand disc).
img.Image renderMark({
  required img.ColorRgba8 color,
  double k = 1,
  double dx = 0,
  double dy = 0,
}) {
  final im = _canvas();
  paintMark(im,
      card: (_) => color, behind: (_) => inkClear, k: k, dx: dx, dy: dy);
  return im;
}

// ---------------------------------------------------------------------------
// Canvas modes
// ---------------------------------------------------------------------------

img.Image _canvas() =>
    img.Image(width: kDesignSize, height: kDesignSize, numChannels: 4);

/// macOS Dock / Windows exe: the squircle tile with its transparent margin —
/// 824px tile on a 1024 canvas, r≈185, exactly the proportions macOS ships.
img.Image renderTileMaster() {
  final im = _canvas();
  paint(im, rrect(100, 100, 924, 924, 185), gradient(100, 924));
  paintMark(im, card: (_) => inkWhite, behind: gradient(100, 924));
  return im;
}

/// iOS / Android: the system masks the square itself, so the artwork must be
/// opaque and full-bleed (a transparent corner renders as black on iOS). The
/// glyph steps back to 84% so nothing critical sits under the mask.
img.Image renderFullBleedMaster() {
  final im = _canvas();
  paint(im, (x, y) => true, gradient(0, 1024));
  paintMark(im, card: (_) => inkWhite, behind: gradient(0, 1024), k: 0.84);
  return im;
}

/// Menu-bar / tray template: solid black on transparent, filling the canvas the
/// way the old glyph did (macOS tints template images itself). It sits up-left
/// so the status dot the tray generators add keeps the bottom-right corner.
img.Image renderMonoMaster() =>
    renderMark(color: inkBlack, k: 1.15, dx: -105, dy: -95);

/// Resizes a master with the same filter every host output uses.
img.Image resize(img.Image master, int px) => px == master.width
    ? master
    : img.copyResize(master,
        width: px, height: px, interpolation: img.Interpolation.cubic);
