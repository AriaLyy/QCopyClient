/// Glass material specs (液态玻璃 B 配方矩阵, 03-设计规范 §7).
///
/// Three recipes — panel (整窗面板 / 设置分组卡 / 配对卡), overlay (菜单 /
/// 横幅 / toast / 搜索 / 分享表 / ⌘K 内容 — 更实着色), bar (输入舱 / 图标坞 /
/// 标签栏). Every number resolves from the token file; widgets never carry
/// raw values.
library;

import 'package:flutter/material.dart' show Brightness, Color;
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Resolved material recipe for one glass surface.
class GlassMaterialSpec {
  /// Const constructor.
  const GlassMaterialSpec({
    required this.blur,
    required this.saturation,
    required this.brightness,
    required this.deepBlur,
    required this.deepInset,
    required this.deepFeather,
    required this.tintTop,
    required this.tintMid,
    required this.tintBottom,
    required this.rim,
    required this.rimHighlightTop,
    required this.rimHighlightMid,
    required this.rimHighlightBottom,
    required this.shadowFar,
    required this.shadowNear,
    required this.refraction,
  });

  /// Backdrop blur sigma (kit `--m-blur`).
  final double blur;

  /// Backdrop saturation boost (kit `--m-sat`).
  final double saturation;

  /// Backdrop brightness lift (kit `--m-br`).
  final double brightness;

  /// Centre deep-blur sigma (kit `--m-deep`).
  final double deepBlur;

  /// Deep-blur inner inset (kit `--rb`): the heavy centre blur shrinks this
  /// far from the rim, leaving the rim band relatively clear for the
  /// refraction bend to read.
  final double deepInset;

  /// Deep-blur mask feather fraction (kit `--fe`).
  final double deepFeather;

  /// Tint gradient — top stop (kit `--glass-tint`).
  final Color tintTop;

  /// Tint gradient — middle stop (55%).
  final Color tintMid;

  /// Tint gradient — bottom stop.
  final Color tintBottom;

  /// 1px outer rim stroke (kit `--glass-shadow` first ring).
  final Color rim;

  /// Inner rim highlight gradient — top (kit `--glass-edge-top`).
  final Color rimHighlightTop;

  /// Inner rim highlight gradient — mid.
  final Color rimHighlightMid;

  /// Inner rim highlight gradient — bottom.
  final Color rimHighlightBottom;

  /// Far glass shadow colour (kit `--glass-shadow`).
  final Color shadowFar;

  /// Near glass shadow colour.
  final Color shadowNear;

  /// Edge-refraction tier for this surface class (core.js `LZ`).
  final GlassRefractionTier refraction;

  /// The full-bleed window sheet (vB tint override — a weak wash so the
  /// aurora reads through).
  static GlassMaterialSpec sheet(Brightness brightness) {
    final light = brightness == Brightness.light;
    return GlassMaterialSpec(
      blur: QCopyGlassRecipe.blur,
      saturation: QCopyGlassRecipe.saturation,
      brightness: QCopyGlassRecipe.brightness,
      deepBlur: QCopyGlassRecipe.deepBlur,
      deepInset: QCopyGlassDimens.sheetDeepInset,
      deepFeather: QCopyGlassRecipe.deepFeather,
      tintTop: light
          ? QCopyGlassColors.panelTintTopLight
          : QCopyGlassColors.panelTintTopDark,
      tintMid: light
          ? QCopyGlassColors.panelTintMidLight
          : QCopyGlassColors.panelTintMidDark,
      tintBottom: light
          ? QCopyGlassColors.panelTintBottomLight
          : QCopyGlassColors.panelTintBottomDark,
      rim: light ? QCopyGlassColors.rimLight : QCopyGlassColors.rimDark,
      rimHighlightTop: light
          ? QCopyGlassColors.rimHighlightTopLight
          : QCopyGlassColors.rimHighlightTopDark,
      rimHighlightMid: light
          ? QCopyGlassColors.rimHighlightMidLight
          : QCopyGlassColors.rimHighlightMidDark,
      rimHighlightBottom: light
          ? QCopyGlassColors.rimHighlightBottomLight
          : QCopyGlassColors.rimHighlightBottomDark,
      shadowFar: light
          ? QCopyGlassColors.shadowFarLight
          : QCopyGlassColors.shadowFarDark,
      shadowNear: light
          ? QCopyGlassColors.shadowNearLight
          : QCopyGlassColors.shadowNearDark,
      refraction: QCopyGlassRefraction.sheet,
    );
  }

