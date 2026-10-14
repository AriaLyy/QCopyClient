/// Clay Trust design tokens for the QCopy mobile shell.
///
/// Single source of truth for every visual value in the app, mirroring the
/// desktop token file (design spec §2 colors, §4 spacing, §5 radius,
/// §6 elevation, §9 motion) with the mobile density adjustments defined in
/// the mobile UI design §1.2 (type-scale-m + 移动端新增 dimension tokens).
///
/// Widgets MUST reference these tokens — hardcoding HEX values or magic
/// numbers is forbidden (AC-T25-3). Apps never share the token file across
/// packages (A-ARCH-6); a shared package extraction is deferred.
library;

import 'package:flutter/material.dart';

// ---------------------------------------------------------------------------
// §2  Color tokens (identical semantic values across platforms)
// ---------------------------------------------------------------------------

/// Semantic color palette for the Clay Trust design system.
///
/// Every color is a static constant paired by light/dark mode; connect-status
/// colors are the core three-state semantic set (spec §2.1).
abstract final class QCopyColors {
  // -- Connection status semantic colors (spec §2.1) --
  /// Online / connected — light mode.
  static const Color statusOnlineLight = Color(0xFF22C55E);

  /// Online / connected — dark mode.
  static const Color statusOnlineDark = Color(0xFF4ADE80);

  /// Reconnecting / backoff — light mode.
  static const Color statusReconnectingLight = Color(0xFFEAB308);

  /// Reconnecting / backoff — dark mode.
  static const Color statusReconnectingDark = Color(0xFFFACC15);

  /// Offline / disconnected / error — light mode.
  static const Color statusOfflineLight = Color(0xFFEF4444);

  /// Offline / disconnected / error — dark mode.
  static const Color statusOfflineDark = Color(0xFFF87171);

  // -- Brand & neutral colors (spec §2.2) --
  /// Brand accent (indigo) — light mode.
  static const Color brandLight = Color(0xFF4F46E5);

  /// Brand accent (indigo) — dark mode.
  static const Color brandDark = Color(0xFF818CF8);

  /// Brand container (selected item background) — light mode.
  static const Color brandContainerLight = Color(0xFFEEF2FF);

  /// Brand container (selected item background) — dark mode.
  static const Color brandContainerDark = Color(0xFF312E81);

  /// Foreground primary (main text) — light mode.
  static const Color fgPrimaryLight = Color(0xFF171717);

  /// Foreground primary (main text) — dark mode.
  static const Color fgPrimaryDark = Color(0xFFF5F5F5);

  /// Foreground secondary (description) — light mode.
  static const Color fgSecondaryLight = Color(0xFF525252);

  /// Foreground secondary (description) — dark mode.
  static const Color fgSecondaryDark = Color(0xFFA3A3A3);

  /// Foreground tertiary (timestamp / auxiliary) — shared both modes.
  static const Color fgTertiaryLight = Color(0xFF737373);

  /// Foreground tertiary — dark mode.
  static const Color fgTertiaryDark = Color(0xFF737373);

  /// Foreground disabled — light mode.
  static const Color fgDisabledLight = Color(0xFFA3A3A3);

  /// Foreground disabled — dark mode.
  static const Color fgDisabledDark = Color(0xFF525252);

  /// Window background — light mode.
  static const Color bgWindowLight = Color(0xFFF7F7F7);

  /// Window background — dark mode.
  static const Color bgWindowDark = Color(0xFF1E1E1E);

  /// Surface (cards, list items) — light mode.
  static const Color bgSurfaceLight = Color(0xFFFFFFFF);

  /// Surface (cards, list items) — dark mode.
  static const Color bgSurfaceDark = Color(0xFF2A2A2A);

  /// Elevated surface (popups, menus) — light mode.
  static const Color bgSurfaceElevatedLight = Color(0xFFFFFFFF);

  /// Elevated surface (popups, menus) — dark mode.
  static const Color bgSurfaceElevatedDark = Color(0xFF323232);

  // -- Semantic functional colors (spec §2.3) --
  /// Success (toast, pairing success) — light mode.
  static const Color successLight = Color(0xFF16A34A);

  /// Success — dark mode.
  static const Color successDark = Color(0xFF4ADE80);

  /// Warning (fingerprint mismatch) — light mode.
  static const Color warningLight = Color(0xFFD97706);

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

  /// Info (neutral hint) — light mode.
  static const Color infoLight = Color(0xFF0284C7);

