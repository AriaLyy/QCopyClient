/// QCopy design tokens — "Neutral Transit" system (2026-10 redesign).
///
/// Single source of truth for every visual value in the app, mirroring the
/// desktop token file (spec §2 colors, §4 spacing, §5 radius, §6 elevation,
/// §9 motion) with the mobile density adjustments from the mobile UI design
/// §1.2 (type-scale-m + 移动端新增 dimension tokens).
///
/// Design direction (2026-10): functional neutral surfaces + restrained blue
/// accent + file-type colour coding (document blue / image violet / archive
/// orange). Every foreground/background pairing in this file was verified
/// against WCAG 2.1 — body text ≥ 4.5:1, UI glyphs & status dots ≥ 3:1 —
/// in both light and dark mode (see .siyuan_tmp/contrast_audit.py).
///
/// Widgets MUST consume these tokens through [QCopyTheme]'s ColorScheme
/// roles (primaryContainer, surfaceContainerHighest, onSurfaceVariant, …) —
/// hardcoding HEX values or magic numbers is forbidden (AC-T25-3). Every
/// M3 role consumed by widgets is explicitly wired below; none are left to
/// framework fallbacks (framework fallbacks resolve to sibling roles, which
/// is what flattened the pre-2026-10 hierarchy).
///
/// Apps never share the token file across packages (A-ARCH-6); a shared
/// package extraction is deferred.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/domain/usecases/file_clip_kind.dart';

// ---------------------------------------------------------------------------
// §2  Color tokens
// ---------------------------------------------------------------------------

/// Semantic color palette for the QCopy "Neutral Transit" design system.
///
/// Every color is a static constant paired by light/dark mode; connect-status
/// colors are the core three-state semantic set (spec §2.1).
abstract final class QCopyColors {
  // -- Connection status semantic colors (spec §2.1) --
  // Light-mode dots sit directly on the window background and are the only
  // indicator inside the AppBar leading slot, so they clear WCAG 3:1
  // non-text contrast (green-600 / amber-700 / red-500).
  /// Online / connected — light mode.
  static const Color statusOnlineLight = Color(0xFF16A34A);

  /// Online / connected — dark mode.
  static const Color statusOnlineDark = Color(0xFF4ADE80);

  /// Reconnecting / backoff — light mode.
  static const Color statusReconnectingLight = Color(0xFFB45309);

  /// Reconnecting / backoff — dark mode.
  static const Color statusReconnectingDark = Color(0xFFFACC15);

  /// Offline / disconnected / error — light mode.
  static const Color statusOfflineLight = Color(0xFFEF4444);

  /// Offline / disconnected / error — dark mode.
  static const Color statusOfflineDark = Color(0xFFF87171);

  // -- Brand & neutral colors (spec §2.2) --
  /// Brand accent (blue-600) — light mode. White label on it is 5.2:1.
  static const Color brandLight = Color(0xFF2563EB);

  /// Brand accent — dark mode. Same fill as light so CTA contrast against
  /// [Colors.white] is identical in both modes.
  static const Color brandDark = Color(0xFF2563EB);

  /// Brand container (this-device chat bubbles, selection) — light mode.
  static const Color brandContainerLight = Color(0xFFBFDBFE);

  /// Brand container — dark mode.
  static const Color brandContainerDark = Color(0xFF1E3A8A);

  /// Text/icon on [brandContainer] — light mode (8.5:1).
  static const Color onBrandContainerLight = Color(0xFF1E3A8A);

  /// Text/icon on [brandContainer] — dark mode (7.5:1).
  static const Color onBrandContainerDark = Color(0xFFC9DCFF);

  /// Foreground primary (main text) — light mode (17.9:1 on surface).
  static const Color fgPrimaryLight = Color(0xFF0F172A);

  /// Foreground primary — dark mode.
  static const Color fgPrimaryDark = Color(0xFFE6EBF2);

  /// Foreground secondary (description) — light mode (7.6:1).
  static const Color fgSecondaryLight = Color(0xFF475569);

  /// Foreground secondary — dark mode.
  static const Color fgSecondaryDark = Color(0xFF9DA7B4);

  /// Foreground tertiary (timestamp / auxiliary) — light mode (5.1:1 even
  /// on the window background).
  static const Color fgTertiaryLight = Color(0xFF5B6B7E);

  /// Foreground tertiary — dark mode.
  static const Color fgTertiaryDark = Color(0xFF8792A1);

  /// Foreground disabled — light mode. Exempt from contrast requirements.
  static const Color fgDisabledLight = Color(0xFF94A3B8);

  /// Foreground disabled — dark mode.
  static const Color fgDisabledDark = Color(0xFF525D6B);

  /// Window background — light mode.
  static const Color bgWindowLight = Color(0xFFF5F7FA);

  /// Window background — dark mode.
  static const Color bgWindowDark = Color(0xFF0D1117);

  /// Surface (cards, list items) — light mode.
  static const Color bgSurfaceLight = Color(0xFFFFFFFF);

  /// Surface (cards, list items) — dark mode.
  static const Color bgSurfaceDark = Color(0xFF161C24);

  /// Elevated surface (popups, menus, dialogs) — light mode.
  static const Color bgSurfaceElevatedLight = Color(0xFFFFFFFF);

  /// Elevated surface — dark mode.
  static const Color bgSurfaceElevatedDark = Color(0xFF1C242E);

  // -- Surface container ramp (M3 elevation-by-tone) --
  /// Container lowest — light mode.
  static const Color surfaceContainerLowestLight = Color(0xFFFFFFFF);

  /// Container lowest — dark mode.
  static const Color surfaceContainerLowestDark = Color(0xFF10151C);

  /// Container low — light mode.
  static const Color surfaceContainerLowLight = Color(0xFFF8FAFC);

  /// Container low — dark mode.
  static const Color surfaceContainerLowDark = Color(0xFF131922);

  /// Container — light mode.
  static const Color surfaceContainerLight = Color(0xFFF1F5F9);

  /// Container — dark mode.
  static const Color surfaceContainerDark = Color(0xFF1A212B);

