
// ---------------------------------------------------------------------------
// §12 Liquid-glass B tokens (docs/design/ui-glass-b-2026-12 + the B-final
// preview qcopy-glass-B-final.html / qcopy-glass-kit.css / qcopy-glass-core.js)
// ---------------------------------------------------------------------------

/// Aurora background presets — 4 × light/dark, transcribed 1:1 from
/// `core.js core.palettes` (晨光 / 苔原 / 暮色 / 墨色). Each preset carries the
/// canvas base plus four blob hues; the painter cycles the blobs over ten
/// anchors and five diagonal bands.
abstract final class QCopyAuroraPalettes {
  /// All presets in persisted order (晨光 first = default).
  static const List<AuroraPalette> presets = [auroraDawn, tundra, dusk, ink];

  /// 晨光 (default, preview pal=0).
  static const AuroraPalette auroraDawn = AuroraPalette(
    name: 'aurora-dawn',
    lightBase: Color(0xFFF2F4FA),
    lightBlobs: [
      Color(0xFF9FC2FF),
      Color(0xFFFFC7A3),
      Color(0xFF9FE3C0),
      Color(0xFFC9BEFF),
    ],
    darkBase: Color(0xFF060912),
    darkBlobs: [
      Color(0xFF1E5BFF),
      Color(0xFF0C8A9C),
      Color(0xFF6A2BD0),
      Color(0xFFB3265E),
    ],
  );

  /// 苔原.
  static const AuroraPalette tundra = AuroraPalette(
    name: 'tundra',
    lightBase: Color(0xFFF2F5F1),
    lightBlobs: [
      Color(0xFF8FD9B4),
      Color(0xFFB9E38E),
      Color(0xFF8FD3D8),
      Color(0xFFEDE39A),
    ],
    darkBase: Color(0xFF060A09),
    darkBlobs: [
      Color(0xFF0B8A66),
      Color(0xFF3E8A1E),
      Color(0xFF0A7E86),
      Color(0xFF7A7A12),
    ],
  );

  /// 暮色.
  static const AuroraPalette dusk = AuroraPalette(
    name: 'dusk',
    lightBase: Color(0xFFF8F4F1),
    lightBlobs: [
      Color(0xFFFFB89C),
      Color(0xFFF9B4CC),
      Color(0xFFBDB0FF),
      Color(0xFFFFD98A),
    ],
    darkBase: Color(0xFF0C090F),
    darkBlobs: [
      Color(0xFFB32A52),
      Color(0xFF6E2AA0),
      Color(0xFFA85A1E),
      Color(0xFF2438A8),
    ],
  );

  /// 墨色.
  static const AuroraPalette ink = AuroraPalette(
    name: 'ink',
    lightBase: Color(0xFFF3F4F6),
    lightBlobs: [
      Color(0xFFC5CAD5),
      Color(0xFFDBDFE7),
      Color(0xFFBFC6D2),
      Color(0xFFE2E5EB),
    ],
    darkBase: Color(0xFF07080B),
    darkBlobs: [
      Color(0xFF3A3F4B),
      Color(0xFF2A2E38),
      Color(0xFF404550),
      Color(0xFF32363F),
    ],
  );

  /// Resolves a preset by persisted index (clamped).
  static AuroraPalette byIndex(int index) =>
      presets[index.clamp(0, presets.length - 1)];
}

/// One aurora preset (base + four blob hues per brightness).
class AuroraPalette {
  /// Const constructor.
  const AuroraPalette({
    required this.name,
    required this.lightBase,
    required this.lightBlobs,
    required this.darkBase,
    required this.darkBlobs,
  });

  /// Persisted enum name (qcopy.glass.backgroundPreset value).
  final String name;

  /// Canvas base — light mode.
  final Color lightBase;

  /// Blob hues — light mode.
  final List<Color> lightBlobs;

  /// Canvas base — dark mode.
  final Color darkBase;

  /// Blob hues — dark mode.
  final List<Color> darkBlobs;

  /// Base for [brightness].
  Color base(Brightness brightness) =>
      brightness == Brightness.light ? lightBase : darkBase;

  /// Blobs for [brightness].
  List<Color> blobs(Brightness brightness) =>
      brightness == Brightness.light ? lightBlobs : darkBlobs;
}

