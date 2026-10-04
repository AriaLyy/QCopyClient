// T-16 AC-T16-2: Clay Trust theme tokens align with design spec §2-§9.
// Verifies every token value matches the spec — the single source of truth
// for colors, typography, spacing, radius, elevation, and motion.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';

void main() {
  group('QCopyColorTokens — design spec §2 (AC-T16-2)', () {
    test('connection status semantic colors match spec §2.1 light mode', () {
      expect(QCopyColors.statusOnlineLight, const Color(0xFF22C55E));
      expect(QCopyColors.statusReconnectingLight, const Color(0xFFEAB308));
      expect(QCopyColors.statusOfflineLight, const Color(0xFFEF4444));
    });

    test('connection status semantic colors match spec §2.1 dark mode', () {
      expect(QCopyColors.statusOnlineDark, const Color(0xFF4ADE80));
      expect(QCopyColors.statusReconnectingDark, const Color(0xFFFACC15));
      expect(QCopyColors.statusOfflineDark, const Color(0xFFF87171));
    });

    test('brand and neutral colors match spec §2.2 light mode', () {
      expect(QCopyColors.brandLight, const Color(0xFF4F46E5));
      expect(QCopyColors.brandContainerLight, const Color(0xFFEEF2FF));
      expect(QCopyColors.fgPrimaryLight, const Color(0xFF171717));
      expect(QCopyColors.fgSecondaryLight, const Color(0xFF525252));
      expect(QCopyColors.fgTertiaryLight, const Color(0xFF737373));
      expect(QCopyColors.fgDisabledLight, const Color(0xFFA3A3A3));
      expect(QCopyColors.bgWindowLight, const Color(0xFFF7F7F7));
      expect(QCopyColors.bgSurfaceLight, const Color(0xFFFFFFFF));
    });

    test('brand and neutral colors match spec §2.2 dark mode', () {
      expect(QCopyColors.brandDark, const Color(0xFF818CF8));
      expect(QCopyColors.brandContainerDark, const Color(0xFF312E81));
      expect(QCopyColors.fgPrimaryDark, const Color(0xFFF5F5F5));
      expect(QCopyColors.fgSecondaryDark, const Color(0xFFA3A3A3));
      expect(QCopyColors.bgWindowDark, const Color(0xFF1E1E1E));
      expect(QCopyColors.bgSurfaceDark, const Color(0xFF2A2A2A));
    });

    test('semantic functional colors match spec §2.3', () {
      expect(QCopyColors.successLight, const Color(0xFF16A34A));
      expect(QCopyColors.warningLight, const Color(0xFFD97706));
      expect(QCopyColors.dangerLight, const Color(0xFFDC2626));
      expect(QCopyColors.infoLight, const Color(0xFF0284C7));
    });
  });

  group('QCopySpacing — design spec §4 (4px grid)', () {
    test('spacing tokens match spec px values', () {
      expect(QCopySpacing.space1, 4);
      expect(QCopySpacing.space2, 8);
      expect(QCopySpacing.space3, 12);
      expect(QCopySpacing.space4, 16);
      expect(QCopySpacing.space5, 20);
      expect(QCopySpacing.space6, 24);
      expect(QCopySpacing.space8, 32);
      expect(QCopySpacing.space10, 40);
    });
  });

  group('QCopyRadius — design spec §5', () {
    test('radius tokens match spec px values', () {
      expect(QCopyRadius.xs, 4.0);
      expect(QCopyRadius.sm, 8.0);
      expect(QCopyRadius.md, 10.0);
      expect(QCopyRadius.lg, 12.0);
      expect(QCopyRadius.xl, 16.0);
      expect(QCopyRadius.pill, 9999.0);
    });
  });

  group('QCopyMotion — design spec §9', () {
    test('duration tokens match spec', () {
      expect(QCopyMotion.fast, const Duration(milliseconds: 150));
      expect(QCopyMotion.normal, const Duration(milliseconds: 250));
      expect(QCopyMotion.slow, const Duration(milliseconds: 400));
    });
  });

  group('QCopyTheme — Clay Trust ThemeData builder (AC-T16-2)', () {
    test('light theme uses brand color as primary seed', () {
      final theme = QCopyTheme.lightTheme;
      expect(theme.useMaterial3, isTrue);
      // The seed/primary should resolve to the brand indigo.
      expect(theme.colorScheme.primary, QCopyColors.brandLight);
    });

    test('dark theme uses brand color as primary seed', () {
      final theme = QCopyTheme.darkTheme;
      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.primary, QCopyColors.brandDark);
    });

    test('light theme surface matches token', () {
      final theme = QCopyTheme.lightTheme;
      expect(theme.colorScheme.surface, QCopyColors.bgSurfaceLight);
    });

    test('textTheme is populated (no null style families)', () {
      final theme = QCopyTheme.lightTheme;
      // Key text styles should be non-null (token-driven).
      expect(theme.textTheme.titleMedium, isNotNull);
      expect(theme.textTheme.bodyMedium, isNotNull);
      expect(theme.textTheme.bodySmall, isNotNull);
      expect(theme.textTheme.titleSmall, isNotNull);
      expect(theme.textTheme.headlineSmall, isNotNull);
    });
  });
  group('QCopyTypography.fontFamily (T-46 platform-aware)', () {
    test('Windows host resolves Segoe UI, others resolve Inter', () {
      final expected = Platform.isWindows ? 'Segoe UI' : 'Inter';
      expect(QCopyTypography.fontFamily, expected);
    });
  });
}
