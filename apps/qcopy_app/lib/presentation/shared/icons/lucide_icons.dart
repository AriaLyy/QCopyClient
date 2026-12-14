// Lucide icon system — the design contract's iconography
// (docs/design/previews/qcopy-glass-B-final.html). The table is GENERATED
// from the design source (lucide_table.dart); this file adds the parser and
// the widget. Stroke geometry: viewBox 24, stroke-width 1.75, round caps.
library;

import 'dart:ui' as ui show Path;

import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';

import 'lucide_table.dart';

/// One drawable element parsed from a Lucide icon's SVG snippet.
sealed class LucideShape {
  LucideShape({required this.strokeWidth, required this.fill});

  /// Per-element stroke-width override (design uses 1.75 unless stated).
  final double strokeWidth;

  /// Whether the element renders filled (Lucide dots inside counters).
  final bool fill;
}

class LucideCircle extends LucideShape {
  LucideCircle(this.cx, this.cy, this.r, {required super.strokeWidth, required super.fill});
  final double cx, cy, r;
}

class LucideRect extends LucideShape {
  LucideRect(this.x, this.y, this.width, this.height, this.rx, {required super.strokeWidth, required super.fill});
  final double x, y, width, height, rx;
}

class LucidePath extends LucideShape {
  LucidePath(this.data, {required super.strokeWidth, required super.fill});
  final String data;
}

class LucideLine extends LucideShape {
  LucideLine(this.x1, this.y1, this.x2, this.y2, {required super.strokeWidth, required super.fill});
  final double x1, y1, x2, y2;
}

double _num(Map<String, String> attrs, String name, [double fallback = 0]) =>
    double.tryParse(attrs[name] ?? '') ?? fallback;

final RegExp _element = RegExp(r'<(circle|rect|path|line)([^>]*)>');
final RegExp _attr = RegExp(r'([a-zA-Z-]+)="([^"]*)"');

Map<String, String> _attrs(String inner) {
  final out = <String, String>{};
  for (final m in _attr.allMatches(inner)) {
    out[m.group(1)!.toLowerCase()] = m.group(2)!;
  }
  return out;
}

/// Parses one design-table entry into drawable shapes.
List<LucideShape> parseLucide(String svg) {
  final shapes = <LucideShape>[];
  for (final m in _element.allMatches(svg)) {
    final tag = m.group(1)!;
    final attrs = _attrs(m.group(2)!);
    final fill = attrs.containsKey('fill');
    final sw = double.tryParse(attrs['stroke-width'] ?? '') ?? 1.75;
    switch (tag) {
      case 'circle':
        shapes.add(LucideCircle(_num(attrs, 'cx'), _num(attrs, 'cy'), _num(attrs, 'r'),
            strokeWidth: sw, fill: fill));
      case 'rect':
        shapes.add(LucideRect(_num(attrs, 'x'), _num(attrs, 'y'), _num(attrs, 'width'),
            _num(attrs, 'height'), double.tryParse(attrs['rx'] ?? '') ?? 0,
            strokeWidth: sw, fill: fill));
      case 'path':
        shapes.add(LucidePath(attrs['d'] ?? '', strokeWidth: sw, fill: fill));
      case 'line':
        shapes.add(LucideLine(_num(attrs, 'x1'), _num(attrs, 'y1'), _num(attrs, 'x2'),
            _num(attrs, 'y2'), strokeWidth: sw, fill: fill));
    }
  }
  return shapes;
}

/// The design icon registry: name → parsed shapes.
abstract final class LucideIcons {
  static final Map<String, List<LucideShape>> table = {
    for (final entry in kLucideSvg.entries) entry.key: parseLucide(entry.value),
  };

  static List<LucideShape> shapes(String name) {
    final shapes = table[name];
    if (shapes == null) {
      throw ArgumentError.value(
          name, 'name', 'unknown Lucide icon — design table has: ' + table.keys.join(', '));
    }
    return shapes;
  }
}

/// Paints a Lucide icon exactly like the design: 24 viewBox scaled to
/// [size], stroke-width 1.75 (per-element overrides), round caps/joins,
/// currentColor semantics via [color].
class LucidePainter extends CustomPainter {
  LucidePainter(this.shapes,
      {required this.color, this.viewBox = 24, this.strokeWidth = 1.75});

  final List<LucideShape> shapes;
  final Color color;
  final double viewBox;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / viewBox, size.height / viewBox);
    for (final shape in shapes) {
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = shape.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color;
      final fillPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = color;
      if (shape is LucideCircle) {
        canvas.drawCircle(Offset(shape.cx, shape.cy), shape.r,
            shape.fill ? fillPaint : stroke);
      } else if (shape is LucideRect) {
        final rect = Rect.fromLTWH(shape.x, shape.y, shape.width, shape.height);
        final rrect = RRect.fromRectAndRadius(
            rect, Radius.circular(shape.rx.clamp(0, shape.width / 2)));
        canvas.drawRRect(rrect, shape.fill ? fillPaint : stroke);
      } else if (shape is LucideLine) {
        canvas.drawLine(Offset(shape.x1, shape.y1), Offset(shape.x2, shape.y2), stroke);
      } else if (shape is LucidePath) {
        final path = parseSvgPathData(shape.data);
        canvas.drawPath(path, shape.fill ? fillPaint : stroke);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant LucidePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.shapes != shapes ||
      oldDelegate.viewBox != viewBox ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// The Lucide icon widget (design contract iconography).
class LucideIcon extends StatelessWidget {
  /// Renders the design icon [name]; throws ArgumentError on unknown names
  /// (the design table is closed — typos must fail loudly in tests).
  const LucideIcon(this.name, {super.key, this.size = 18, this.color});

  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final shapes = LucideIcons.shapes(name);
    return CustomPaint(
      size: Size.square(size),
      painter: LucidePainter(
        shapes,
        color: color ?? IconTheme.of(context).color ?? Theme.of(context).iconTheme.color ?? Colors.black,
      ),
    );
  }
}
