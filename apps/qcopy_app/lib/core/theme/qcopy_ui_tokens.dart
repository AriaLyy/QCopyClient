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

/// Font family names — Inter primary, JetBrains Mono for monospace contexts.
/// Both families ship as bundled assets (pubspec `fonts:`); weight instances
/// w400/w500(/w600/w700 for Inter) are declared, anything beyond falls back
/// to the nearest declared instance.
abstract final class QCopyTypography {
  /// Primary sans-serif family (MiSans, Latin + CJK in one family),
  /// with platform fallbacks.
  static const String fontFamily = 'MiSans';

  /// Monospace family for fingerprints, host:port, filenames.
  static const String monoFontFamily = 'JetBrains Mono';

  // Desktop type-scale, tuned to the glass-B final kit ladder
  // (docs/design/previews/qcopy-glass-kit.css: 30/17/16/14.5/14/12/11.5/13)
  // with two deliberate holds: caption stays 11 (kit 11.5) and titleSm stays
  // 14 (kit 14.5) — the half-pixel steps overflowed ~44 fixed-width layout
  // contracts (AppBar trailing slots, empty states at constrained panes) for
  // an imperceptible gain. Revisit together with a layout-contract pass.
  // Mobile density lives in QCopyTypographyCompact.
  static const double displaySm = 30;
  static const double bodyMd = 14;
  static const double bodySm = 12;
  static const double caption = 11;
  static const double titleLg = 17;
  static const double titleMd = 16;
  static const double titleSm = 14;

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
  /// display-sm: 26sp / w600 — pairing success heading, empty-state title.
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

