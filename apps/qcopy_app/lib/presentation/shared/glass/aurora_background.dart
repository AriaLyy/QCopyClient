import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:qcopy_app/core/glass/glass_material.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';

/// The built-in aurora background: a deterministic painting of corner colour
/// blobs, diagonal colour bands, a top soft light and (in dark mode) a
/// vignette. Carries the slow "breathing" animation (AA-4: part of this
/// iteration's acceptance) which holds still under reduced motion.
class AuroraBackground extends StatefulWidget {
  const AuroraBackground({
    super.key,
    required this.preset,
    required this.brightness,
    this.seed = 7,
  });

  final GlassPreset preset;
  final Brightness brightness;
  final int seed;

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground>
    with SingleTickerProviderStateMixin {
  // One full breath every 20s (design spec §9, "背景呼吸").
  static const Duration _breathPeriod = Duration(seconds: 20);

  AnimationController? _controller;
  bool _checkedMotion = false;

  @override
  void initState() {
    super.initState();
  }

  void _startBreathing() {
    _controller = AnimationController(vsync: this, duration: _breathPeriod)
      ..repeat();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    if (!_checkedMotion || disabled != (_controller == null)) {
      _checkedMotion = true;
      if (disabled && _controller != null) {
        _controller?.dispose();
        _controller = null;
      } else if (!disabled && _controller == null) {
        _startBreathing();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = GlassMaterialSpec.auroraOf(widget.preset, widget.brightness);
    return AnimatedBuilder(
      animation: _controller ?? kAlwaysDismissedAnimation,
      builder: (context, _) {
        return CustomPaint(
          painter: AuroraPainter(
            preset: widget.preset,
            brightness: widget.brightness,
            palette: palette,
            phase: _controller?.value ?? 0,
            seed: widget.seed,
          ),
          size: Size.infinite,
        );
      },
    );
  }
}

/// The painter is public so widget tests can assert on the resolved palette.
class AuroraPainter extends CustomPainter {
  AuroraPainter({
    required this.preset,
    required this.brightness,
    required this.palette,
    required this.phase,
    required this.seed,
  });

  final GlassPreset preset;
  final Brightness brightness;
  final AuroraPalette palette;
  final int seed;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = brightness == Brightness.dark;
    final rng = math.Random(seed);
    final r = math.min(size.width, size.height);
    final R = math.max(size.width, size.height);

    // Breathing: a subtle alpha/scale pulse driven by the phase.
    final breath = dark ? 0.06 : 0.05;
    final pulse = 1.0 + math.sin(phase * 2 * math.pi) * breath;

    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = palette.base,
    );

    // Corner-anchored blobs.
    final anchors = <List<double>>[
      [0, -.04], [1.04, .02], [.98, 1.04], [.02, 1.04],
      [.5, -.12], [1.12, .5], [-.12, .5], [.5, 1.12],
      [.78, .1], [.22, .92],
    ];
    for (var i = 0; i < anchors.length; i++) {
      final a = anchors[i];
      final cx = (a[0] + (rng.nextDouble() - 0.5) * 0.08) * size.width;
      final cy = (a[1] + (rng.nextDouble() - 0.5) * 0.08) * size.height;
      final rad = (r * (dark ? 0.24 : 0.22) + rng.nextDouble() * R * 0.17) *
          pulse;
      final col = palette.blobs[i % palette.blobs.length];
      final alpha = (dark ? 0.92 : 0.96) * (0.62 + rng.nextDouble() * 0.38);
      final g = Paint()
        ..shader = RadialGradient(
          colors: [
            col.withValues(alpha: alpha.clamp(0.0, 1.0)),
            col.withValues(alpha: (alpha * 0.62).clamp(0.0, 1.0)),
            col.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: rad));
      canvas.drawCircle(Offset(cx, cy), rad, g);
    }

    // Diagonal soft bands (mid-frequency structure that the rim refracts).
    for (var s = 0; s < 5; s++) {
      final cx = (0.12 + rng.nextDouble() * 0.76) * size.width;
      final cy = (0.12 + rng.nextDouble() * 0.76) * size.height;
      final len = (0.26 + rng.nextDouble() * 0.22) * R;
      final th = (0.03 + rng.nextDouble() * 0.028) * R;
      final ang = -0.6 + (rng.nextDouble() - 0.5) * 0.5;
      final sc = palette.blobs[(s + 2) % palette.blobs.length];
      final sa = (dark ? 0.5 : 0.34);
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(ang);
      canvas.scale(len, th);
      final g = Paint()
        ..shader = RadialGradient(
          colors: [
            sc.withValues(alpha: sa),
            sc.withValues(alpha: sa * 0.92),
            sc.withValues(alpha: 0),
          ],
        ).createShader(const Rect.fromLTWH(-1, -1, 2, 2));
      canvas.drawCircle(Offset.zero, 1, g);
      canvas.restore();
    }

    // Top soft light.
    final top = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment(0, 0.5),
        colors: [
          (dark ? Colors.white : Colors.white).withValues(alpha: dark ? .05 : .5),
          Colors.white.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.5));
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.5),
      top,
    );

    if (dark) {
      final vg = Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 1.0,
          colors: [
            Colors.black.withValues(alpha: 0),
            Colors.black.withValues(alpha: .42),
          ],
          stops: const [0.3, 1.0],
        ).createShader(Offset.zero & size);
      canvas.drawRect(Offset.zero & size, vg);
    }
  }

  @override
  bool shouldRepaint(covariant AuroraPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.preset != preset ||
        oldDelegate.brightness != brightness ||
        oldDelegate.seed != seed ||
        oldDelegate.palette != palette;
  }
}