  /// Container high (highlight flash, received-bubble alt) — light mode.
  static const Color surfaceContainerHighLight = Color(0xFFE9EEF5);

  /// Container high — dark mode.
  static const Color surfaceContainerHighDark = Color(0xFF1F2833);

  /// Container highest (received chat bubbles) — light mode.
  static const Color surfaceContainerHighestLight = Color(0xFFE2E8F0);

  /// Container highest — dark mode.
  static const Color surfaceContainerHighestDark = Color(0xFF232D3A);

  // -- Inverse surfaces (snackbars, tooltips) --
  /// Inverse surface — light mode.
  static const Color inverseSurfaceLight = Color(0xFF1D2530);

  /// Inverse surface — dark mode.
  static const Color inverseSurfaceDark = Color(0xFFE9EEF5);

  /// On inverse surface — light mode (14.1:1).
  static const Color onInverseSurfaceLight = Color(0xFFF1F5F9);

  /// On inverse surface — dark mode.
  static const Color onInverseSurfaceDark = Color(0xFF1D2530);

  /// Primary action on an inverse surface (snackbar action link).
  static const Color inversePrimaryLight = Color(0xFF93C5FD);

  /// Inverse primary — dark mode.
  static const Color inversePrimaryDark = Color(0xFF1D4ED8);

  // -- Semantic functional colors (spec §2.3) --
  /// Success (toast, pairing success) — light mode. Dark enough for 4.5:1
  /// when used as text on surface.
  static const Color successLight = Color(0xFF15803D);

  /// Success — dark mode.
  static const Color successDark = Color(0xFF4ADE80);

  /// Warning (fingerprint mismatch) — light mode. amber-700 so warning text
  /// also passes 4.5:1, not just the icon.
  static const Color warningLight = Color(0xFFB45309);

  /// Warning — dark mode.
  static const Color warningDark = Color(0xFFFBBF24);

  /// Danger (delete, pairing failure) — light mode.
  static const Color dangerLight = Color(0xFFDC2626);

  /// Danger — dark mode.
  static const Color dangerDark = Color(0xFFF87171);

  /// Danger container (confirm background) — light mode.
  static const Color dangerContainerLight = Color(0xFFFEE2E2);

  /// Danger container — dark mode.
  static const Color dangerContainerDark = Color(0xFF450A0A);

  /// Text on danger container — light mode (8.2:1).
  static const Color onErrorContainerLight = Color(0xFF7F1D1D);

  /// Text on danger container — dark mode.
  static const Color onErrorContainerDark = Color(0xFFFECACA);

  /// Label on a [dangerDark] fill (dark-mode error button) — white would be
  /// 2.1:1 against the light-red fill, this is 6.2:1.
  static const Color onErrorDark = Color(0xFF450A0A);

  /// Info (neutral hint) — light mode. sky-700 for 4.5:1 text.
  static const Color infoLight = Color(0xFF0369A1);

  /// Info — dark mode.
  static const Color infoDark = Color(0xFF38BDF8);

  /// Favorite accent amber, theme-independent (kit `--fav`).
  static const Color favAmber = Color(0xFFF59E0B);

  /// Window-close hover red in the title bar (destructive affordance).
  static const Color windowCloseHover = Color(0xFFE5484D);

  // -- File-type colour coding (2026-10) --
  // Document blue / image violet / archive orange — four distinguishable
  // hues that never collide with the status set (green/amber/red). Paired
  // with the category icon (never colour alone); ≥3:1 as UI glyph on surface.

  /// Documents (pdf / office / text) — light mode.
  static const Color fileTypeDocumentLight = Color(0xFF2563EB);

  /// Documents — dark mode.
  static const Color fileTypeDocumentDark = Color(0xFF60A5FA);

  /// Images — light mode.
  static const Color fileTypeImageLight = Color(0xFF7C3AED);

  /// Images — dark mode.
  static const Color fileTypeImageDark = Color(0xFFA78BFA);

  /// Archives (zip / 7z / tar) — light mode.
  static const Color fileTypeArchiveLight = Color(0xFFEA580C);

  /// Archives — dark mode.
  static const Color fileTypeArchiveDark = Color(0xFFFB923C);

  /// Foreground colour of a file-kind glyph (documents blue / images violet /
  /// archives orange), shared by the file list and the history popup so the
  /// two surfaces never drift apart.
  static Color fileKind(
    Brightness brightness,
    FileClipKind kind,
  ) {
    final isLight = brightness == Brightness.light;
    return switch (kind) {
      FileClipKind.document =>
        isLight ? fileTypeDocumentLight : fileTypeDocumentDark,
      FileClipKind.image => isLight ? fileTypeImageLight : fileTypeImageDark,
      FileClipKind.archive =>
        isLight ? fileTypeArchiveLight : fileTypeArchiveDark,
      FileClipKind.other => isLight ? fgSecondaryLight : fgSecondaryDark,
    };
  }

  // -- Border colors (spec §2.2) --
  /// Subtle divider — light mode.
  static const Color borderSubtleLight = Color(0xFFE4E8EE);

  /// Subtle divider — dark mode.
  static const Color borderSubtleDark = Color(0xFF262E38);

  /// Strong border (input unfocused, 3.4:1 on surface) — light mode.
  static const Color borderStrongLight = Color(0xFF7D8DA1);

  /// Strong border (3.7:1 on surface) — dark mode.
  static const Color borderStrongDark = Color(0xFF6B7684);

  // -- Shell tokens (scheme E, 2026-10) --
  /// Soft accent surface (rail nav selection, pairing card tint) — light
  /// mode. From the preview HTML `--accentSoft #E7EEFD`.
  static const Color accentSoftLight = Color(0xFFE7EEFD);

  /// Soft accent surface — dark mode. Dark counterpart of `--accentSoft`
  /// (single-accent constraint: same hue family, no second accent hue).
  static const Color accentSoftDark = Color(0xFF1E2A45);

  /// Overlay scrim above the page (half-screen preview popup) — light mode.
  /// The preview HTML `--scrim rgba(12,17,24,.42)`.
  static const Color scrimLight = Color(0x6B0C1118);