  /// Collapsed icon-dock width on the desktop narrow window band (B-final: 64px).
  /// (the 480–899 narrow 档 + the 480–639 gap band).
  static const double railIconWidth = 64;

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
/// Kit `pgin` page transition: a short 10px rise with a fade — never the
/// desktop-default zoom (centre-scale reads gimmicky inside the glass shell).
class QCopyFadeRiseTransitionsBuilder extends PageTransitionsBuilder {
  const QCopyFadeRiseTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: curved.drive(
          Tween<Offset>(begin: const Offset(0, .015), end: Offset.zero),
        ),
        child: child,
      ),
    );
  }
}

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
      // Kit `pgin`: pages rise in with a short fade — never the desktop-default
      // zoom (centre-scale reads gimmicky inside the glass shell).
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.windows: QCopyFadeRiseTransitionsBuilder(),
          TargetPlatform.linux: QCopyFadeRiseTransitionsBuilder(),
          TargetPlatform.macOS: QCopyFadeRiseTransitionsBuilder(),
          TargetPlatform.android: QCopyFadeRiseTransitionsBuilder(),
          TargetPlatform.iOS: QCopyFadeRiseTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor:
          // 液态玻璃 B: desktop surfaces sit INSIDE the glass sheet — their
          // scaffolds must be transparent so the aurora + glass show
          // through. Mobile keeps the solid window colour (zero drift).
          desktop
              ? Colors.transparent
              : (isLight
                  ? QCopyColors.bgWindowLight
                  : QCopyColors.bgWindowDark),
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
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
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
      // 液态玻璃 B: menus read as the overlay tier — a translucent tint +
      // glass shadow (BackdropFilter needs a custom route; the context menu
      // ships one via [showGlassMenu], the generic flyouts approximate here).
      popupMenuTheme: PopupMenuThemeData(
        color: isLight
            ? QCopyGlassColors.overlayTintTopLight
            : QCopyGlassColors.overlayTintTopDark,
        surfaceTintColor: Colors.transparent,
        shadowColor: isLight
            ? QCopyGlassColors.shadowFarLight
            : QCopyGlassColors.shadowFarDark,
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.lg),
          side: BorderSide(
            color:
                isLight ? QCopyGlassColors.rimLight : QCopyGlassColors.rimDark,
          ),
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

  /// 纯色 fill (2026-12-17 用户追加): the plain base for the `solid`
  /// preset / dark mode — a calm neutral, no blobs.
  static const Color solidBaseLight = Color(0xFFF2F4FA);
  static const Color solidBaseDark = Color(0xFF0C0E18);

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

  // -- Default glass tint (kit :root `--glass-tint`) — the tint every
  //    non-sheet glass element (bars / popups / floats) uses. --
  /// Glass tint gradient stops — light (rgba(255,255,255,.34/.19/.30)).
  static const Color glassTintTopLight = Color(0x57FFFFFF);
  static const Color glassTintMidLight = Color(0x30FFFFFF);
  static const Color glassTintBottomLight = Color(0x4DFFFFFF);

  /// Glass tint gradient stops — dark (rgba(118,130,168,.3)/
  /// rgba(12,14,24,.44)/rgba(10,12,20,.52)).
  static const Color glassTintTopDark = Color(0x4D7682A8);
  static const Color glassTintMidDark = Color(0x700C0E18);
  static const Color glassTintBottomDark = Color(0x850A0C14);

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

  /// Selected navigation glyph (kit `--nav-on`) — light `#2563EB`, dark
  /// `#93C5FD`. NOTE the dark value is NOT the theme primary (`#2563EB`):
  /// on the dark droplet the brand blue has no contrast, the kit lifts it
  /// to the pale blue.
  static const Color navOnLight = Color(0xFF2563EB);
  static const Color navOnDark = Color(0xFF93C5FD);

  /// Text on a selected chip (kit `--sel-tx`) — `#0F172A` / `#F1F5F9`.
  static const Color selTxLight = Color(0xFF0F172A);
  static const Color selTxDark = Color(0xFFF1F5F9);

  /// Type token (kit `.tk`): 9px radius, fill = kind colour at 15%.
  static const double typeTokenRadius = 9;
  static const double typeTokenFillAlpha = 0.15;

  /// Favourite star (kit `--fav` `#F59E0B`, both themes).
  static const Color fav = Color(0xFFF59E0B);

  /// Count badge fill (kit `--warn` `#B45309`) — one value for both themes
  /// (the kit declares it at the root and never overrides it for dark).
  static const Color badge = Color(0xFFB45309);

  /// Status dot + its 3px soft ring (kit `.dot` / `.dot.warn` / `.dot.bad`,
  /// the ring at 20% of the disc colour).
  static const Color dotOk = Color(0xFF16A34A);
  static const Color dotOkRing = Color(0x3316A34A);
  static const Color dotWarn = Color(0xFFB45309);
  static const Color dotWarnRing = Color(0x33B45309);
  static const Color dotBad = Color(0xFFDC2626);
  static const Color dotBadRing = Color(0x33DC2626);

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

  /// Files preview float corner radius (kit `.prev{--r:24px}`).
  static const double previewFloatRadius = 24;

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

  /// Composer field label (kit `.cfield`): 14px in the tertiary text colour,
  /// padding 0 8px.
  static const double composerFieldFontSize = 14;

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

  /// Gap between the preview float's left edge and the list column's right
  /// edge (524 − 480 − 16 = 28 in the kit's fixed-width layout).
  static const double previewColGap = 28;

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

  // -- Focus pages (pairing guide / onboarding / revoked) --
  /// Focus card corner radius (kit `.guide{--r:26px}`).
  static const double focusCardRadius = 26;

  /// Settings row min height.
  static const double settingsRowHeight = 44;

  // -- Aurora painter --
  /// Aurora vividness (B-final `vivid: 1.2`).
  static const double auroraVivid = 1.2;

  /// Aurora painter seed base (core.js `7 + pal`).
  static const int auroraSeedBase = 7;

  // -- Mobile shell (FR-3) --
  // Source of truth: the design kit `qcopy-glass-kit.css` — base rules
  // `.mnav` / `.tabbar` / `.tbsearch` / `.composer.mob` plus the
  // `.frame.mobile` overrides (the phone frame insets its round pieces so
  // the window corners cannot clip them). No raw values in widgets.

  /// Top chrome ROW (kit `.frame.mobile .mnav`): a TRANSPARENT row — inset
  /// 18, top 14, height 44, gap 8 — carrying the hub status pill (left), the
  /// centered capsule title and the settings icon circle (right). No search
  /// button here: the bottom-right circle is the ONE search entry
  /// (2026-12-19 用户指令).
  static const double mobileNavInset = 18;
  static const double mobileNavTop = 14;
  static const double mobileNavHeight = 44;
  static const double mobileNavGap = 8;

  /// Hub pill (kit `.hubpill.top`): height 38, radius 19, padding 0 14,
  /// 13px label, 7px dot gap.
  static const double mobileHubPillHeight = 38;
  static const double mobileHubPillRadius = 19;
  static const double mobileHubPillPadH = 14;
  static const double mobileHubPillGap = 7;
  static const double mobileHubPillFontSize = 13;

  /// Status dot (kit `.dot`): 8px disc inside a 3px soft ring.
  static const double mobileStatusDotSize = 8;
  static const double mobileStatusDotRing = 3;

  /// Round glass buttons of the top row (kit `.mcirc`): 44, radius 22 —
  /// the settings icon button at the top right.
  static const double mobileCircleSize = 44;
  static const double mobileCircleRadius = 22;

  /// Capsule title (kit `.mtitle`): 17px, hidden until the page scrolls
  /// past [mobileTitleRevealScroll] (chat / settings always show it).
  static const double mobileTitleFontSize = 17;
  static const double mobileTitleRevealScroll = 44;
  static const Duration mobileTitleFade = Duration(milliseconds: 250);

  /// Large in-content page title (kit `.ltitle`): 34px / 700, padding
  /// 4 / 4 / 12.
  static const double mobileLargeTitleSize = 34;
  static const double mobileLargeTitlePadTop = 4;
  static const double mobileLargeTitlePadBottom = 12;

  /// Bottom tab bar (kit `.tabbar`): left 12, right 72 (the floating search
  /// circle owns the right slot), bottom 12, height 58, radius 29.
  static const double mobileTabBarLeft = 12;
  static const double mobileTabBarRightInset = 72;
  static const double mobileTabBarBottom = 12;
  static const double mobileTabBarHeight = 58;
  static const double mobileTabBarRadius = 29;

  /// Tab bar internals (kit `.tb-in` / `.nbtn` / `.tabbar .sel`): 7px inner
  /// padding, 50px round buttons (r 25), the droplet 4px below the bar top.
  static const double mobileTabBarPadH = 7;
  static const double mobileTabButtonSize = 50;
  static const double mobileTabButtonRadius = 25;
  static const double mobileTabDropletTop = 4;
  static const double mobileTabIconSize = 21;

  /// Queue badge (kit `.nb`): 15px pill, min-width 15, padding 0 4, radius
  /// 8, 9.5px / 600 label, pinned 3px from the button's top-right corner.
  static const double mobileBadgeHeight = 15;
  static const double mobileBadgeMinWidth = 15;
  static const double mobileBadgePadH = 4;
  static const double mobileBadgeRadius = 8;
  static const double mobileBadgeFontSize = 9.5;
  static const double mobileBadgeOffset = 3;

  /// Floating search circle bottom-right (kit `.tbsearch`): 58, radius 29.
  static const double mobileSearchFabSize = 58;
  static const double mobileSearchFabRadius = 29;

  /// Mobile composer (kit `.composer.mob`): left / right 12, bottom 86,
  /// height 52, radius 26.
  static const double mobileComposerInset = 12;
  static const double mobileComposerBottom = 86;
  static const double mobileComposerHeight = 52;
  static const double mobileComposerRadius = 26;

  /// Page content insets (kit `.frame.mobile .pages>*` = 66 / 16 / 96 and
  /// `.chat` = 66 / 14 / 158). The pages scroll FULL-BLEED under the chrome
  /// and reserve these zones inside their own scroll views.
  static const double mobileContentTop = 66;
  static const double mobileContentSide = 16;
  static const double mobileChatSide = 14;
  static const double mobileContentBottom = 96;
  static const double mobileChatBottom = 158;

  /// Queue page inset (kit `.frame.mobile .qpg{padding:124px 14px 96px}`).
  static const double mobileQueueTop = 124;
  static const double mobileQueueSide = 14;

  /// Settings page inset (kit `.frame.mobile .spg{padding:124px 14px 96px}`).
  static const double mobileSettingsTop = 124;
  static const double mobileSettingsSide = 14;

  /// Chat bottom mask (kit `.frame.mobile .chat{mask-image:…}`): opaque
  /// until 178px from the bottom, dimming to 20% at 126px and staying
  /// there — content under the composer and tab bar dims, never vanishes.
  static const double mobileChatFadeFar = 178;
  static const double mobileChatFadeNear = 126;
  static const double mobileChatFadeFloor = 0.2;

  /// Search panel (kit `.g.sp`): radius 22; its field row (`.sp-field`) is
  /// 52 tall, padded 0 14, 10px gaps, 15px text. On the phone (`.frame.mobile
  /// .sp`) it floats full-width minus 14px at top 70 instead of a 600px
  /// centred panel.
  static const double searchPanelRadius = 22;
  static const double searchPanelFieldHeight = 52;
  static const double searchPanelFieldPadH = 14;
  static const double searchPanelFieldGap = 10;
  static const double searchPanelFieldFontSize = 15;
  static const double mobileSearchPanelTop = 70;
  static const double mobileSearchPanelSide = 14;

  /// Settings anchors strip (kit `.manchors`): left / right 14, top 64, 50
  /// tall, radius 24, padding 0 8; its segments (`.seg`): 3px padding, 24px
  /// buttons with 11px side padding and 12px labels, flush with both ends
  /// and evenly spaced in between (`space-between`).
  static const double mobileAnchorsTop = 64;
  static const double mobileAnchorsSide = 14;
  static const double mobileAnchorsHeight = 50;
  static const double mobileAnchorsRadius = 24;
  static const double mobileAnchorsPadH = 8;
  static const double mobileAnchorsSegPad = 3;
  static const double mobileAnchorsSegHeight = 24;
  static const double mobileAnchorsSegPadH = 11;
  static const double mobileAnchorsFontSize = 12;

  /// Text filter chips (kit `.chips` / `.chip`): 24px pills, padding 0 10,
  /// 12px labels, 2px apart, the row padded 3px top and bottom.
  static const double chipHeight = 24;
  static const double chipPadH = 10;
  static const double chipFontSize = 12;
  static const double chipGap = 2;
  static const double chipRowPadV = 3;

  /// Mobile file row (kit `.mrow`): 64px tall, padding 0 8, 12px gaps; a
  /// 40px type token, then a 14.5 / 600 name over a 12px meta line.
  static const double mobileRowHeight = 64;
  static const double mobileRowPadH = 8;
  static const double mobileRowGap = 12;
  static const double mobileRowRadius = 14;
  static const double mobileRowTokenSize = 40;
  static const double mobileRowNameSize = 14.5;
  static const double mobileRowMetaSize = 12;

  /// Mobile files filter strip (kit `.mtool`): padding 0 2px 10px.
  static const double mobileToolPadH = 2;
  static const double mobileToolPadBottom = 10;

  /// Minimum touch target of an in-page control (03 §10: mobile ≥ 48px).
  static const double mobileTouchTarget = 48;

  /// Deep-frost inset of the round / pill pieces (kit `.mcirc{--rb:13px}`).
  static const double mobileCircleDeepInset = 13;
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
  static const GlassRefractionTier sheet = GlassRefractionTier(130, 140, 1.35);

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

  /// Weighted depth for a [tier] on an element whose smaller side is [lim]
  /// (core.js: base depth at small sizes, `depth × lensMul` at full
  /// weight, capped at `lim × 0.8`).
  static double depthFor(GlassRefractionTier tier, double lim) {
    final t = ((lim - smallSizeFloor) / (smallSizeCeil - smallSizeFloor))
        .clamp(0.0, 1.0);
    final weighted = tier.depth * (1 + (lensMul - 1) * t);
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

  /// Chip / tab colour cross-fade (kit `.chip{transition:background .15s,
  /// color .15s}`, `.nbtn{transition:color .15s}`).
  static const Duration chipSelect = Duration(milliseconds: 150);

  /// Aurora breathing loop (extremely slow; AA-4 accepted into scope).
  static const Duration auroraBreath = Duration(seconds: 20);

  /// Aurora breathing sample rate. The 20s cycle moves a fraction of a
  /// pixel per frame, so the backdrop is repainted this many times a second
  /// rather than on every vsync — each repaint also re-blurs every glass
  /// surface over it, so on a 120Hz panel that is a quarter of the work for
  /// a motion no eye can tell apart.
  static const int auroraBreathHz = 30;
}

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

  /// Grain tile side (px) of the pre-rendered noise texture.
  static const int grainTileSize = 128;

  /// Device pixel ratio cap for the cached aurora image.
  static const double dprCap = 2;

  /// Breathing amplitude (fraction of blob radius scale) — extremely slow
  /// pulse so the glass keeps something alive to refract.
  static const double breathAmplitude = 0.012;

  /// Grain overlay-blend alpha (the noise tile is mid-grey jittered; overlay
  /// blend adds the same signed luminance noise core.js ImageData pass does).
  static const double grainOverlayAlpha = 0.35;

  /// Grain tile luminance jitter (±) around mid-grey.
  static const double grainContrast = 20;
}

