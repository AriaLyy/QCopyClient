/// The glass surface widget — the Flutter `.g` / `.qg-deep` / `.gl.rim` /
/// `.gl.shine` stack (kit.css 玻璃材质段).
///
/// Layer order (bottom → top), mirroring the preview:
///   1. backdrop blur + saturate + brighten (`BackdropFilter`)
///   2. centre deep blur, gradient-masked inward by [GlassMaterialSpec.deepInset]
///      with a feathered edge (the `.qg-deep` sibling layer)
///   3. tint gradient ([GlassMaterialSpec] stops)
///   4. bevel gradient + inner rim highlight ring + 1px outer rim
///   5. pointer-following specular shine (soft-light, hover-only)
///   6. child
///
/// The aurora's own warp pass (registered via [GlassRimSync]) renders the
/// edge refraction BENEATH this stack, exactly like the preview's
/// feDisplacementMap stage — this widget never bends real content.
library;

import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import 'package:qcopy_app/core/glass/glass_material_spec.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// One glass surface. Mount inside an [AuroraScope] for the full material;
/// outside one (tests) it still renders tint + rim on a transparent base.
class GlassSurface extends StatefulWidget {
  /// Constructs a glass surface.
  const GlassSurface({
    required this.spec,
    required this.radius,
    required this.child,
    super.key,
    this.shine = false,
  });

  /// Resolved recipe.
  final GlassMaterialSpec spec;

  /// Corner radius (also the warp radius registered on the aurora).
  final double radius;

  /// Content painted above the material.
  final Widget child;

  /// Whether a pointer-following specular highlight plays on hover
  /// (kit `.gl.shine`).
  final bool shine;

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  final ValueNotifier<Offset?> _pointer = ValueNotifier<Offset?>(null);

  @override
  void dispose() {
    _pointer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    return DecoratedBox(
      // The glass shadow + 1px rim live OUTSIDE the clip (kit --glass-shadow
      // is a box-shadow on the element itself).
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        border: Border.all(color: spec.rim),
        // NO BoxShadow — by design, not an omission. The kit's
        // --glass-shadow paints OUTSIDE the element in CSS, but on this
        // Flutter fork (Skia, OHOS 3.41) BoxShadow bleeds INTO the box as a
        // uniform dark-blue wash — the entire glass surface read as grey
        // (the 2026-12-16 「灰蒙蒙」 investigation). The rim + bevel carry
        // the depth instead; floating tiers keep their lift from the
        // backdrop contrast.
        boxShadow: const [],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        // Passthrough, not expand: the CONTENT child is the sizing anchor
        // (a `Column(mainAxisSize: min)` parent hands us an unbounded main
        // axis, and expand would tighten it to infinity → layout crash).
        // The material layers are Positioned.fill so they always cover
        // whatever the content resolves to.
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            // 1) Glass body — `FakeGlass` from liquid_glass_renderer (the
            // community-maintained backdrop-filter implementation; the
            // package's shader refraction is Impeller-only, so Windows uses
            // its fake tier). Replaces the hand-rolled blur + deep-blur +
            // tint stack that rendered the sheet as a grey wash.
            // saturate(1.7) stays baked into the aurora's own paint.
            if (!kIsWeb)
              Positioned.fill(
                child: FakeGlass(
                  shape: LiquidRoundedSuperellipse(
                    borderRadius: widget.radius,
                  ),
                  settings: LiquidGlassSettings(
                    blur: spec.blur,
                    glassColor: spec.tintMid,
                    saturation: QCopyGlassRecipe.saturation,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            // 2) Bevel + inner rim highlight ring.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.radius),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, 0.2, 0.52, 1],
                    colors: [
                      spec.rimHighlightTop.withValues(alpha: 0.12),
                      Colors.transparent,
                      Colors.transparent,
                      spec.rimHighlightBottom.withValues(alpha: 0.08),
                    ],
                  ),
                ),
                child: const SizedBox.expand(),
              ),
            ),
            Positioned.fill(
<<<<<<< HEAD
              // Kit rim is a vertical gradient: bright top edge, dimmer
              // sides, dimmest bottom. A Border.all painted the top stop on
              // all four sides (harsh bright side lines in dark mode), but a
              // per-edge Border with non-uniform colors cannot carry a
              // borderRadius — Flutter asserts on that pair during paint.
              // A gradient-stroked RRect is the kit-faithful ring.
              child: CustomPaint(
                painter: _RimRingPainter(
                  radius: widget.radius,
                  top: spec.rimHighlightTop,
                  mid: spec.rimHighlightMid,
                  bottom: spec.rimHighlightBottom,
                ),
=======
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.radius),
                  border: Border.all(color: spec.rimHighlightTop, width: 1),
                ),
                child: const SizedBox.expand(),
>>>>>>> feature/glass-b
              ),
            ),
            // 5) Pointer shine.
            if (widget.shine)
              Positioned.fill(
                child: ValueListenableBuilder<Offset?>(
                  valueListenable: _pointer,
                  builder: (context, point, _) {
                    if (point == null) return const SizedBox.expand();
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(
                            (point.dx / (context.size?.width ?? 1)) * 2 - 1,
                            (point.dy / (context.size?.height ?? 1)) * 2 - 1,
                          ),
                          radius: 0.8,
                          colors: [
                            Colors.white.withValues(alpha: 0.16),
                            Colors.white.withValues(alpha: 0),
                          ],
                        ),
                      ),
                      child: const SizedBox.expand(),
                    );
                  },
                ),
              ),
            // 6) Content — the ONLY non-positioned child, so it drives the
            // Stack's size (glass layers just cover it).
            widget.child,
          ],
        ),
      ),
    );
  }

  Gradient _featherGradient(Rect bounds, double feather) {
    // Kit's mask: linear 90deg + linear 180deg intersected. A single
    // two-stop-per-edge gradient approximates the feathered inset here —
    // the visual target is "no hard edge at the deep-blur box".
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [
        0,
        feather,
        1 - feather,
        1,
      ],
      colors: const [
        Color(0x00000000),
        Color(0xFFFFFFFF),
        Color(0xFFFFFFFF),
        Color(0x00000000),
      ],
    );
  }
}