/// Glass material colours (kit.css light/dark blocks + the `body.vB`
/// sheet-tint overrides). Alpha-bearing colors are token values — widgets
/// must not inline them.
abstract final class QCopyGlassColors {
  // -- Sheet (panel) tint, vB override: a deliberately weak wash so the
  //    aurora shows through the full-bleed window panel. --
  /// Panel tint gradient stops — light (rgba(255,255,255,.20/.07/.14)).
  static const Color panelTintTopLight = Color(0x33FFFFFF);
  static const Color panelTintMidLight = Color(0x12FFFFFF);
  static const Color panelTintBottomLight = Color(0x24FFFFFF);

  /// Panel tint gradient stops — dark (rgba(70,80,110,.22)/rgba(12,14,24,.30)/
  /// rgba(10,12,20,.36)).
  static const Color panelTintTopDark = Color(0x3846506E);
  static const Color panelTintMidDark = Color(0x4D0C0E18);
  static const Color panelTintBottomDark = Color(0x5C0A0C14);

  // -- Overlay (浮层) tint: the much more solid recipe used by menus,
  //    banners, toasts, the search panel and the ⌘K strip content. --
  /// Overlay tint gradient stops — light (rgba(255,255,255,.72/.52/.64)).
  static const Color overlayTintTopLight = Color(0xB8FFFFFF);
  static const Color overlayTintMidLight = Color(0x85FFFFFF);
  static const Color overlayTintBottomLight = Color(0xA3FFFFFF);

  /// Overlay tint gradient stops — dark (rgba(36,42,62,.76)/rgba(14,16,26,.82)/
  /// rgba(12,14,22,.84)).
  static const Color overlayTintTopDark = Color(0xC2242A3E);
  static const Color overlayTintMidDark = Color(0xD10E101A);
  static const Color overlayTintBottomDark = Color(0xD60C0E16);

  // -- Rim / hairlines --
  /// 1px outer rim stroke — light (rgba(15,23,42,.10)).
  static const Color rimLight = Color(0x1A0F172A);

  /// 1px outer rim stroke — dark (rgba(255,255,255,.09)).
  static const Color rimDark = Color(0x17FFFFFF);

  /// Inner rim highlight gradient — light (rgba(255,255,255,1/.62/.50)).
  static const Color rimHighlightTopLight = Color(0xFFFFFFFF);
  static const Color rimHighlightMidLight = Color(0x9EFFFFFF);
  static const Color rimHighlightBottomLight = Color(0x80FFFFFF);

  /// Inner rim highlight gradient — dark (rgba(255,255,255,.66/.26/.34)).
  static const Color rimHighlightTopDark = Color(0xA8FFFFFF);
  static const Color rimHighlightMidDark = Color(0x42FFFFFF);
  static const Color rimHighlightBottomDark = Color(0x57FFFFFF);

  /// Glass hairline (kit `--hair`): light rgba(15,23,42,.12) / dark
  /// rgba(230,235,242,.13).
  static const Color hairLight = Color(0x1F0F172A);
  static const Color hairDark = Color(0x21E6EBF2);

  /// Soft hairline (kit `--hair2`): light rgba(15,23,42,.065) / dark
  /// rgba(230,235,242,.065).
  static const Color hair2Light = Color(0x110F172A);
  static const Color hair2Dark = Color(0x11E6EBF2);

  // -- Glass shadows (kit `--glass-shadow`) --
  /// Shadow — light: 0 12px 30px -8px rgba(15,23,42,.34) + 0 2px 6px rgba(15,23,42,.12).
  static const Color shadowFarLight = Color(0x570F172A);
  static const Color shadowNearLight = Color(0x1F0F172A);

  /// Shadow — dark: 0 16px 36px -10px rgba(0,0,0,.80) + 0 2px 6px rgba(0,0,0,.50).
  static const Color shadowFarDark = Color(0xCC000000);
  static const Color shadowNearDark = Color(0x80000000);

  // -- Bevel (kit `--glass-bevel`) --
  /// Bevel gradient — light (rgba(255,255,255,.40)/.07 → rgba(15,23,42,.04)).
  static const Color bevelTopLight = Color(0x66FFFFFF);
  static const Color bevelUpperLight = Color(0x12FFFFFF);
  static const Color bevelBottomLight = Color(0x0A0F172A);