/// Chat bubble material tokens (B-final kit `.bub` / `.msg.*`).
abstract final class QCopyGlassChat {
  /// Full bubble corner radius (kit 20px).
  static const double bubbleRadius = 20;

  /// Tail-side corner radius (kit 7px).
  static const double bubbleTail = 7;

  /// Bubble inner padding (kit 10px 14px).
  static const double bubblePadX = 14;
  static const double bubblePadY = 10;

  /// Incoming-bubble hairline — light rgba(255,255,255,.75).
  static const Color bubbleInBorderLight = Color(0xC0FFFFFF);

  /// Incoming-bubble hairline — dark rgba(255,255,255,.13).
  static const Color bubbleInBorderDark = Color(0x21FFFFFF);

  /// Incoming-bubble drop shadow — light rgba(15,23,42,.07).
  static const Color bubbleInShadowLight = Color(0x120F172A);

  /// Incoming-bubble drop shadow — dark rgba(0,0,0,.35).
  static const Color bubbleInShadowDark = Color(0x59000000);

  /// Outgoing-bubble shadow — light rgba(37,99,235,.75).
  static const Color bubbleOutShadowLight = Color(0xC02563EB);

  /// Outgoing meta text on the brand gradient — rgba(255,255,255,.8).
  static const Color bubbleOutMetaLight = Color(0xCCFFFFFF);

  /// File-bubble min width (kit `.filebub` 250px).
  static const double fileBubbleMinWidth = 250;

  /// File-bubble radius (kit 18px).
  static const double fileBubbleRadius = 18;
}