  /// Floating panel glass (preview float).
  static GlassMaterialSpec panel(Brightness brightness) => _withOverlayColors(
      brightness,
      QCopyGlassRefraction.preview,
      QCopyGlassDimens.previewDeepInset);

  /// Text-bearing overlay panel (search / guide / revoked).
  static GlassMaterialSpec overlay(Brightness brightness) => _withOverlayColors(
      brightness,
      QCopyGlassRefraction.panel,
      QCopyGlassDimens.overlayDeepInset);

  /// Bar-shaped glass (composer / dock / tab bar).
  static GlassMaterialSpec bar(Brightness brightness) => _withOverlayColors(
      brightness, QCopyGlassRefraction.bar, QCopyGlassDimens.barDeepInset);

  /// Small popup glass (menu / banner / toast).
  static GlassMaterialSpec popup(Brightness brightness) => _withOverlayColors(
      brightness, QCopyGlassRefraction.pop, QCopyGlassDimens.barDeepInset);

  /// Round glass button (FR-3 mobile: kit `.mcirc`, lens tier `circ`) — the
  /// deep-frost layer hugs the rim closer on a small disc (kit `--rb:13px`).
  static GlassMaterialSpec circle(Brightness brightness) => _withOverlayColors(
      brightness,
      QCopyGlassRefraction.circ,
      QCopyGlassDimens.mobileCircleDeepInset);

  /// Pill glass (FR-3 mobile: kit `.hubpill.top`, lens tier `pill`) — the
  /// deep-frost layer hugs the rim closer on a small piece (kit `--rb:13px`).
  static GlassMaterialSpec pill(Brightness brightness) => _withOverlayColors(
      brightness,
      QCopyGlassRefraction.pill,
      QCopyGlassDimens.mobileCircleDeepInset);

  static GlassMaterialSpec _withOverlayColors(
    Brightness brightness,
    GlassRefractionTier refraction,
    double deepInset,
  ) {
    final light = brightness == Brightness.light;
    // 液态玻璃 B tint fix: bars/popups/floats use the kit's DEFAULT
    // --glass-tint (rgba(255,255,255,.34/.19/.30) light) — the overlay tint
    // (.72/.52/.64) was twice as opaque and rendered the composer as a
    // solid white bar.
    return GlassMaterialSpec(
      blur: QCopyGlassRecipe.blur,
      saturation: QCopyGlassRecipe.saturation,
      brightness: QCopyGlassRecipe.brightness,
      deepBlur: QCopyGlassRecipe.deepBlur,
      deepInset: deepInset,
      deepFeather: QCopyGlassRecipe.deepFeather,
      tintTop: light
          ? QCopyGlassColors.glassTintTopLight
          : QCopyGlassColors.glassTintTopDark,
      tintMid: light
          ? QCopyGlassColors.glassTintMidLight
          : QCopyGlassColors.glassTintMidDark,
      tintBottom: light
          ? QCopyGlassColors.glassTintBottomLight
          : QCopyGlassColors.glassTintBottomDark,
      rim: light ? QCopyGlassColors.rimLight : QCopyGlassColors.rimDark,
      rimHighlightTop: light
          ? QCopyGlassColors.rimHighlightTopLight
          : QCopyGlassColors.rimHighlightTopDark,
      rimHighlightMid: light
          ? QCopyGlassColors.rimHighlightMidLight
          : QCopyGlassColors.rimHighlightMidDark,
      rimHighlightBottom: light
          ? QCopyGlassColors.rimHighlightBottomLight
          : QCopyGlassColors.rimHighlightBottomDark,
      shadowFar: light
          ? QCopyGlassColors.shadowFarLight
          : QCopyGlassColors.shadowFarDark,
      shadowNear: light
          ? QCopyGlassColors.shadowNearLight
          : QCopyGlassColors.shadowNearDark,
      refraction: refraction,
    );
  }
}