  /// Overlay scrim — dark mode (deeper for the darker page beneath).
  static const Color scrimDark = Color(0xA60C1118);

  /// Brightness-resolved overlay scrim — the ONE scrim every surface dims
  /// with, so the rail segment and the page segment of the half-screen
  /// popup's mask cannot drift apart.
  static Color scrim(Brightness brightness) =>
      brightness == Brightness.light ? scrimLight : scrimDark;

  /// Backdrop of the image panel itself (preview HTML `.modal` #0E1116): the
  /// picture's letterbox shows this solid, not the page behind it.
  static const Color imageBackdrop = Color(0xFF0E1116);
}

// ---------------------------------------------------------------------------
// §3  Typography tokens — mobile type scale (UI design §1.2 type-scale-m)
// ---------------------------------------------------------------------------

/// Font family names — MiSans primary (Latin + CJK), JetBrains Mono for monospace contexts.
/// Both families ship as bundled assets (pubspec `fonts:`); weight instances
/// w400/w500(/w600/w700 for MiSans) are declared, anything beyond falls back
/// to the nearest declared instance.
abstract final class QCopyTypography {
  /// Primary sans-serif family (MiSans, Latin + CJK in one family),
  /// with platform fallbacks.
  static const String fontFamily = 'MiSans';

  /// Monospace family for fingerprints, host:port, filenames.
  static const String monoFontFamily = 'JetBrains Mono';

  // Desktop type-scale, tuned to the glass-B final kit ladder
  // (docs/design/previews/qcopy-glass-kit.css: 30/17/16/14.5/14/12/11.5/13).
  // Mobile density lives in QCopyTypographyCompact.
  static const double displaySm = 30;
  static const double bodyMd = 14;
  static const double bodySm = 12;
  static const double caption = 11.5;
  static const double titleLg = 17;
  static const double titleMd = 16;
  static const double titleSm = 14.5;

  /// Count badges and tile captions — the kit's smallest text role
  /// (kit badge styles 9.5–11px, unified here).
  static const double badge = 10.5;
  static const double monoMd = 13;
}

/// Mobile font-size scale (`type-scale-m`, UI design §1.2).
///
/// Same token names as the desktop scale (spec §3.1) with mobile density
/// values; body baseline is 16sp (spec §11).
abstract final class QCopyTypographyCompact {
  /// display-sm: 34sp / w600 — mobile large title (kit `.ltitle`).
  static const double displaySm = 34;

  /// title-lg: 17sp / w600 — mobile centered page title (kit `.mtitle`).
  static const double titleLg = 17;

  /// title-md: 17sp / w600 — list item primary, section header.
  static const double titleMd = 17;

  /// title-sm: 15sp / w600 — compact title, badge.
  static const double titleSm = 15;

  /// body-md: 16sp / w400 — default body text (mobile baseline).
  static const double bodyMd = 16;

  /// body-sm: 13sp / w400 — secondary description, timestamp.
  static const double bodySm = 13;

  /// caption: 12sp / w400 — tiny labels, counts.
  static const double caption = 12;

  /// mono-md: 14sp / w500 — fingerprint, filename, host:port.
  static const double monoMd = 14;
}

// ---------------------------------------------------------------------------
// §4  Spacing tokens (4px base grid)
// ---------------------------------------------------------------------------

/// Spacing constants on the 4px base grid (spec §4).
abstract final class QCopySpacing {
  /// 4px — icon-text inner gap, minimum spacing.
  static const double space1 = 4;

  /// 8px — list item inner padding, compact control gap.
  static const double space2 = 8;

  /// 12px — list item row gap, card inner padding.
  static const double space3 = 12;

  /// 16px — card inner padding, section baseline.
  static const double space4 = 16;

  /// 20px — modal inner padding.
  static const double space5 = 20;

  /// 24px — section gap.
  static const double space6 = 24;

  /// 32px — large section gap.
  static const double space8 = 32;

  /// 40px — empty-state icon-to-text gap.
  static const double space10 = 40;
}

// ---------------------------------------------------------------------------
// §5  Radius tokens
// ---------------------------------------------------------------------------

/// Corner radius constants (spec §5).
abstract final class QCopyRadius {
  /// 4px — chips, badges, small labels.
  static const double xs = 4.0;

  /// 8px — buttons, inputs, tooltips.
  static const double sm = 8.0;

  /// 10px — list item selected-state background.
  static const double md = 10.0;

  /// 12px — cards, popups, settings sections, modals.
  static const double lg = 12.0;

  /// 16px — large empty-state containers, bottom sheets.
  static const double xl = 16.0;

  /// 9999px — status dots, search fields, switch tracks.
  static const double pill = 9999.0;
}

// ---------------------------------------------------------------------------
// §5.1  Alpha tokens — the only opacity values widgets may reference
// ---------------------------------------------------------------------------

/// Alpha overlays (style guide §4.3). Widget code must not inline raw alpha
/// numbers; add a token here instead.
abstract final class QCopyAlpha {
  /// 0.08 — tone container fill (light), hover wash, progress track (light).
  static const double faint = 0.08;

  /// 0.12 — tone container fill (dark), progress track (dark), panel badge.
  static const double soft = 0.12;

  /// 0.32 — tone container / badge border.
  static const double border = 0.32;

  /// 0.40 — completed-step accent (rails, ticks).
  static const double accentDim = 0.40;

  /// 0.45 — destructive-action border emphasis.
  static const double strong = 0.45;

  /// 0.80 — done-state glyph tint (kept recognizably accent-colored).
  static const double accentMuted = 0.80;

  /// 0.07 — accent wash (preview HTML `--accentWash rgba(37,99,235,.07)`):
  /// hover over rail items and table rows on shell surfaces.
  static const double wash = 0.07;
}

// ---------------------------------------------------------------------------
// §5.2  Icon size tokens (style guide §5.10)
// ---------------------------------------------------------------------------

