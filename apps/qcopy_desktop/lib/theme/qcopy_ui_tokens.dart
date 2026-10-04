/// Clay Trust design tokens for the QCopy desktop shell.
///
/// Single source of truth for every visual value in the app. All tokens are
/// derived from the QCopy Design Spec (§2 colors, §3 typography, §4 spacing,
/// §5 radius, §6 elevation, §9 motion). Widgets MUST reference these tokens
/// — hardcoding HEX values or magic numbers is forbidden (AC-T16-2).
///
/// Cross-platform consistency: these semantic names are shared across macOS,
/// Windows, and future mobile targets with only density adjustments.
library;

import 'dart:io' show Platform;

import 'package:flutter/material.dart';

// ---------------------------------------------------------------------------
// §2  Color tokens
// ---------------------------------------------------------------------------

/// Semantic color palette for the Clay Trust design system.
///
/// Every color is defined as a static constant paired by light/dark mode.
/// Connect-status colors (green/yellow/red) are the core three-state semantic
/// set mandated by the design spec §2.1 and used identically across all
/// platforms.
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
  static const Color borderSubtleDark = Color(0x1AFFFFFF); // rgba(255,255,255,0.10)

  /// Strong border (input unfocused) — light mode.
  static const Color borderStrongLight = Color(0x2E000000); // rgba(0,0,0,0.18)

  /// Strong border — dark mode.
  static const Color borderStrongDark = Color(0x2EFFFFFF); // rgba(255,255,255,0.18)
}

// ---------------------------------------------------------------------------
// §3  Typography tokens
// ---------------------------------------------------------------------------

/// Font family tokens — Inter everywhere except Windows (Segoe UI, T-46).
abstract final class QCopyTypography {
  /// Primary sans-serif family: Segoe UI on Windows (native system font),
  /// Inter elsewhere, with platform fallbacks.
  static String get fontFamily =>
      Platform.isWindows ? 'Segoe UI' : 'Inter';

  /// Monospace family for fingerprints, host:port, filenames.
  static const String monoFontFamily = 'JetBrains Mono';

  // -- Desktop font-size scale (spec §3.1) --
  /// display-sm: 24sp / w600 — pairing success heading.
  static const double displaySm = 24;

  /// title-lg: 20sp / w600 — settings section title.
  static const double titleLg = 20;

  /// title-md: 16sp / w600 — list item primary, section header.
  static const double titleMd = 16;

  /// title-sm: 14sp / w600 — compact title, badge.
  static const double titleSm = 14;

  /// body-md: 14sp / w400 — default body text.
  static const double bodyMd = 14;

  /// body-sm: 12sp / w400 — secondary description, timestamp.
  static const double bodySm = 12;

  /// caption: 11sp / w400 — tiny labels, counts, shortcut hints.
  static const double caption = 11;

  /// mono-md: 13sp / w500 — fingerprint, filename.
  static const double monoMd = 13;
}

// ---------------------------------------------------------------------------
// §4  Spacing tokens (4px base grid)
// ---------------------------------------------------------------------------

/// Spacing constants on the 4px base grid (spec §4).
///
/// The desktop primary grid unit is 8px; 4px is for micro-adjustments only.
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
  /// Elevation-1 — list item hover, light card.
  static List<BoxShadow> elevation1Light(Brightness _) => [
        const BoxShadow(
          offset: Offset(0, 1),
          blurRadius: 2,
          color: Color(0x0F000000), // rgba(0,0,0,0.06)
        ),
      ];

  /// Elevation-1 — dark mode.
  static List<BoxShadow> elevation1Dark(Brightness _) => [
        const BoxShadow(
          offset: Offset(0, 1),
          blurRadius: 2,
          color: Color(0x66000000), // rgba(0,0,0,0.4)
        ),
      ];

  /// Elevation-2 — popup default, dropdown.
  static List<BoxShadow> elevation2Light(Brightness _) => [
        const BoxShadow(
          offset: Offset(0, 2),
          blurRadius: 6,
          color: Color(0x14000000), // rgba(0,0,0,0.08)
        ),
      ];

  /// Elevation-3 — modal, settings popup.
  static List<BoxShadow> elevation3Light(Brightness _) => [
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
// ThemeData builder — Clay Trust light & dark themes
// ---------------------------------------------------------------------------

/// Builds the Clay Trust [ThemeData] for the QCopy desktop shell.
///
/// Every color and text style flows from [QCopyColors] and
/// [QCopyTypography] — no hardcoded HEX values escape this class.
abstract final class QCopyTheme {
  /// Light-mode Clay Trust theme.
  static ThemeData get lightTheme => _buildTheme(Brightness.light);

  /// Dark-mode Clay Trust theme.
  static ThemeData get darkTheme => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isLight = brightness == Brightness.light;

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: isLight ? QCopyColors.brandLight : QCopyColors.brandDark,
      onPrimary: Colors.white,
      secondary: isLight ? QCopyColors.brandLight : QCopyColors.brandDark,
      onSecondary: Colors.white,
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
      dividerColor:
          isLight ? QCopyColors.borderSubtleLight : QCopyColors.borderSubtleDark,
      fontFamily: QCopyTypography.fontFamily,
      textTheme: _buildTextTheme(isLight),
      appBarTheme: AppBarTheme(
        backgroundColor:
            isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
        foregroundColor:
            isLight ? QCopyColors.fgPrimaryLight : QCopyColors.fgPrimaryDark,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color:
            isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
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
          backgroundColor:
              isLight ? QCopyColors.brandLight : QCopyColors.brandDark,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
          ),
        ),
      ),
    );
  }

  /// Builds the text theme from typography tokens (spec §3.1).
  static TextTheme _buildTextTheme(bool isLight) {
    final fgPrimary =
        isLight ? QCopyColors.fgPrimaryLight : QCopyColors.fgPrimaryDark;
    final fgSecondary =
        isLight ? QCopyColors.fgSecondaryLight : QCopyColors.fgSecondaryDark;
    final fgTertiary =
        isLight ? QCopyColors.fgTertiaryLight : QCopyColors.fgTertiaryDark;

    return TextTheme(
      // display-sm: 24 / w600
      headlineSmall: TextStyle(
        fontSize: QCopyTypography.displaySm,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: fgPrimary,
      ),
      // title-lg: 20 / w600
      titleLarge: TextStyle(
        fontSize: QCopyTypography.titleLg,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: fgPrimary,
      ),
      // title-md: 16 / w600
      titleMedium: TextStyle(
        fontSize: QCopyTypography.titleMd,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: fgPrimary,
      ),
      // title-sm: 14 / w600
      titleSmall: TextStyle(
        fontSize: QCopyTypography.titleSm,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: fgPrimary,
      ),
      // body-md: 14 / w400
      bodyMedium: TextStyle(
        fontSize: QCopyTypography.bodyMd,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: fgPrimary,
      ),
      // body-sm: 12 / w400
      bodySmall: TextStyle(
        fontSize: QCopyTypography.bodySm,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: fgSecondary,
      ),
      // caption: 11 / w400
      labelSmall: TextStyle(
        fontSize: QCopyTypography.caption,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: fgTertiary,
      ),
    );
  }

  /// Returns the status color for a connection state label (spec §2.1).
  ///
  /// Utility for tray/status-badge widgets that need the semantic color pair
  /// resolved to the current brightness.
  static Color statusColor(ConnectionStatusColor status, Brightness brightness) {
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