  /// Info — dark mode.
  static const Color infoDark = Color(0xFF38BDF8);

  // -- Border colors (spec §2.2) --
  /// Subtle divider — light mode.
  static const Color borderSubtleLight = Color(0x1A000000); // rgba(0,0,0,0.10)

  /// Subtle divider — dark mode.
  static const Color borderSubtleDark =
      Color(0x1AFFFFFF); // rgba(255,255,255,0.10)

  /// Strong border (input unfocused) — light mode.
  static const Color borderStrongLight = Color(0x2E000000); // rgba(0,0,0,0.18)

  /// Strong border — dark mode.
  static const Color borderStrongDark =
      Color(0x2EFFFFFF); // rgba(255,255,255,0.18)
}

// ---------------------------------------------------------------------------
// §3  Typography tokens — mobile type scale (UI design §1.2 type-scale-m)
// ---------------------------------------------------------------------------

/// Font family names — Inter primary, JetBrains Mono for monospace contexts.
abstract final class QCopyTypography {
  /// Primary sans-serif family (Inter), with platform fallbacks.
  static const String fontFamily = 'Inter';

  /// Monospace family for fingerprints, host:port, filenames.
  static const String monoFontFamily = 'JetBrains Mono';

  // Desktop type-scale (design spec §3.1). Mobile density lives in
  // QCopyTypographyCompact.
  static const double displaySm = 24;
  static const double bodyMd = 14;
  static const double bodySm = 12;
  static const double caption = 11;
  static const double titleLg = 20;
  static const double titleMd = 16;
  static const double titleSm = 14;
  static const double monoMd = 13;
}

/// Mobile font-size scale (`type-scale-m`, UI design §1.2).
///
/// Same token names as the desktop scale (spec §3.1) with mobile density
/// values; body baseline is 16sp (spec §11).
abstract final class QCopyTypographyCompact {
  /// display-sm: 26sp / w600 — pairing success heading, empty-state title.
  static const double displaySm = 26;

  /// title-lg: 22sp / w600 — settings section title.
  static const double titleLg = 22;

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

  /// 16px — large empty-state containers.
  static const double xl = 16.0;

  /// 9999px — status dots, search fields, switch tracks.
  static const double pill = 9999.0;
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
  static List<BoxShadow> elevation2Light([Brightness? brightness]) => [
        const BoxShadow(
          offset: Offset(0, 2),
          blurRadius: 6,
          color: Color(0x14000000), // rgba(0,0,0,0.08)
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
}

// ---------------------------------------------------------------------------
// Pairing-guide layout dimensions
// ---------------------------------------------------------------------------

/// Fixed sizes for the pairing guide wizard surfaces.
///
/// The guide opens in a user-resizable desktop window, so the content column
/// is width-capped and the rails/actions are sized from these tokens rather
/// than per-widget literals.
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

  /// Height of a single TOTP digit cell.
  static const double totpCellHeight = 56;

  /// Width of a single TOTP digit cell.
  static const double totpCellWidth = 48;

  /// Height of the persistent bottom action bar (excluding safe area).
  static const double actionBarHeight = 72;

  /// Diameter of the status glyph on result screens.
  static const double resultGlyphSize = 72;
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
  static const double maxContentWidth = 720;
}

// ---------------------------------------------------------------------------
// ThemeData builder — Clay Trust light & dark themes (mobile density)
// ---------------------------------------------------------------------------

/// Builds the Clay Trust [ThemeData] for the QCopy mobile shell.
///
/// Every color and text style flows from [QCopyColors] and
/// [QCopyTypographyCompact] — no hardcoded HEX values escape this class.
abstract final class QCopyTheme {
  /// Light-mode Clay Trust theme.
  static ThemeData get lightTheme => _buildTheme(Brightness.light);