/// Icon glyph sizes. Thumbnails / leading visuals are dimension tokens, not
/// icon sizes (see QCopyDesktopDimens / QCopyCompactDimens).
abstract final class QCopyIconSize {
  /// 12px — inside badges.
  static const double xs = 12;

  /// 16px — rows, group headers, inline glyphs.
  static const double sm = 16;

  /// 20px — banners, tile actions, search affixes.
  static const double md = 20;

  /// 24px — list tile leading glyph.
  static const double lg = 24;

  /// 48px — empty / error state hero glyph.
  static const double xl = 48;
}

// ---------------------------------------------------------------------------
// §6  Elevation / shadow tokens (5-level)
// ---------------------------------------------------------------------------

/// Box-shadow definitions for each elevation level (spec §6).
abstract final class QCopyElevation {
  /// Elevation-1 — list item press, light card.
  static List<BoxShadow> elevation1Light() => [
        const BoxShadow(
          offset: Offset(0, 1),
          blurRadius: 2,
          color: Color(0x0F000000), // rgba(0,0,0,0.06)
        ),
      ];

  /// Elevation-1 — dark mode.
  static List<BoxShadow> elevation1Dark() => [
        const BoxShadow(
          offset: Offset(0, 1),
          blurRadius: 2,
          color: Color(0x66000000), // rgba(0,0,0,0.4)
        ),
      ];

  /// Elevation-2 — floating surface default.
  static List<BoxShadow> elevation2([Brightness? brightness]) => [
        BoxShadow(
          offset: const Offset(0, 2),
          blurRadius: 6,
          color: brightness == Brightness.dark
              ? const Color(0x80000000) // rgba(0,0,0,0.5)
              : const Color(0x14000000), // rgba(0,0,0,0.08)
        ),
      ];

  /// Elevation-3 — bottom sheets, dialogs.
  static List<BoxShadow> elevation3Light() => [
        const BoxShadow(
          offset: Offset(0, 8),
          blurRadius: 24,
          color: Color(0x1F000000), // rgba(0,0,0,0.12)
        ),
      ];
}

// ---------------------------------------------------------------------------
// §9  Motion tokens
// ---------------------------------------------------------------------------

/// Animation duration and curve tokens (spec §9).
abstract final class QCopyMotion {
  /// Fast transition — 150ms.
  static const Duration fast = Duration(milliseconds: 150);

  /// Normal transition — 250ms.
  static const Duration normal = Duration(milliseconds: 250);

  /// Slow transition — 400ms.
  static const Duration slow = Duration(milliseconds: 400);

  /// Entry easing (ease-out): cubic-bezier(0.16, 1, 0.3, 1).
  static const Curve easeOut = Cubic(0.16, 1, 0.3, 1);

  /// Exit easing (ease-in): cubic-bezier(0.7, 0, 0.84, 0).
  static const Curve easeIn = Cubic(0.7, 0, 0.84, 0);

  /// Bidirectional easing (ease-in-out): cubic-bezier(0.65, 0, 0.35, 1).
  static const Curve easeInOut = Cubic(0.65, 0, 0.35, 1);

  /// Material standard motion: cubic-bezier(0.2, 0, 0, 1).
  static const Curve standard = Cubic(0.2, 0, 0, 1);

  /// Skeleton shimmer loop (style guide §6).
  static const Duration shimmer = Duration(milliseconds: 1000);

  /// Copy-pulse highlight fade-back (style guide §6).
  static const Duration copyPulse = Duration(milliseconds: 700);

  /// Per-row delay for staggered list entrances (style guide §6).
  static const Duration staggerStep = Duration(milliseconds: 40);

  /// Maximum rows that keep receiving their own stagger slot.
  static const int staggerMaxRows = 8;
}

// ---------------------------------------------------------------------------
// Mobile-only dimension tokens (UI design §1.2 移动端新增)
// ---------------------------------------------------------------------------

/// Mobile density dimensions defined by the mobile UI design §1.2.
abstract final class QCopyCompactDimens {
  /// Minimum hit area for every tappable element (Android M3 recommendation;
  /// above the spec §8 44px floor — icons may render smaller, hit areas may
  /// not).
  static const double touchTargetMin = 48;

  /// Minimum gap between adjacent touch targets.
  static const double touchTargetGap = 8;

  /// Standard list-item height (spec §11).
  static const double listItemHeight = 64;

  /// List-item height while a download progress bar is visible.
  static const double listItemHeightDownloading = 76;

  /// Image thumbnail size (desktop uses 40).
  static const double thumbSize = 48;

  /// Connection status strip height (M-F06).
  static const double statusStripHeight = 36;

  /// File-assistant bottom input bar content height (excludes keyboard inset
  /// and bottom safe area).
  static const double bottomBarHeight = 64;

  /// Filter chip height (M3 FilterChip).
  static const double chipHeight = 32;

  /// Long-press threshold before the context menu opens (M3 standard).
  static const Duration longPress = Duration(milliseconds: 500);

  /// Dismissible dismiss threshold for swipe-to-delete (40% of item width).
  static const double swipeDismissRatio = 0.4;

  /// Pull-to-refresh trigger distance / maximum stretch.
  static const double pullRefreshTriggerDistance = 72;

  /// Maximum pull-to-refresh stretch.
  static const double pullRefreshMaxDistance = 112;

  /// Bottom-sheet drag handle width.
  static const double sheetHandleWidth = 32;

  /// Bottom-sheet drag handle height.
  static const double sheetHandleHeight = 4;

  /// Chat bubble maximum width (2026-10 chat redesign — keeps long clips
  /// from spanning the whole stream).
  static const double bubbleMaxWidth = 280;

  /// Chat image-bubble thumbnail width.
  static const double bubbleImageWidth = 120;

  /// Chat image-bubble thumbnail height.
  static const double bubbleImageHeight = 90;
}

// ---------------------------------------------------------------------------
// Shell dimension tokens (scheme E two-pane frame, 2026-10)
// ---------------------------------------------------------------------------

/// Dimensions of the persistent desktop/tablet shell (preview HTML
/// `qcopy-ui-E-rail.html`): rail widths, nav/search heights, the Ctrl+K
/// summary-panel height ratios and its staging window size.
abstract final class QCopyShellDimens {
  /// Full rail width on the desktop width band (>= 1000).
  static const double railDesktopWidth = 236;

