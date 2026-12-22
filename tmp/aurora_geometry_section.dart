
/// Aurora painter geometry — transcription constants from `core.js
/// drawAurora` (the canvas the B-final preview renders). These are painter
/// inputs, not widget styling, but they are new values so they live here
/// per the token iron rule.
abstract final class QCopyAuroraGeometry {
  /// Anchor points (fractions of w/h) the blob centres orbit (core.js
  /// `anchors`).
  static const List<(double, double)> anchors = [
    (0, -0.04),
    (1.04, 0.02),
    (0.98, 1.04),
    (0.02, 1.04),
    (0.5, -0.12),
    (1.12, 0.5),
    (-0.12, 0.5),
    (0.5, 1.12),
    (0.78, 0.1),
    (0.22, 0.92),
  ];

  /// Anchor jitter as a fraction of the axis (core.js `(r()-0.5)*0.08`).
  static const double anchorJitter = 0.08;

  /// Blob radius base as a fraction of min(w,h) — light / dark.
  static const double blobRadiusLight = 0.22;
  static const double blobRadiusDark = 0.24;

  /// Blob radius extra span as a fraction of max(w,h) (core.js `+ r()*R*0.17`).
  static const double blobRadiusSpan = 0.17;

  /// Radial gradient stop alphas (core.js addColorStop 0 / 0.5 / 1).
  static const double blobAlphaMidFactor = 0.62;

  /// Blob alpha base factor (light) / (dark) of vivid.
  static const double blobAlphaLight = 0.96;
  static const double blobAlphaDark = 0.92;

  /// Blob alpha jitter span (core.js `0.62 + r()*0.38`).
  static const double blobAlphaJitterBase = 0.62;
  static const double blobAlphaJitterSpan = 0.38;

  /// Diagonal liquid bands count (core.js `for s < 5`).
  static const int bandCount = 5;

  /// Band centre range (fractions of w/h, core.js `0.12 + r()*0.76`).
  static const double bandCenterBase = 0.12;
  static const double bandCenterSpan = 0.76;

  /// Band length range (fractions of R, core.js `0.26 + r()*0.22`).
  static const double bandLenBase = 0.26;
  static const double bandLenSpan = 0.22;

  /// Band thickness range (fractions of R, core.js `0.03 + r()*0.028`).
  static const double bandThickBase = 0.03;
  static const double bandThickSpan = 0.028;

  /// Band angle base & jitter (radians, core.js `-0.6 + (r()-0.5)*0.5`).
  static const double bandAngleBase = -0.6;
  static const double bandAngleJitter = 0.5;

  /// Band alpha (of vivid) — light / dark.
  static const double bandAlphaLight = 0.34;
  static const double bandAlphaDark = 0.5;

  /// Band gradient stop (0.7) alpha factor.
  static const double bandAlphaMidFactor = 0.92;

  /// Top soft-light gradient alphas (light .5 / dark .05 over the top half).
  static const double topLightLight = 0.5;
  static const double topLightDark = 0.05;

  /// Dark-mode vignette: inner clear radius fraction of min(w,h) and edge
  /// alpha (core.js `0.3` / `.42`).
  static const double vignetteInner = 0.3;
  static const double vignetteAlpha = 0.42;

  /// Grain amplitude — light / dark (core.js `3.5` / `5`).
  static const double grainAmpLight = 3.5;
  static const double grainAmpDark = 5;

  /// Grain tile side (px) of the pre-rendered noise texture.
  static const int grainTileSize = 128;

  /// Device pixel ratio cap for the cached aurora image.
  static const double dprCap = 2;

  /// Breathing amplitude (fraction of blob radius scale) — extremely slow
  /// pulse so the glass keeps something alive to refract.
  static const double breathAmplitude = 0.012;
}