  /// Dark-mode Clay Trust theme.
  static ThemeData get darkTheme => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    // The dark-mode brand accent is a light indigo (#818CF8); white label text
    // on it lands under 3:1, so dark surfaces flip to the near-black window
    // colour for AA contrast on every primary button.
    final onBrand = isLight ? Colors.white : QCopyColors.bgWindowDark;
    final brand = isLight ? QCopyColors.brandLight : QCopyColors.brandDark;

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: brand,
      onPrimary: onBrand,
      secondary: brand,
      onSecondary: onBrand,
      error: isLight ? QCopyColors.dangerLight : QCopyColors.dangerDark,
      onError: Colors.white,
      surface: isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
      onSurface:
          isLight ? QCopyColors.fgPrimaryLight : QCopyColors.fgPrimaryDark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor:
          isLight ? QCopyColors.bgWindowLight : QCopyColors.bgWindowDark,
      canvasColor:
          isLight ? QCopyColors.bgWindowLight : QCopyColors.bgWindowDark,
      dividerColor: isLight
          ? QCopyColors.borderSubtleLight
          : QCopyColors.borderSubtleDark,
      fontFamily: QCopyTypography.fontFamily,
      textTheme: _buildTextTheme(isLight),
      appBarTheme: AppBarTheme(
        backgroundColor:
            isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
        foregroundColor:
            isLight ? QCopyColors.fgPrimaryLight : QCopyColors.fgPrimaryDark,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: _buildTextTheme(isLight).titleLarge,
      ),
      cardTheme: CardThemeData(
        color: isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.lg),
          side: BorderSide(
            color: isLight
                ? QCopyColors.borderSubtleLight
                : QCopyColors.borderSubtleDark,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor:
            isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          borderSide: BorderSide(
            color: isLight
                ? QCopyColors.borderSubtleLight
                : QCopyColors.borderSubtleDark,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          borderSide: BorderSide(
            color: isLight
                ? QCopyColors.borderStrongLight
                : QCopyColors.borderStrongDark,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          borderSide: BorderSide(
            color: isLight ? QCopyColors.brandLight : QCopyColors.brandDark,
            width: 2,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: brand,
          foregroundColor: onBrand,
          // Primary buttons are 48dp tall on mobile (spec §7.2) to meet the
          // touch-target-min token.
          minimumSize: const Size(0, QCopyCompactDimens.touchTargetMin),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: brand,
          foregroundColor: onBrand,
          minimumSize: const Size(0, QCopyCompactDimens.touchTargetMin),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor:
              isLight ? QCopyColors.fgPrimaryLight : QCopyColors.fgPrimaryDark,
          minimumSize: const Size(0, QCopyCompactDimens.touchTargetMin),
          side: BorderSide(
            color: isLight
                ? QCopyColors.borderStrongLight
                : QCopyColors.borderStrongDark,
          ),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, QCopyCompactDimens.touchTargetMin),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          // 48dp hit area for AppBar icon actions (UI §2.1).
          minimumSize: const Size.square(QCopyCompactDimens.touchTargetMin),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Builds the text theme from the mobile type scale (UI §1.2 type-scale-m).
  static TextTheme _buildTextTheme(bool isLight) {
    final fgPrimary =
        isLight ? QCopyColors.fgPrimaryLight : QCopyColors.fgPrimaryDark;
    final fgSecondary =
        isLight ? QCopyColors.fgSecondaryLight : QCopyColors.fgSecondaryDark;
    final fgTertiary =
        isLight ? QCopyColors.fgTertiaryLight : QCopyColors.fgTertiaryDark;

    return TextTheme(
      // display-sm: 26 / w600
      headlineSmall: TextStyle(
        fontSize: QCopyTypographyCompact.displaySm,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: fgPrimary,
      ),
      // title-lg: 22 / w600
      titleLarge: TextStyle(
        fontSize: QCopyTypographyCompact.titleLg,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: fgPrimary,
      ),
      // title-md: 17 / w600
      titleMedium: TextStyle(
        fontSize: QCopyTypographyCompact.titleMd,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: fgPrimary,
      ),
      // title-sm: 15 / w600
      titleSmall: TextStyle(
        fontSize: QCopyTypographyCompact.titleSm,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: fgPrimary,
      ),
      // body-md: 16 / w400, line height 1.5 (spec §11 mobile)
      bodyMedium: TextStyle(
        fontSize: QCopyTypographyCompact.bodyMd,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: fgPrimary,
      ),
      // body-sm: 13 / w400
      bodySmall: TextStyle(
        fontSize: QCopyTypographyCompact.bodySm,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: fgSecondary,
      ),
      // caption: 12 / w400
      labelSmall: TextStyle(
        fontSize: QCopyTypographyCompact.caption,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: fgTertiary,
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
      return isLight ? QCopyColors.fgSecondaryLight : QCopyColors.fgSecondaryDark;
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
          .withValues(alpha: isLight ? 0.10 : 0.18);
  }
}