  /// Bevel gradient — dark (rgba(255,255,255,.20)/.04 → rgba(0,0,0,.12)).
  static const Color bevelTopDark = Color(0x33FFFFFF);
  static const Color bevelUpperDark = Color(0x0AFFFFFF);
  static const Color bevelBottomDark = Color(0x1F000000);

  // -- Washes (kit `--hover` / `--wash` / `--wash2` / `--g2t`) --
  /// Hover wash — light rgba(255,255,255,.42) / dark rgba(255,255,255,.08).
  static const Color hoverLight = Color(0x6BFFFFFF);
  static const Color hoverDark = Color(0x14FFFFFF);

  /// Wash — light rgba(255,255,255,.62) / dark rgba(255,255,255,.08).
  static const Color washLight = Color(0x9EFFFFFF);
  static const Color washDark = Color(0x14FFFFFF);

  /// Weak wash — light rgba(255,255,255,.34) / dark rgba(255,255,255,.045).
  static const Color wash2Light = Color(0x57FFFFFF);
  static const Color wash2Dark = Color(0x0BFFFFFF);

  /// In-glass secondary control fill — light rgba(255,255,255,.46) /
  /// dark rgba(255,255,255,.11).
  static const Color g2FillLight = Color(0x75FFFFFF);
  static const Color g2FillDark = Color(0x1CFFFFFF);

  /// Droplet (selection) fill — light rgba(255,255,255,.88) /
  /// dark rgba(255,255,255,.16).
  static const Color dropletLight = Color(0xE0FFFFFF);
  static const Color dropletDark = Color(0x29FFFFFF);

  // -- Sidebar --
  /// Sidebar tint gradient — light rgba(255,255,255,.2) → rgba(255,255,255,.06).
  static const Color sideTintTopLight = Color(0x33FFFFFF);
  static const Color sideTintBottomLight = Color(0x0FFFFFFF);

  /// Sidebar tint gradient — dark rgba(0,0,0,.2) → rgba(0,0,0,.05).
  static const Color sideTintTopDark = Color(0x33000000);
  static const Color sideTintBottomDark = Color(0x0D000000);

  // -- Title bar (B-final override, both themes) --
  /// Title-bar fill rgba(255,255,255,.04).
  static const Color titlebarFill = Color(0x0AFFFFFF);

  /// Title-bar bottom hairline rgba(255,255,255,.07).
  static const Color titlebarHairline = Color(0x12FFFFFF);

  // -- Window buttons --
  /// Win32 focus-page button hover rgba(255,255,255,.10).
  static const Color winBtnHover = Color(0x1AFFFFFF);

  /// Round close hover fill (kit.css) #E81123.
  static const Color closeHoverKit = Color(0xFFE81123);

  /// Win32 close hover fill (B-final) #E5484D.
  static const Color closeHoverWin32 = Color(0xFFE5484D);

  // -- Chat bubbles (kit `--bubble-in` / out gradient) --
  /// Incoming bubble fill — light rgba(255,255,255,.68).
  static const Color bubbleInLight = Color(0xADFFFFFF);

  /// Incoming bubble fill — dark rgba(255,255,255,.095).
  static const Color bubbleInDark = Color(0x18FFFFFF);

  /// Outgoing bubble gradient — light #3B76F6 → #2563EB.
  static const Color bubbleOutTopLight = Color(0xFF3B76F6);
  static const Color bubbleOutBottomLight = Color(0xFF2563EB);

  /// Card fill (kit `--card`) — light rgba(255,255,255,.5).
  static const Color cardLight = Color(0x80FFFFFF);

  /// Card fill — dark rgba(255,255,255,.06).
  static const Color cardDark = Color(0x0FFFFFFF);

  // -- File-kind hues on glass (kit `--k-*`) --
  /// Document amber — light / dark.
  static const Color kindDocLight = Color(0xFFB45309);
  static const Color kindDocDark = Color(0xFFFBBF24);

  /// Image blue — light / dark.
  static const Color kindImgLight = Color(0xFF2563EB);
  static const Color kindImgDark = Color(0xFF60A5FA);

  /// Text teal — light / dark.
  static const Color kindTxtLight = Color(0xFF0F766E);
  static const Color kindTxtDark = Color(0xFF2DD4BF);

  /// Archive orange — light / dark.
  static const Color kindArcLight = Color(0xFFEA580C);
  static const Color kindArcDark = Color(0xFFFB923C);

