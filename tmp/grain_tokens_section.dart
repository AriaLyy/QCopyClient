
  /// Grain overlay-blend alpha (the noise tile is mid-grey jittered; overlay
  /// blend adds the same signed luminance noise core.js' ImageData pass does).
  static const double grainOverlayAlpha = 0.35;

  /// Grain tile luminance jitter (±) around mid-grey.
  static const double grainContrast = 20;
}