  /// Full rail width on the tablet width band (640–999).
  static const double railTabletWidth = 212;

  /// Collapsed icon-rail width on the desktop narrow-window band (480–639).
  static const double railIconWidth = 72;

  /// Liquid-glass narrow dock width on the <900px band (T-4, UA-2).
  static const double railDockWidth = 64;

  /// Height of the rail's top search field.
  static const double railSearchHeight = 34;

  /// Height of one rail nav item (chat / files / settings).
  static const double railNavItemHeight = 36;

  /// Height of one file-category sub-item under the 文件 tab.
  static const double railSubItemHeight = 30;

  /// Height of the file-category strip the summary panel stages as — the
  /// ⌘K surface pins itself to the screen bottom at full work-area width
  /// (2026-10, Paste 版式), so the WINDOW height IS the panel height.
  static const double historyStripHeight = 320;

  /// Preview panel width — desktop band: half the page (2026-10-25 revision:
  /// it COVERS the list over a scrim, the table no longer yields width).
  static const double previewWidthRatioDesktop = 0.5;

  /// Preview panel width — tablet band (64% overlay + scrim).
  static const double previewWidthRatioTablet = 0.64;

  /// Files-table leading kind chip — F 预览①'s 18px square (the 类型 column is
  /// gone, so this chip is the row's only kind signal).
  static const double fileKindChipSize = 18;

  /// Gap between that chip and the mono filename (F 预览① `.c-name` gap).
  static const double fileKindChipGap = 10;
}

// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
// Desktop dimension tokens (style guide §3 / §5.2)
// ---------------------------------------------------------------------------

/// Desktop-window density dimensions.
abstract final class QCopyDesktopDimens {
  /// Minimum hit area for tappable elements (mouse precision).
  static const double touchTargetMin = 32;

  /// Height of form / guide primary buttons.
  static const double buttonHeight = 40;

  /// Filter chip height.
  static const double chipHeight = 28;

  /// History-popup clip row height (style guide §5.2).
  static const double historyTileHeight = 56;

  /// File row height (style guide §5.2).
  static const double fileTileHeight = 64;

  /// Scroll-advance estimate for one file row (row + possible expansion),
  /// used only for keyboard-driven scroll positioning.
  static const double fileTileScrollAdvance = 72;

  /// Leading file-type icon in a file row.
  static const double fileTileIconSize = 28;

  /// Image thumbnail in a history row.
  static const double historyThumbSize = 40;

  /// Maximum width of the settings column.
  static const double settingsMaxContentWidth = 720;
}

// ---------------------------------------------------------------------------
// Pairing-guide layout dimensions
// ---------------------------------------------------------------------------

/// Window metrics for the pairing guide wizard.
abstract final class QCopyGuideDimens {
  /// Maximum width of the guide content column on wide windows.
  static const double maxContentWidth = 680;

  /// Window content width below which the progress rail collapses to its
  /// compact form.
  static const double railCompactBreakpoint = 520;

  /// Action bar content width below which the buttons stack full-width.
  static const double actionStackBreakpoint = 480;

  /// Leading thumbnail in a discovered-hub row.
  static const double hubThumbSize = 44;

  /// Height of the persistent bottom action bar (excluding safe area).
  static const double actionBarHeight = 72;

  /// Diameter of the status glyph on result screens.
  static const double resultGlyphSize = 72;

  /// Mono digit size in the pairing code input cells (kit `.fpblk`).
  static const double codeDigitSize = 19;
}

// ---------------------------------------------------------------------------
// Settings layout dimensions
// ---------------------------------------------------------------------------

/// Row metrics for the grouped settings list.
abstract final class QCopySettingsDimens {
  /// Minimum height of a settings row (above the 48dp touch floor, since rows
  /// carry two text lines).
  static const double rowMinHeight = 56;

  /// Leading glyph size in a settings row.
  static const double leadingIconSize = 20;

  /// Left inset of a row divider: row padding + leading glyph + gap.
  static const double rowDividerInset =
      QCopySpacing.space4 + leadingIconSize + QCopySpacing.space3;

  /// Maximum width of the settings column on desktop windows.
  static const double maxContentWidth =
      QCopyDesktopDimens.settingsMaxContentWidth;

  // -- Settings redesign 2026-12 (PRD AS-5 / UI doc §1) --
  /// Desktop-band settings row height (mobile keeps the 48dp floor).
  static const double settingsRowHeightDesktop = 44;

  /// Desktop-band settings control height (segmented / switch / buttons).
  static const double settingsControlHeightDesktop = 28;

  /// Anchor chip height on the settings anchor bar.
  static const double anchorChipHeight = 30;

  /// Vertical gap between settings sections.
  static const double sectionHeaderGap = 24;

  /// Connection status dot diameter on an anchor chip.
  static const double anchorStatusDotSize = 7;

  /// Section header glyph block diameter.
  static const double sectionGlyphBlock = 30;
}

// ---------------------------------------------------------------------------
// ThemeData builder — Neutral Transit light & dark themes
// ---------------------------------------------------------------------------

/// Builds the [ThemeData] for the QCopy shell.
///
/// Every M3 ColorScheme role the widgets consume is explicitly wired to a
/// [QCopyColors] token. This is load-bearing: unset roles resolve to their
/// *sibling role* in Flutter (e.g. `primaryContainer → primary`,
/// `onSurfaceVariant → onSurface`), which is what previously rendered
/// this-device bubbles as solid brand blocks and erased the text hierarchy.
///
/// Two densities share every colour and shape token (style guide §3): mobile
/// builds from [QCopyTypographyCompact] (48dp touch floor), the desktop window
/// from [QCopyTypography] (32px hit floor, 40px buttons).
abstract final class QCopyTheme {
  /// Light-mode theme (mobile density).
  static ThemeData get lightTheme => _buildTheme(Brightness.light);

