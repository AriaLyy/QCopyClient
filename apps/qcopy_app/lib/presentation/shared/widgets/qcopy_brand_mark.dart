/// The QCopy brand mark as an in-app glyph — the SAME geometry the app icons
/// are drawn from (`tool/qcopy_mark.dart`): two tilted cards (clipboard
/// history) with a knockout check (auto-fill landed), normalized to the
/// widget's square [size].
///
/// This replaced `Icons.content_paste` on the rail's brand tile: a clipboard
/// reads as a battery at small sizes, and the in-app brand must agree with the
/// Dock/tray icons, not drift from them. The [knockout] colour is the tile
/// behind the mark (the check and the gap between the cards show it through).
library;

import 'package:flutter/material.dart';

/// Paints the two-card + check mark inside a square of [size].
class QCopyBrandMark extends StatelessWidget {
  /// Constructs the mark.
  const QCopyBrandMark({
    super.key,
    this.size = 20,
    required this.color,
    required this.knockout,
  });

  /// Glyph side in logical pixels.
  final double size;

  /// The cards' colour (white on a brand tile).
  final Color color;

  /// What shows through the gap and the check — the tile's colour.
  final Color knockout;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      key: const Key('qcopy_brand_mark'),
      size: Size.square(size),
      painter: _BrandMarkPainter(color: color, knockout: knockout),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter({required this.color, required this.knockout});

  final Color color;
  final Color knockout;

  // Normalized from tool/qcopy_mark.dart's 1024-unit design space.
  static const double _tilt = -0.14;
  static const double _cardW = 330 / 1024, _cardH = 400 / 1024;
  static const double _cardR = 70 / 1024, _gap = 38 / 1024;
  static const double _backCx = 452 / 1024, _backCy = 438 / 1024;
  static const double _frontCx = 578 / 1024, _frontCy = 592 / 1024;
  static const double _checkWeight = 66 / 1024;
  static const List<(double, double)> _checkPoints = [
    (-92 / 1024, 4 / 1024),
    (-28 / 1024, 70 / 1024),
    (94 / 1024, -58 / 1024),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final cardPaint = Paint()..color = color;
    final knockoutPaint = Paint()..color = knockout;

    void card(double cx, double cy, double grow, Paint paint) {
      canvas.save();
      canvas.translate(cx * s, cy * s);
      canvas.rotate(_tilt);
      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: (_cardW + 2 * grow) * s,
        height: (_cardH + 2 * grow) * s,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular((_cardR + grow) * s)),
        paint,
      );
      canvas.restore();
    }

    card(_backCx, _backCy, 0, cardPaint);
    // The gap ring keeps the two cards readable as separate at glyph sizes.
    card(_frontCx, _frontCy, _gap, knockoutPaint);
    card(_frontCx, _frontCy, 0, cardPaint);

    // Knockout check, in the front card's tilted frame.
    canvas.save();
    canvas.translate(_frontCx * s, _frontCy * s);
    canvas.rotate(_tilt);
    final path = Path()
      ..moveTo(_checkPoints[0].$1 * s, _checkPoints[0].$2 * s);
    for (final p in _checkPoints.skip(1)) {
      path.lineTo(p.$1 * s, p.$2 * s);
    }
    canvas.drawPath(
      path,
      knockoutPaint
        ..style = PaintingStyle.stroke
        ..strokeWidth = _checkWeight * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BrandMarkPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.knockout != knockout;
}
