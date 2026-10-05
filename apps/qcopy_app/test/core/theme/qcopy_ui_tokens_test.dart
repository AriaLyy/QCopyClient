// T-25 (AC-T25-3): Clay Trust light & dark themes plus the mobile-only
// dimension tokens (UI design §1.2) land in the mobile token file. Widgets
// must consume theme/textTheme — nothing hardcodes HEX or font sizes outside
// this single source of truth.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

void main() {
  group('Clay Trust color scheme mapping (design spec §2 / UI §1.3)', () {
    test('light theme maps brand and surface tokens', () {
      final theme = QCopyTheme.lightTheme;
      expect(theme.colorScheme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, QCopyColors.brandLight);
      expect(theme.colorScheme.onSurface, QCopyColors.fgPrimaryLight);
      expect(theme.colorScheme.error, QCopyColors.dangerLight);
      expect(theme.scaffoldBackgroundColor, QCopyColors.bgWindowLight);
    });

    test('dark theme maps brand and surface tokens', () {
      final theme = QCopyTheme.darkTheme;
      expect(theme.colorScheme.brightness, Brightness.dark);
      expect(theme.colorScheme.primary, QCopyColors.brandDark);
      expect(theme.colorScheme.onSurface, QCopyColors.fgPrimaryDark);
      expect(theme.colorScheme.error, QCopyColors.dangerDark);
      expect(theme.scaffoldBackgroundColor, QCopyColors.bgWindowDark);
    });

    test('connection status colors resolve per brightness (spec §2.1)', () {
      expect(
        QCopyTheme.statusColor(
            ConnectionStatusColor.online, Brightness.light),
        QCopyColors.statusOnlineLight,
      );
      expect(
        QCopyTheme.statusColor(
            ConnectionStatusColor.reconnecting, Brightness.dark),
        QCopyColors.statusReconnectingDark,
      );
      expect(
        QCopyTheme.statusColor(
            ConnectionStatusColor.offline, Brightness.light),
        QCopyColors.statusOfflineLight,
      );
    });
  });

  group('mobile type scale (UI §1.2 type-scale-m)', () {
    final themes = {
      'light': QCopyTheme.lightTheme,
      'dark': QCopyTheme.darkTheme,
    };

    for (final entry in themes.entries) {
      final theme = entry.value;

      test('${entry.key} text theme carries type-scale-m sizes', () {
        final textTheme = theme.textTheme;

        // display-sm: 26 / w600
        expect(textTheme.headlineSmall!.fontSize,
            QCopyTypographyCompact.displaySm);
        expect(textTheme.headlineSmall!.fontWeight, FontWeight.w600);

        // title-lg: 22 / w600
        expect(
            textTheme.titleLarge!.fontSize, QCopyTypographyCompact.titleLg);
        expect(textTheme.titleLarge!.fontWeight, FontWeight.w600);

        // title-md: 17 / w600
        expect(
            textTheme.titleMedium!.fontSize, QCopyTypographyCompact.titleMd);
        expect(textTheme.titleMedium!.fontWeight, FontWeight.w600);

        // title-sm: 15 / w600
        expect(
            textTheme.titleSmall!.fontSize, QCopyTypographyCompact.titleSm);
        expect(textTheme.titleSmall!.fontWeight, FontWeight.w600);

        // body-md: 16 / w400, line height 1.5 (spec §11 mobile)
        expect(
            textTheme.bodyMedium!.fontSize, QCopyTypographyCompact.bodyMd);
        expect(textTheme.bodyMedium!.fontWeight, FontWeight.w400);
        expect(textTheme.bodyMedium!.height, 1.5);

        // body-sm: 13 / w400
        expect(
            textTheme.bodySmall!.fontSize, QCopyTypographyCompact.bodySm);
        expect(textTheme.bodySmall!.fontWeight, FontWeight.w400);

        // caption: 12 / w400
        expect(
            textTheme.labelSmall!.fontSize, QCopyTypographyCompact.caption);
        expect(textTheme.labelSmall!.fontWeight, FontWeight.w400);
      });
    }

    test('type-scale-m numeric values match the UI design table', () {
      expect(QCopyTypographyCompact.displaySm, 26);
      expect(QCopyTypographyCompact.titleLg, 22);
      expect(QCopyTypographyCompact.titleMd, 17);
      expect(QCopyTypographyCompact.titleSm, 15);
      expect(QCopyTypographyCompact.bodyMd, 16);
      expect(QCopyTypographyCompact.bodySm, 13);
      expect(QCopyTypographyCompact.caption, 12);
      expect(QCopyTypographyCompact.monoMd, 14);
    });
  });

  group('mobile dimension tokens (UI §1.2 移动端新增)', () {
    test('touch targets meet the 48dp minimum and 8dp gap', () {
      expect(QCopyCompactDimens.touchTargetMin, 48);
      expect(QCopyCompactDimens.touchTargetGap, 8);
    });

    test('status strip is 36dp tall', () {
      expect(QCopyCompactDimens.statusStripHeight, 36);
    });

    test('list item, thumbnail and bottom bar sizes', () {
      expect(QCopyCompactDimens.listItemHeight, 64);
      expect(QCopyCompactDimens.listItemHeightDownloading, 76);
      expect(QCopyCompactDimens.thumbSize, 48);
      expect(QCopyCompactDimens.bottomBarHeight, 64);
      expect(QCopyCompactDimens.chipHeight, 32);
    });

    test('gesture tokens', () {
      expect(QCopyCompactDimens.longPress,
          const Duration(milliseconds: 500));
      expect(QCopyCompactDimens.swipeDismissRatio, 0.4);
      expect(QCopyCompactDimens.pullRefreshTriggerDistance, 72);
      expect(QCopyCompactDimens.pullRefreshMaxDistance, 112);
      expect(QCopyCompactDimens.sheetHandleWidth, 32);
      expect(QCopyCompactDimens.sheetHandleHeight, 4);
    });

    test('primary buttons meet the 48dp touch target (spec §7.2 mobile)',
        () {
      final buttonTheme =
          QCopyTheme.lightTheme.elevatedButtonTheme.style!;
      expect(buttonTheme.minimumSize?.resolve({}), const Size(0, 48));
    });
  });
}