  /// Dark-mode theme (mobile density).
  static ThemeData get darkTheme => _buildTheme(Brightness.dark);

  /// Light-mode theme (desktop density, style guide §3).
  static ThemeData get desktopLightTheme =>
      _buildTheme(Brightness.light, desktop: true);

  /// Dark-mode theme (desktop density, style guide §3).
  static ThemeData get desktopDarkTheme =>
      _buildTheme(Brightness.dark, desktop: true);

  static ThemeData _buildTheme(Brightness brightness, {bool desktop = false}) {
    final isLight = brightness == Brightness.light;

    final fgPrimary =
        isLight ? QCopyColors.fgPrimaryLight : QCopyColors.fgPrimaryDark;
    final fgSecondary =
        isLight ? QCopyColors.fgSecondaryLight : QCopyColors.fgSecondaryDark;
    final fgTertiary =
        isLight ? QCopyColors.fgTertiaryLight : QCopyColors.fgTertiaryDark;
    final brand = isLight ? QCopyColors.brandLight : QCopyColors.brandDark;
    final surface =
        isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark;
    final elevated = isLight
        ? QCopyColors.bgSurfaceElevatedLight
        : QCopyColors.bgSurfaceElevatedDark;
    final borderSubtle =
        isLight ? QCopyColors.borderSubtleLight : QCopyColors.borderSubtleDark;
    final borderStrong =
        isLight ? QCopyColors.borderStrongLight : QCopyColors.borderStrongDark;
    final brandContainer = isLight
        ? QCopyColors.brandContainerLight
        : QCopyColors.brandContainerDark;
    final onBrandContainer = isLight
        ? QCopyColors.onBrandContainerLight
        : QCopyColors.onBrandContainerDark;
    final containerHigh = isLight
        ? QCopyColors.surfaceContainerHighLight
        : QCopyColors.surfaceContainerHighDark;
    final containerHighest = isLight
        ? QCopyColors.surfaceContainerHighestLight
        : QCopyColors.surfaceContainerHighestDark;
    final danger = isLight ? QCopyColors.dangerLight : QCopyColors.dangerDark;

    // Density-dependent metrics (style guide §3).
    final hitTarget = desktop
        ? QCopyDesktopDimens.touchTargetMin
        : QCopyCompactDimens.touchTargetMin;
    final buttonMinHeight =
        desktop ? QCopyDesktopDimens.buttonHeight : hitTarget;
    final tapTarget = desktop
        ? MaterialTapTargetSize.shrinkWrap
        : MaterialTapTargetSize.padded;

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: brand,
      onPrimary: Colors.white,
      primaryContainer: brandContainer,
      onPrimaryContainer: onBrandContainer,
      secondary: brand,
      onSecondary: Colors.white,
      secondaryContainer: containerHigh,
      onSecondaryContainer: fgPrimary,
      error: danger,
      onError: isLight ? Colors.white : QCopyColors.onErrorDark,
      errorContainer: isLight
          ? QCopyColors.dangerContainerLight
          : QCopyColors.dangerContainerDark,
      onErrorContainer: isLight
          ? QCopyColors.onErrorContainerLight
          : QCopyColors.onErrorContainerDark,
      surface: surface,
      onSurface: fgPrimary,
      surfaceContainerLowest: isLight
          ? QCopyColors.surfaceContainerLowestLight
          : QCopyColors.surfaceContainerLowestDark,
      surfaceContainerLow: isLight
          ? QCopyColors.surfaceContainerLowLight
          : QCopyColors.surfaceContainerLowDark,
      surfaceContainer: isLight
          ? QCopyColors.surfaceContainerLight
          : QCopyColors.surfaceContainerDark,
      surfaceContainerHigh: containerHigh,
      surfaceContainerHighest: containerHighest,
      onSurfaceVariant: fgSecondary,
      outline: borderStrong,
      outlineVariant: borderSubtle,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: isLight
          ? QCopyColors.inverseSurfaceLight
          : QCopyColors.inverseSurfaceDark,
      onInverseSurface: isLight
          ? QCopyColors.onInverseSurfaceLight
          : QCopyColors.onInverseSurfaceDark,
      inversePrimary: isLight
          ? QCopyColors.inversePrimaryLight
          : QCopyColors.inversePrimaryDark,
      // Keep elevated surfaces neutral: the M3 default tint is `primary`,
      // which would wash every raised component blue.
      surfaceTint: Colors.transparent,
    );

