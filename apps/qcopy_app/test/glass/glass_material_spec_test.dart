import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_material.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

void main() {
  group('GlassMaterialSpec', () {
    test('recipes carry the preview-B material constants (AA-1)', () {
      expect(GlassMaterialSpec.blur, 10.0);
      expect(GlassMaterialSpec.deepBlur, 34.0);
      expect(GlassMaterialSpec.saturation, 1.7);
      expect(GlassMaterialSpec.brightness, 1.04);
    });

    test('scroll fade band matches the design tokens', () {
      expect(GlassMaterialSpec.fadeNear, 40.0);
      expect(GlassMaterialSpec.fadeFar, 84.0);
    });

    test('panel tint is lighter than overlay tint in both brightnesses', () {
      for (final b in Brightness.values) {
        final panel =
            GlassMaterialSpec.alphaScaleOfTint(GlassRecipe.panel, b);
        final overlay =
            GlassMaterialSpec.alphaScaleOfTint(GlassRecipe.overlay, b);
        expect(
          overlay > panel,
          isTrue,
          reason: 'overlay material must be stronger than panel ($b)',
        );
        expect(
          GlassMaterialSpec.alphaScaleOfTint(GlassRecipe.bar, b),
          panel,
        );
      }
    });

    test('light and dark tints differ', () {
      expect(
        GlassMaterialSpec.tintOf(GlassRecipe.panel, Brightness.light).colors,
        isNot(GlassMaterialSpec.tintOf(GlassRecipe.panel, Brightness.dark)
            .colors),
      );
    });

    test('rim highlight and glass shadow resolve per brightness', () {
      expect(
        GlassMaterialSpec.rimColor(Brightness.light),
        isNot(GlassMaterialSpec.rimColor(Brightness.dark)),
      );
      expect(GlassMaterialSpec.shadow(Brightness.light), isNotEmpty);
      expect(
        GlassMaterialSpec.shadow(Brightness.light).toString(),
        isNot(GlassMaterialSpec.shadow(Brightness.dark).toString()),
      );
    });

    test('aurora palettes: 4 presets x light/dark with base + 4 blobs', () {
      expect(GlassPreset.values.length, 4);
      for (final preset in GlassPreset.values) {
        for (final b in Brightness.values) {
          final pal = GlassMaterialSpec.auroraOf(preset, b);
          expect(pal.blobs.length, 4);
        }
      }
    });

    test('aurora preset colors match the design spec', () {
      expect(
        GlassMaterialSpec.auroraOf(GlassPreset.auroraDawn, Brightness.light)
            .base,
        const Color(0xFFF2F4FA),
      );
      expect(
        GlassMaterialSpec.auroraOf(GlassPreset.auroraDawn, Brightness.dark)
            .base,
        const Color(0xFF060912),
      );
      expect(
        GlassMaterialSpec.auroraOf(GlassPreset.ink, Brightness.dark).base,
        const Color(0xFF07080B),
      );
    });

    test('glass tokens live in the token file (single source, AA-6)', () {
      // The spec reads its colour data from QCopyGlassTokens; changing a value
      // there must change what the spec hands out.
      expect(
        QCopyGlassTokens.auroraBases[GlassPreset.auroraDawn]![false]!.$1,
        const Color(0xFFF2F4FA),
      );
      expect(QCopyGlassTokens.panelTintLight.length, 3);
      expect(QCopyGlassTokens.overlayTintDark.length, 3);
      expect(QCopyGlassTokens.radiusPanelDesktop, 28.0);
      expect(QCopyGlassTokens.radiusBar, 22.0);
      expect(QCopyGlassTokens.radiusSheetMobile, 30.0);
      expect(QCopyGlassTokens.panelInsetDesktop, 12.0);
      expect(QCopyGlassTokens.panelInsetMobile, 8.0);
    });
  });

  group('NarrowBreakpoint', () {
    test('compact shell threshold is 900px (AS-4)', () {
      expect(NarrowBreakpoint.width, 900.0);
    });
  });

  group('GlassPrefsRepository interface', () {
    test('can be implemented and swapped (LSP/DIP)', () async {
      final repo = _FakePrefs();
      expect(await repo.read(), GlassPreset.auroraDawn);
      await repo.write(GlassPreset.ink);
      expect(await repo.read(), GlassPreset.ink);
    });
  });
}

class _FakePrefs implements GlassPrefsRepository {
  GlassPreset _value = GlassPreset.auroraDawn;

  @override
  Future<GlassPreset> read() async => _value;

  @override
  Future<void> write(GlassPreset preset) async {
    _value = preset;
  }
}
