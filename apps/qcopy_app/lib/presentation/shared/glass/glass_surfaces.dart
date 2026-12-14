import 'package:flutter/material.dart';
import 'dart:ui' show ImageFilter;

import 'package:qcopy_app/core/glass/glass_material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Shared glass surfaces: the window panel, floating overlays and bar-shaped
/// glass elements. Each stacks, from back to front:
///
/// 1. base frost — `BackdropFilter` blur + saturation/brightness (own level;
///    child-level filters do not composite on every backend),
/// 2. centre deep frost — a second `BackdropFilter` feathered by two
///    perpendicular gradient masks (falls back to no deep frost if the
///    backend refuses nested filters, AA-3),
/// 3. recipe tint gradient,
/// 4. the content.
///
/// The rim highlight and glass shadow live on an outer [DecoratedBox].
abstract final class _GlassDefaults {
  static double radiusOf(GlassRecipe recipe) {
    switch (recipe) {
      case GlassRecipe.panel:
        return QCopyGlassTokens.radiusPanelDesktop;
      case GlassRecipe.bar:
        return QCopyGlassTokens.radiusBar;
      case GlassRecipe.overlay:
        return QCopyGlassTokens.radiusOverlay;
    }
  }
}

/// Base frost: blur composed with a saturation/brightness matrix so a single
/// `BackdropFilter` carries the whole base material.
ImageFilter _baseFrostFilter() {
  const s = GlassMaterialSpec.saturation;
  const br = GlassMaterialSpec.brightness;
  // Standard luminance-preserving saturation matrix, plus a brightness lift
  // on the RGB offset column.
  final lift = (br - 1) * 255;
  return ImageFilter.compose(
    outer: ImageFilter.blur(
      sigmaX: GlassMaterialSpec.blur,
      sigmaY: GlassMaterialSpec.blur,
    ),
    inner: ColorFilter.matrix(<double>[
      0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s, 0, lift,
      0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s, 0, lift,
      0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s, 0, lift,
      0, 0, 0, 1, 0,
    ]),
  );
}

/// Centre deep frost feathered by two gradient masks (design spec: the frost
/// is strongest in the middle and feathers out to the edges).
class _DeepFrost extends StatelessWidget {
  const _DeepFrost();

  @override
  Widget build(BuildContext context) {
    const fade = 0.18; // feather band fraction, per the preview --fe token
    Widget frost = BackdropFilter(
      filter: ImageFilter.blur(
        sigmaX: GlassMaterialSpec.deepBlur,
        sigmaY: GlassMaterialSpec.deepBlur,
      ),
      child: const SizedBox.expand(),
    );
    // Feather horizontally then vertically (dstIn keeps only the centre).
    frost = ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: 1 - fade),
          Colors.white.withValues(alpha: 1 - fade),
          Colors.transparent,
        ],
        stops: const [0, fade, 1 - fade, 1],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: frost,
    );
    frost = ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: 1 - fade),
          Colors.white.withValues(alpha: 1 - fade),
          Colors.transparent,
        ],
        stops: const [0, fade, 1 - fade, 1],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: frost,
    );
    return frost;
  }
}

/// The glass panel: recipe-driven material stack with rim highlight and
/// shadow. [radius] overrides the recipe default when callers need a custom
/// corner (e.g. the mobile full-screen panel).
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.recipe,
    required this.brightness,
    this.radius,
    required this.child,
  });

  final GlassRecipe recipe;
  final Brightness brightness;
  final double? radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final r = radius ?? _GlassDefaults.radiusOf(recipe);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: GlassMaterialSpec.rimColor(brightness)),
        boxShadow: GlassMaterialSpec.shadow(brightness),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(r),
        // Frost/tint layers are all Positioned.fill; the content child sizes
        // itself (StackFit.expand would force infinite heights on the bar
        // inside a Column).
        child: Stack(
          children: [
            Positioned.fill(
              child: BackdropFilter(
                filter: _baseFrostFilter(),
                child: const SizedBox.expand(),
              ),
            ),
            Positioned.fill(child: _DeepFrost()),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: GlassMaterialSpec.tintOf(recipe, brightness),
                ),
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Floating overlay material (menus, banners, toasts, search, share sheet):
/// same stack, stronger tint per the design spec.
class GlassOverlay extends StatelessWidget {
  const GlassOverlay({
    super.key,
    required this.brightness,
    this.radius,
    required this.child,
  });

  final Brightness brightness;
  final double? radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      recipe: GlassRecipe.overlay,
      brightness: brightness,
      radius: radius,
      child: child,
    );
  }
}

/// Bar-shaped glass element (mobile tab bar, guide bar, composer).
class GlassBar extends StatelessWidget {
  const GlassBar({
    super.key,
    required this.brightness,
    this.radius,
    required this.child,
  });

  final Brightness brightness;
  final double? radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      recipe: GlassRecipe.bar,
      brightness: brightness,
      radius: radius,
      child: child,
    );
  }
}