    final textTheme = _buildTextTheme(isLight, desktop);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor:
          isLight ? QCopyColors.bgWindowLight : QCopyColors.bgWindowDark,
      canvasColor:
          isLight ? QCopyColors.bgWindowLight : QCopyColors.bgWindowDark,
      dividerColor: borderSubtle,
      fontFamily: QCopyTypography.fontFamily,
      textTheme: textTheme,
      iconTheme: IconThemeData(color: fgSecondary),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: fgPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        // Same reason as surfaceTint: no blue wash when content scrolls under.
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.lg),
          side: BorderSide(color: borderSubtle),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: TextStyle(color: fgTertiary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          borderSide: BorderSide(color: borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          borderSide: BorderSide(color: borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          borderSide: BorderSide(color: brand, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          borderSide: BorderSide(color: danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          borderSide: BorderSide(color: danger, width: 2),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: brand,
          foregroundColor: Colors.white,
          disabledBackgroundColor: containerHigh,
          disabledForegroundColor: fgTertiary,
          // 48dp tall on mobile (spec §7.2), 40px on desktop (style guide §5.3).
          minimumSize: Size(0, buttonMinHeight),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: brand,
          foregroundColor: Colors.white,
          disabledBackgroundColor: containerHigh,
          disabledForegroundColor: fgTertiary,
          minimumSize: Size(0, buttonMinHeight),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: fgPrimary,
          minimumSize: Size(0, buttonMinHeight),
          side: BorderSide(color: borderStrong),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: brand,
          // #176: the override must carry the family or TextButton labels
          // silently fall back to the platform font (design contract: MiSans).
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontFamily: QCopyTypography.fontFamily,
          ),
          minimumSize: Size(0, buttonMinHeight),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: Size.square(hitTarget),
          tapTargetSize: tapTarget,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: fgSecondary,
        selectedColor: onBrandContainer,
        selectedTileColor: brandContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.md),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight
            ? QCopyColors.inverseSurfaceLight
            : QCopyColors.inverseSurfaceDark,
        contentTextStyle: TextStyle(
          color: isLight
              ? QCopyColors.onInverseSurfaceLight
              : QCopyColors.onInverseSurfaceDark,
          fontSize: QCopyTypographyCompact.bodySm,
        ),
        actionTextColor: isLight
            ? QCopyColors.inversePrimaryLight
            : QCopyColors.inversePrimaryDark,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: elevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.lg),
        ),
        titleTextStyle: textTheme.titleLarge,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        showDragHandle: true,
        dragHandleColor: Color(0x33808080),
        dragHandleSize: Size(QCopyCompactDimens.sheetHandleWidth,
            QCopyCompactDimens.sheetHandleHeight),
        shape: RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(QCopyRadius.xl)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: elevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.lg),
          side: BorderSide(color: borderSubtle),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: brand,
        linearTrackColor: containerHigh,
        circularTrackColor: containerHigh,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isLight
              ? QCopyColors.inverseSurfaceLight
              : QCopyColors.inverseSurfaceDark,
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
        ),
        textStyle: TextStyle(
          color: isLight
              ? QCopyColors.onInverseSurfaceLight
              : QCopyColors.onInverseSurfaceDark,
          fontSize: QCopyTypographyCompact.caption,
        ),
      ),
    );
  }

  /// Builds the text theme from the density's type scale.
  static TextTheme _buildTextTheme(bool isLight, bool desktop) {
    final displaySm =
        desktop ? QCopyTypography.displaySm : QCopyTypographyCompact.displaySm;
    final titleLg =
        desktop ? QCopyTypography.titleLg : QCopyTypographyCompact.titleLg;
    final titleMd =
        desktop ? QCopyTypography.titleMd : QCopyTypographyCompact.titleMd;
    final titleSm =
        desktop ? QCopyTypography.titleSm : QCopyTypographyCompact.titleSm;
    final bodyMd =
        desktop ? QCopyTypography.bodyMd : QCopyTypographyCompact.bodyMd;
    final bodySm =
        desktop ? QCopyTypography.bodySm : QCopyTypographyCompact.bodySm;
    final caption =
        desktop ? QCopyTypography.caption : QCopyTypographyCompact.caption;

    final fgPrimary =
        isLight ? QCopyColors.fgPrimaryLight : QCopyColors.fgPrimaryDark;
    final fgSecondary =
        isLight ? QCopyColors.fgSecondaryLight : QCopyColors.fgSecondaryDark;
    final fgTertiary =
        isLight ? QCopyColors.fgTertiaryLight : QCopyColors.fgTertiaryDark;

    return TextTheme(
      // display-sm: w600
      headlineSmall: TextStyle(
        fontSize: displaySm,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: fgPrimary,
      ),
      // title-lg: w600
      titleLarge: TextStyle(
        fontSize: titleLg,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: fgPrimary,
      ),
      // title-md: w600
      titleMedium: TextStyle(
        fontSize: titleMd,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: fgPrimary,
      ),
      // title-sm: w600
      titleSmall: TextStyle(
        fontSize: titleSm,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: fgPrimary,
      ),
      // body-lg — long-form reading default (mobile 17 / desktop 16)
      bodyLarge: TextStyle(
        fontSize: titleMd,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: fgPrimary,
      ),
      // body-md: w400, line height 1.5
      bodyMedium: TextStyle(
        fontSize: bodyMd,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: fgPrimary,
      ),
      // body-sm: w400
      bodySmall: TextStyle(
        fontSize: bodySm,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: fgSecondary,
      ),
      // caption: w400
      labelSmall: TextStyle(
        fontSize: caption,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: fgTertiary,
      ),
      // button — CTA labels (mobile 14 / desktop 13)
      labelLarge: TextStyle(
        fontSize: bodySm + 1,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: fgPrimary,
      ),
    );
  }

  /// Returns the status color for a connection state label (spec §2.1).
  static Color statusColor(
      ConnectionStatusColor status, Brightness brightness) {
    final isLight = brightness == Brightness.light;
    switch (status) {
      case ConnectionStatusColor.online:
        return isLight
            ? QCopyColors.statusOnlineLight
            : QCopyColors.statusOnlineDark;
      case ConnectionStatusColor.reconnecting:
        return isLight
            ? QCopyColors.statusReconnectingLight
            : QCopyColors.statusReconnectingDark;
      case ConnectionStatusColor.offline:
        return isLight
            ? QCopyColors.statusOfflineLight
            : QCopyColors.statusOfflineDark;
    }
  }
}

/// Semantic enum for connection-status color resolution (spec §2.1).
enum ConnectionStatusColor { online, reconnecting, offline }

// ---------------------------------------------------------------------------
// Semantic tone vocabulary
// ---------------------------------------------------------------------------

/// Accent tone for informational surfaces (banners, status cards, settings
/// rows). Tone is always paired with an icon or text — never colour alone.
enum QCopyTone { neutral, brand, info, success, warning, danger }

/// Foreground colour for a [QCopyTone] in the given brightness.
Color qcopyToneColor(QCopyTone tone, Brightness brightness) {
  final isLight = brightness == Brightness.light;
  switch (tone) {
    case QCopyTone.neutral:
      return isLight
          ? QCopyColors.fgSecondaryLight
          : QCopyColors.fgSecondaryDark;
    case QCopyTone.brand:
      return isLight ? QCopyColors.brandLight : QCopyColors.brandDark;
    case QCopyTone.info:
      return isLight ? QCopyColors.infoLight : QCopyColors.infoDark;
    case QCopyTone.success:
      return isLight ? QCopyColors.successLight : QCopyColors.successDark;
    case QCopyTone.warning:
      return isLight ? QCopyColors.warningLight : QCopyColors.warningDark;
    case QCopyTone.danger:
      return isLight ? QCopyColors.dangerLight : QCopyColors.dangerDark;
  }
}