  /// Other slate — light / dark.
  static const Color kindOthLight = Color(0xFF64748B);
  static const Color kindOthDark = Color(0xFF94A3B8);
}

/// Glass geometry constants. Every glass widget reads its numbers here;
/// widget code carries no raw values (token iron rule).
abstract final class QCopyGlassDimens {
  /// Desktop window width below which the narrow compact shell applies
  /// (preview 760 档).
  static const double narrowBreakpoint = 900;

  /// Sheet corner radius (clipped by the frameless window corners).
  static const double sheetRadius = 28;

  /// Unified title-bar height (B-final override; kit default was 56).
  static const double titlebarHeight = 48;

  /// Sidebar width (wide window).
  static const double sidebarWidth = 236;

  /// Icon-dock width (narrow window band).
  static const double iconDockWidth = 64;

  /// Deep-blur inner inset for the sheet (kit `.vB .sheet{--rb:120px}`).
  static const double sheetDeepInset = 120;

  /// Deep-blur inner inset for overlay panels (kit `--rb:32px`).
  static const double overlayDeepInset = 32;

  /// Deep-blur inner inset for bar-shaped glass (composer, dock).
  static const double barDeepInset = 17;

  /// Deep-blur inner inset for the files preview float (kit `--rb:28px`).
  static const double previewDeepInset = 28;

  /// Scroll-fade: content is fully transparent this close to a glass edge.
  static const double fadeNear = 40;

  /// Scroll-fade start distance.
  static const double fadeFar = 84;

  /// Chat-stream bottom fade band (vB): 84px full → 40px partial.
  static const double chatFadeFar = 84;
  static const double chatFadeNear = 40;

  // -- Composer (输入舱) --
  /// Composer bar height.
  static const double composerHeight = 56;

  /// Composer corner radius.
  static const double composerRadius = 28;

  /// Composer inset from the pane edges (vB sheet fix).
  static const double composerInset = 12;

  /// Round send / add buttons inside the composer.
  static const double composerRoundButton = 40;

  // -- Window buttons --
  /// Round in-titlebar button (kit `.winbtns .wb`): 30×30 circle.
  static const double titleButtonSize = 30;

  /// Win32 focus-page button (B-final `.vB .fwin .wb`): 46 wide × 48 tall.
  static const double win32ButtonWidth = 46;
  static const double win32ButtonHeight = 48;

  // -- Files preview float --
  /// Preview float width.
  static const double previewWidth = 480;

  /// Preview float insets (vB): right 16 / top 12 / bottom 54.
  static const double previewRightInset = 16;
  static const double previewTopInset = 12;
  static const double previewBottomInset = 54;

  /// Files table scroll right padding while the preview float shows
  /// (kit `.fscroll` 524px; narrow: 24px).
  static const double filesScrollRightPad = 524;
  static const double filesScrollRightPadNarrow = 24;

  /// Files table row height.
  static const double filesRowHeight = 40;

  /// Files status bar height.
  static const double filesStatusHeight = 46;

  // -- Search panel --
  /// Search panel width.
  static const double searchPanelWidth = 600;

  /// Search panel top inset (vB: 66 — below the 48px title bar).
  static const double searchPanelTopInset = 66;

  // -- Chat stream --
  /// Chat message max width.
  static const double chatBubbleMaxWidth = 640;

  /// Chat image-bubble art size.
  static const double chatImageWidth = 300;
  static const double chatImageHeight = 190;

  /// Chat page padding (vB): top 28 / sides 24 / bottom 92.
  static const double chatPaddingTop = 28;
  static const double chatPaddingSide = 24;
  static const double chatPaddingBottom = 92;

  // -- Sidebar rows --
  /// Sidebar nav row height.
  static const double sideNavRowHeight = 36;

  /// Sidebar sub-item height.
  static const double sideSubItemHeight = 30;

  /// Sidebar search field height.
  static const double sideSearchHeight = 34;

  /// Sidebar brand row height.
  static const double sideBrandRowHeight = 40;

  // -- Settings --
  /// Settings grouped-card radius.
  static const double settingsCardRadius = 18;

  /// Settings row min height.
  static const double settingsRowHeight = 44;

  // -- Aurora painter --
  /// Aurora vividness (B-final `vivid: 1.2`).
  static const double auroraVivid = 1.2;

  /// Aurora painter seed base (core.js `7 + pal`).
  static const int auroraSeedBase = 7;
}

