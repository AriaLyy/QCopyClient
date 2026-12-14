import 'package:flutter/material.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Painted palette for one aurora background: a base fill plus the four
/// corner colour blobs the painter places around the canvas.
class AuroraPalette {
  const AuroraPalette({required this.base, required this.blobs});

  final Color base;
  final List<Color> blobs;
}

/// Which glass material recipe a surface uses (design spec §7).
enum GlassRecipe { panel, overlay, bar }

/// Resolved material constants for the glass family. All values come from
/// [QCopyGlassTokens]; the widgets read them only through this spec.
abstract final class GlassMaterialSpec {
  /// Base frost blur sigma (preview-B constant, AA-1).
  static const double blur = 10;

  /// Centre deep-frost blur sigma.
  static const double deepBlur = 34;

  /// Backdrop saturation multiplier.
  static const double saturation = 1.7;

  /// Backdrop brightness multiplier.
  static const double brightness = 1.04;

  /// Distance from the glass edge where fully-faded content turns visible.
  static const double fadeNear = 40;

  /// Distance where content starts fading out under the glass.
  static const double fadeFar = 84;

  /// Droplet selection animation (design spec §9).
  static const Duration dropletDuration = Duration(milliseconds: 250);
  static const Curve dropletCurve = Cubic(0.2, 0.8, 0.2, 1);

  /// Panel tint gradient for [recipe]/[brightness]; the mid stop is placed at
  /// 55% per the preview gradient definition.
  static Gradient tintOf(GlassRecipe recipe, Brightness brightness) {
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0.0, 0.55, 1.0],
      colors: _tintColors(recipe, brightness),
    );
  }

  static List<Color> _tintColors(GlassRecipe recipe, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    switch (recipe) {
      case GlassRecipe.panel:
      case GlassRecipe.bar:
        return dark
            ? QCopyGlassTokens.panelTintDark
            : QCopyGlassTokens.panelTintLight;
      case GlassRecipe.overlay:
        return dark
            ? QCopyGlassTokens.overlayTintDark
            : QCopyGlassTokens.overlayTintLight;
    }
  }

  /// Relative tint strength per recipe, used by tests to assert the overlay
  /// material is stronger than the panel material: mean alpha of the stops.
  static double alphaScaleOfTint(GlassRecipe recipe, Brightness brightness) {
    final colors = tintOf(recipe, brightness).colors;
    return colors.map((c) => c.a).reduce((a, b) => a + b) / colors.length;
  }

  /// 1px rim highlight colour.
  static Color rimColor(Brightness brightness) => brightness == Brightness.light
      ? QCopyGlassTokens.rimLight
      : QCopyGlassTokens.rimDark;

  /// Glass shadow stack.
  static List<BoxShadow> shadow(Brightness brightness) => brightness ==
          Brightness.light
      ? QCopyGlassTokens.shadowLight
      : QCopyGlassTokens.shadowDark;

  /// Aurora palette for [preset]/[brightness].
  static AuroraPalette auroraOf(GlassPreset preset, Brightness brightness) {
    final entry = QCopyGlassTokens
        .auroraBases[preset]![brightness == Brightness.dark]!;
    return AuroraPalette(base: entry.$1, blobs: entry.$2);
  }
}
