/// Gating tests for the glass material recipes + refraction tiers (T-1).
///
/// AC-T1-1 coverage at the spec level: the recipe parameters the widgets
/// consume must match the B-final preview values exactly.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_material_spec.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

void main() {
  group('GlassMaterialSpec', () {
    test('sheet uses the vB weak-wash tint and 120px deep inset', () {
      final light = GlassMaterialSpec.sheet(Brightness.light);
      expect(light.blur, QCopyGlassRecipe.blur);
      expect(light.saturation, QCopyGlassRecipe.saturation);
      expect(light.brightness, QCopyGlassRecipe.brightness);
      expect(light.deepBlur, QCopyGlassRecipe.deepBlur);
      expect(light.deepInset, QCopyGlassDimens.sheetDeepInset);
      expect(light.tintTop, QCopyGlassColors.panelTintTopLight);
      expect(light.tintMid, QCopyGlassColors.panelTintMidLight);
      expect(light.tintBottom, QCopyGlassColors.panelTintBottomLight);
      expect(light.refraction, QCopyGlassRefraction.sheet);
    });

    test('sheet dark tint uses the dark overrides', () {
      final dark = GlassMaterialSpec.sheet(Brightness.dark);
      expect(dark.tintTop, QCopyGlassColors.panelTintTopDark);
      expect(dark.tintMid, QCopyGlassColors.panelTintMidDark);
      expect(dark.tintBottom, QCopyGlassColors.panelTintBottomDark);
    });

    test('overlay uses the kit default glass tint + 32px inset', () {
      // 液态玻璃 B tint fix: floats use the kit's DEFAULT --glass-tint
      // (.34/.19/.30) — the old overlay tint (.72/.52/.64) was twice as
      // opaque and rendered bars as solid white.
      final light = GlassMaterialSpec.overlay(Brightness.light);
      expect(light.tintTop, QCopyGlassColors.glassTintTopLight);
      expect(light.tintMid, QCopyGlassColors.glassTintMidLight);
      expect(light.tintBottom, QCopyGlassColors.glassTintBottomLight);
      expect(light.deepInset, QCopyGlassDimens.overlayDeepInset);
      expect(light.refraction, QCopyGlassRefraction.panel);
    });

    test('bar uses the bar deep inset + bar refraction tier', () {
      final spec = GlassMaterialSpec.bar(Brightness.dark);
      expect(spec.deepInset, QCopyGlassDimens.barDeepInset);
      expect(spec.refraction, QCopyGlassRefraction.bar);
    });

    test('popup uses the pop tier', () {
      final spec = GlassMaterialSpec.popup(Brightness.light);
      expect(spec.refraction, QCopyGlassRefraction.pop);
    });
  });

  group('QCopyGlassRefraction.depthFor', () {
    test('sheet tier folds the 1.15 multiplier at large sizes', () {
      final depth = QCopyGlassRefraction.depthFor(
        QCopyGlassRefraction.sheet,
        800,
      );
      expect(depth, closeTo(130 * QCopyGlassRefraction.lensMul, 0.01));
    });

    test('small elements keep the base depth (no multiplier)', () {
      final depth = QCopyGlassRefraction.depthFor(
        QCopyGlassRefraction.pop,
        QCopyGlassRefraction.smallSizeFloor,
      );
      expect(depth, closeTo(QCopyGlassRefraction.pop.depth, 0.01));
    });

    test('depth is capped at 80% of the smaller side', () {
      final depth = QCopyGlassRefraction.depthFor(
        QCopyGlassRefraction.sheet,
        30,
      );
      expect(depth, lessThanOrEqualTo(30 * QCopyGlassRefraction.depthSizeCap));
    });
  });

  group('aurora palettes', () {
    test('presets carry the B-final preview colours', () {
      final dawn = QCopyAuroraPalettes.auroraDawn;
      expect(dawn.lightBase, const Color(0xFFF2F4FA));
      expect(dawn.lightBlobs[0], const Color(0xFF9FC2FF));
      expect(dawn.darkBase, const Color(0xFF060912));
      expect(QCopyAuroraPalettes.presets.length, 4);
    });

    test('byIndex clamps out-of-range indices', () {
      expect(QCopyAuroraPalettes.byIndex(-5), QCopyAuroraPalettes.auroraDawn);
      expect(QCopyAuroraPalettes.byIndex(99), QCopyAuroraPalettes.ink);
    });
  });
}
