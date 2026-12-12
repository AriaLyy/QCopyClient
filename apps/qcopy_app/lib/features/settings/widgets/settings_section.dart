// Settings section vocabulary for the redesigned page (2026-12, 方案 B).
//
// One section = a header (30px accentSoft glyph block + title + right-aligned
// subtitle) above one merged card of rows. The card carries the surface/
// borderSubtle/elevation1 treatment with a 14px radius (UI 门 2026-12-12 假设①:
// 统一 14，样式规范 §11.3 修订时同步). Rows/dividers inside the card stay with
// the existing SettingsTile vocabulary; inter-section spacing is the caller's
// job via QCopySettingsDimens.sectionHeaderGap.

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Header glyph block diameter (UI doc §5: 30px accentSoft block).
const double kSectionGlyphBlock = 30;

/// A settings section: header + one merged card of rows.
class SettingsSection extends StatelessWidget {
  /// Constructs the section.
  const SettingsSection({
    required this.icon,
    required this.title,
    required this.children,
    this.subtitle,
    super.key,
  });

  /// Header glyph (tinted brand on the accentSoft block).
  final IconData icon;

  /// Section title (连接 / 偏好 / 桌面 / 关于).
  final String title;

  /// Right-aligned secondary line on the header (状态 · 中枢 · 信任 …).
  final String? subtitle;

  /// Rows inside the merged card; dividers are inserted between them.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final border = isLight
        ? QCopyColors.borderSubtleLight
        : QCopyColors.borderSubtleDark;
    final surface = isLight
        ? QCopyColors.bgSurfaceLight
        : QCopyColors.bgSurfaceDark;
    final accent = isLight ? QCopyColors.brandLight : QCopyColors.brandDark;
    final softAccent =
        isLight ? QCopyColors.accentSoftLight : QCopyColors.accentSoftDark;
    final tertiary =
        isLight ? QCopyColors.fgTertiaryLight : QCopyColors.fgTertiaryDark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: QCopySpacing.space1,
            bottom: QCopySpacing.space2 + 2,
          ),
          child: Row(
            children: [
              Container(
                width: kSectionGlyphBlock,
                height: kSectionGlyphBlock,
                decoration: BoxDecoration(
                  color: softAccent,
                  borderRadius: BorderRadius.circular(QCopyRadius.sm + 1),
                ),
                child: Icon(icon, size: QCopyIconSize.sm, color: accent),
              ),
              const SizedBox(width: QCopySpacing.space2 + 2),
              Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
              // Flexible, not bare: the subtitle yields under width pressure
              // (test-font glyphs are square-wide; a real device never gets
              // this narrow) instead of pushing the header row over.
              if (subtitle != null)
                Flexible(
                  child: Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: tertiary),
                  ),
                ),
            ],
          ),
        ),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
            boxShadow: isLight
                ? QCopyElevation.elevation1Light()
                : QCopyElevation.elevation1Dark(),
          ),
          padding: const EdgeInsets.symmetric(vertical: QCopySpacing.space1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: QCopySettingsDimens.rowDividerInset,
                    color: border,
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A keyboard-combination key cap (快捷键行的 Ctrl K 样式).
class SettingsKbd extends StatelessWidget {
  /// Constructs the key-cap row; [combo] are rendered as separate caps.
  const SettingsKbd({required this.combo, super.key});

  /// Key names in press order (e.g. const ['Ctrl', 'K']).
  final List<String> combo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final border = isLight
        ? QCopyColors.borderStrongLight
        : QCopyColors.borderStrongDark;
    final container = isLight
        ? QCopyColors.surfaceContainerLight
        : QCopyColors.surfaceContainerDark;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < combo.length; i++) ...[
          if (i > 0) const SizedBox(width: QCopySpacing.space1),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space2,
              vertical: QCopySpacing.space1 - 2,
            ),
            decoration: BoxDecoration(
              color: container,
              borderRadius: BorderRadius.circular(QCopyRadius.xs),
              border: Border(
                bottom: BorderSide(color: border, width: 2),
                top: BorderSide(color: border.withValues(alpha: .5)),
                left: BorderSide(color: border.withValues(alpha: .5)),
                right: BorderSide(color: border.withValues(alpha: .5)),
              ),
            ),
            child: Text(
              combo[i],
              style: theme.textTheme.labelSmall?.copyWith(
                fontFamily: QCopyTypography.monoFontFamily,
                color: isLight
                    ? QCopyColors.fgSecondaryLight
                    : QCopyColors.fgSecondaryDark,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