/// Convenience wrappers matching the recipe matrix names.
class GlassPanel extends StatelessWidget {
  /// Floating-panel glass (preview float).
  const GlassPanel({
    required this.child,
    required this.radius,
    super.key,
    this.shine = false,
  });

  /// Content.
  final Widget child;

  /// Corner radius.
  final double radius;

  /// Pointer shine on hover.
  final bool shine;

  @override
  Widget build(BuildContext context) {
    final spec = GlassMaterialSpec.panel(Theme.of(context).brightness);
    return GlassSurface(
      spec: spec,
      radius: radius,
      shine: shine,
      child: child,
    );
  }
}

/// Overlay glass (menus / banners / toasts / search / ⌘K content).
class GlassOverlay extends StatelessWidget {
  /// Overlay glass.
  const GlassOverlay({
    required this.child,
    required this.radius,
    super.key,
    this.shine = false,
  });

  /// Content.
  final Widget child;

  /// Corner radius.
  final double radius;

  /// Pointer shine on hover.
  final bool shine;

  @override
  Widget build(BuildContext context) {
    final spec = GlassMaterialSpec.overlay(Theme.of(context).brightness);
    return GlassSurface(
      spec: spec,
      radius: radius,
      shine: shine,
      child: child,
    );
  }
}

/// Popup glass (menu / banner / toast — the small `pop` tier).
class GlassPopup extends StatelessWidget {
  /// Popup glass.
  const GlassPopup({
    required this.child,
    required this.radius,
    super.key,
  });

  /// Content.
  final Widget child;

  /// Corner radius.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final spec = GlassMaterialSpec.popup(Theme.of(context).brightness);
    return GlassSurface(
      spec: spec,
      radius: radius,
      child: child,
    );
  }
}

/// Bar-shaped glass (composer / dock / title-bar-adjacent bars).
class GlassBar extends StatelessWidget {
  /// Bar glass.
  const GlassBar({
    required this.child,
    required this.radius,
    super.key,
    this.shine = false,
  });

  /// Content.
  final Widget child;

  /// Corner radius.
  final double radius;

  /// Pointer shine on hover.
  final bool shine;

  @override
  Widget build(BuildContext context) {
    final spec = GlassMaterialSpec.bar(Theme.of(context).brightness);
    return GlassSurface(
      spec: spec,
      radius: radius,
      shine: shine,
      child: child,
    );
  }
}

/// The full-bleed window sheet (the ONE `sheet`-tier glass).
class GlassSheet extends StatelessWidget {
  /// Sheet glass.
  const GlassSheet({required this.child, super.key});

  /// Content.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final spec = GlassMaterialSpec.sheet(Theme.of(context).brightness);
    // 液态玻璃 B (2026-12-17): the window-level sheet fills the window
    // SQUARE — the Windows 11 DWM rounds the window itself (~8px, the
    // industry-standard corner treatment; arbitrary radii like the web
    // mockup's 28px have no anti-aliased path on Win32). Exactly one curve
    // at the corners: the system's.
    return GlassSurface(
      spec: spec,
      radius: 0,
      child: child,
    );
  }
}

/// In-glass secondary control fill (kit `.g2`): a slightly stronger wash
/// with its own hairline — search fields, droplets, segmented wells.
class GlassInset extends StatelessWidget {
  /// Inset control glass.
  const GlassInset({
    required this.child,
    required this.radius,
    super.key,
    this.alignment = Alignment.centerLeft,
    this.padding = EdgeInsets.zero,
  });

  /// Content.
  final Widget child;

  /// Corner radius.
  final double radius;

  /// Content alignment.
  final Alignment alignment;

  /// Content padding.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final light = theme.brightness == Brightness.light;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color:
            light ? QCopyGlassColors.g2FillLight : QCopyGlassColors.g2FillDark,
        border: Border.all(
          color: light
              ? QCopyGlassColors.rimHighlightMidLight
              : QCopyGlassColors.rimHighlightMidDark,
        ),
        boxShadow: [
          BoxShadow(
            offset: const Offset(0, 1),
            blurRadius: 2,
            color: theme.colorScheme.shadow.withValues(alpha: 0.08),
          ),
        ],
      ),
      child: Padding(
        padding: padding,
        child: Align(alignment: alignment, child: child),
      ),
    );
  }
}
<<<<<<< HEAD

/// The 1px inner rim ring as a gradient-stroked rounded rect: the kit paints
/// the rim as a vertical gradient (`--glass-edge-top/mid/bot`), and Flutter's
/// non-uniform `Border` asserts when combined with a borderRadius, so the
/// ring is stroked with a `LinearGradient` shader instead.
class _RimRingPainter extends CustomPainter {
  const _RimRingPainter({
    required this.radius,
    required this.top,
    required this.mid,
    required this.bottom,
  });

  final double radius;
  final Color top;
  final Color mid;
  final Color bottom;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, 0.26, 0.74, 1],
        colors: [top, mid, mid, bottom],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_RimRingPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.top != top ||
      oldDelegate.mid != mid ||
      oldDelegate.bottom != bottom;
}
=======
>>>>>>> feature/glass-b