/// Container colour for a [QCopyTone] — brand/danger use their dedicated
/// containers, the rest a low-alpha tint of the accent.
Color qcopyToneContainer(QCopyTone tone, Brightness brightness) {
  final isLight = brightness == Brightness.light;
  switch (tone) {
    case QCopyTone.neutral:
      return isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark;
    case QCopyTone.brand:
      return isLight
          ? QCopyColors.brandContainerLight
          : QCopyColors.brandContainerDark;
    case QCopyTone.danger:
      return isLight
          ? QCopyColors.dangerContainerLight
          : QCopyColors.dangerContainerDark;
    case QCopyTone.info:
    case QCopyTone.success:
    case QCopyTone.warning:
      return qcopyToneColor(tone, brightness)
          .withValues(alpha: isLight ? QCopyAlpha.faint : QCopyAlpha.soft);
  }
}

// ---------------------------------------------------------------------------
// Liquid Glass (plan B) tokens — design spec docs/design/ui-glass-b-2026-12/03
// Values mirror the approved HTML preview (qcopy-glass-B-sheet.html).
// ---------------------------------------------------------------------------

/// Colour + shape tokens for the glass material family. The material spec
/// (`core/glass/glass_material.dart`) resolves these per recipe; widgets never
/// reference the raw values directly (token iron rule).
abstract final class QCopyGlassTokens {
  // -- Frost & tint stops: [top, mid, base] gradient stops per brightness. --

  /// Main panel tint (sheet) — light mode.
  static const List<Color> panelTintLight = [
    Color(0x33FFFFFF), // .20
    Color(0x12FFFFFF), // .07
    Color(0x24FFFFFF), // .14
  ];

  /// Main panel tint — dark mode.
  static const List<Color> panelTintDark = [
    Color(0x3846506E), // rgba(70,80,110,.22)
    Color(0x4D0C0E18), // rgba(12,14,24,.30)
    Color(0x5C0A0C14), // rgba(10,12,20,.36)
  ];

  /// Overlay tint (menus, banners, search, share sheet) — light mode.
  static const List<Color> overlayTintLight = [
    Color(0xB8FFFFFF), // .72
    Color(0x85FFFFFF), // .52
    Color(0xA3FFFFFF), // .64
  ];

  /// Overlay tint — dark mode.
  static const List<Color> overlayTintDark = [
    Color(0xC2242A3E), // rgba(36,42,62,.76)
    Color(0xD10E101A), // rgba(14,16,26,.82)
    Color(0xD60C0E16), // rgba(12,14,22,.84)
  ];

  /// 1px rim highlight stroke per brightness.
  static const Color rimLight = Color(0x1A0F172A); // rgba(15,23,42,.10)
  static const Color rimDark = Color(0x17FFFFFF); // rgba(255,255,255,.09)

  /// Glass shadow layers per brightness.
  static final List<BoxShadow> shadowLight = [
    BoxShadow(
      offset: const Offset(0, 12),
      blurRadius: 30,
      spreadRadius: -8,
      color: const Color(0xFF0F172A).withValues(alpha: .34),
    ),
    const BoxShadow(
      offset: Offset(0, 2),
      blurRadius: 6,
      color: Color(0x1F0F172A), // rgba(15,23,42,.12)
    ),
  ];
  static final List<BoxShadow> shadowDark = [
    BoxShadow(
      offset: const Offset(0, 16),
      blurRadius: 36,
      spreadRadius: -10,
      color: const Color(0xFF000000).withValues(alpha: .80),
    ),
    const BoxShadow(
      offset: Offset(0, 2),
      blurRadius: 6,
      color: Color(0x80000000), // rgba(0,0,0,.50)
    ),
  ];

  /// Glass radii (design spec §5).
  static const double radiusPanelDesktop = 28;
  static const double radiusPanelMobileTop = 24;
  static const double radiusBar = 22;
  static const double radiusSheetMobile = 30;
  static const double radiusOverlay = 16;

  /// Background insets around the desktop panel / mobile share sheet (§4).
  static const double panelInsetDesktop = 12;
  static const double panelInsetMobile = 8;

  /// Aurora background palettes keyed by preset; `false` = light, `true` = dark.
  static const Map<GlassPreset, Map<bool, (Color, List<Color>)>> auroraBases =
    {
      GlassPreset.auroraDawn: {
        false: (Color(0xFFF2F4FA),
            [Color(0xFF9FC2FF), Color(0xFFFFC7A3), Color(0xFF9FE3C0), Color(0xFFC9BEFF)]),
        true: (Color(0xFF060912),
            [Color(0xFF1E5BFF), Color(0xFF0C8A9C), Color(0xFF6A2BD0), Color(0xFFB3265E)]),
      },
      GlassPreset.tundra: {
        false: (Color(0xFFF2F5F1),
            [Color(0xFF8FD9B4), Color(0xFFB9E38E), Color(0xFF8FD3D8), Color(0xFFEDE39A)]),
        true: (Color(0xFF060A09),
            [Color(0xFF0B8A66), Color(0xFF3E8A1E), Color(0xFF0A7E86), Color(0xFF7A7A12)]),
      },
      GlassPreset.dusk: {
        false: (Color(0xFFF8F4F1),
            [Color(0xFFFFB89C), Color(0xFFF9B4CC), Color(0xFFBDB0FF), Color(0xFFFFD98A)]),
        true: (Color(0xFF0C090F),
            [Color(0xFFB32A52), Color(0xFF6E2AA0), Color(0xFFA85A1E), Color(0xFF2438A8)]),
      },
      GlassPreset.ink: {
        false: (Color(0xFFF3F4F6),
            [Color(0xFFC5CAD5), Color(0xFFDBDFE7), Color(0xFFBFC6D2), Color(0xFFE2E5EB)]),
        true: (Color(0xFF07080B),
            [Color(0xFF3A3F4B), Color(0xFF2A2E38), Color(0xFF404550), Color(0xFF32363F)]),
      },
    };
}