/// Glass render recipe constants (kit `.vB` blur / saturation / brightness
/// and the deep-blur pass).
abstract final class QCopyGlassRecipe {
  /// Base blur sigma (kit `--m-blur:10px` for vB).
  static const double blur = 10;

  /// Saturation boost (kit `--m-sat:1.7`).
  static const double saturation = 1.7;

  /// Brightness lift (kit `--m-br:1.04`).
  static const double brightness = 1.04;

  /// Centre deep-blur sigma (kit `--m-deep:34px`).
  static const double deepBlur = 34;

  /// Deep-blur mask feather as a fraction of the inset box edge (kit
  /// `--fe:18%`).
  static const double deepFeather = 0.18;

  /// Pointer shine highlight radii (kit `.gl.shine` 190×120).
  static const double shineRadiusX = 190;
  static const double shineRadiusY = 120;
}

/// Edge-refraction tiers (core.js `LZ` table): [GlassRefractionTier.depth]
/// max bend in logical px, [GlassRefractionTier.band] rim band width,
/// [GlassRefractionTier.pow] falloff. Depths go through [QCopyGlassRefraction.depthFor],
/// which applies the B-final version multiplier ([lensMul], 1.15) weighted
/// by element size (core.js `wt`: small elements taper toward the base
/// depth, large ones take the full multiplied depth, capped at 80% of the
/// smaller side).
abstract final class QCopyGlassRefraction {
  /// B-final version refraction multiplier.
  static const double lensMul = 1.15;

  /// Size-weighting ramp bounds (core.js `(lim - 44) / 200`).
  static const double smallSizeFloor = 44;
  static const double smallSizeCeil = 244;

  /// Displacement cap as a fraction of the smaller side (core.js `≤ lim × 0.8`).
  static const double depthSizeCap = 0.8;

  /// Full-bleed window sheet (D130/band140/pow1.35).
  static const GlassRefractionTier sheet =
      GlassRefractionTier(130, 140, 1.35);

  /// Bar-shaped glass: composer / dock / tab bar (D46/band40/pow1.45).
  static const GlassRefractionTier bar = GlassRefractionTier(46, 40, 1.45);

  /// Floating panel glass: preview float (D70/band64/pow1.5).
  static const GlassRefractionTier preview = GlassRefractionTier(70, 64, 1.5);

  /// Text-bearing overlay panels: search / guide / revoked (D76/band74/pow1.5).
  static const GlassRefractionTier panel = GlassRefractionTier(76, 74, 1.5);

  /// Small popups: menu / banner / toast (D20/band16/pow1.5).
  static const GlassRefractionTier pop = GlassRefractionTier(20, 16, 1.5);

  /// Circular buttons (D36/band30/pow1.5).
  static const GlassRefractionTier circ = GlassRefractionTier(36, 30, 1.5);

  /// Pills / counts (D30/band24/pow1.6).
  static const GlassRefractionTier pill = GlassRefractionTier(30, 24, 1.6);

  /// Weighted depth for a [tier] on an element whose smaller side is [lim].
  static double depthFor(GlassRefractionTier tier, double lim) {
    final base = tier.depth / lensMul;
    final t = ((lim - smallSizeFloor) / (smallSizeCeil - smallSizeFloor))
        .clamp(0.0, 1.0);
    final weighted = base * (1 + (lensMul - 1) * t);
    return weighted.clamp(0.0, lim * depthSizeCap);
  }
}

/// One refraction tier (depth / band / falloff exponent).
class GlassRefractionTier {
  /// Const constructor.
  const GlassRefractionTier(this.depth, this.band, this.pow);

  /// Max bend in logical px (base, before the version multiplier).
  final double depth;

  /// Rim band width the bend lives in.
  final double band;

  /// Falloff curve exponent.
  final double pow;
}

/// Liquid-glass motion: droplet slide & aurora breathing (03-设计规范 §9).
abstract final class QCopyGlassMotion {
  /// Droplet relocation curve (spec: Cubic(0.2, 0.8, 0.2, 1)).
  static const Curve droplet = Cubic(0.2, 0.8, 0.2, 1);

  /// Droplet relocation duration.
  static const Duration dropletMove = Duration(milliseconds: 250);

  /// Aurora breathing loop (extremely slow; AA-4 accepted into scope).
  static const Duration auroraBreath = Duration(seconds: 20);
}
