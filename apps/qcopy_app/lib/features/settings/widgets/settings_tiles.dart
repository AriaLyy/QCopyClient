// Grouped-list vocabulary for the settings page.
//
// One settings group = an icon + title above a single card of rows; rows carry
// a leading glyph, title, optional helper line and a trailing control, and are
// separated by inset dividers inside the card. Every section composes these
// widgets so the groups read as one list instead of six look-alike boxes, and
// so a control (switch / segmented button / field / value chip) always sits in
// the same place.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Whether the settings surface renders in the COMPACT band (window <480 —
/// the phone band). Band signal = the shell narrow breakpoint, mirroring the
/// shell mode resolution (arch §3.2); the desktop band derives its row/control
/// density tokens from it.
bool qcopySettingsCompactBand(BuildContext context) =>
    MediaQuery.sizeOf(context).width < kQCopyShellNarrowBreakpoint;

/// The band-aware height box for in-row controls (segmented buttons): the
/// desktop band compresses the control into [QCopySettingsDimens]
/// `.settingsControlHeightDesktop` (28), the compact band passes the control
/// through at its natural 48dp-friendly height.
class SettingsControlBox extends StatelessWidget {
  /// Constructs the box.
  const SettingsControlBox({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (qcopySettingsCompactBand(context)) return child;
    return SizedBox(
      height: QCopySettingsDimens.settingsControlHeightDesktop,
      child: child,
    );
  }
}

/// A settings group: header, one card of rows, optional footnote.
class SettingsGroup extends StatelessWidget {
  /// Constructs a group.
  const SettingsGroup({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.footer,
  });

  /// Group glyph, tinted with the accent to make the list scannable.
  final IconData icon;

  /// Group title (中枢 / 信任 / 通知 / 外观与语言 …).
  final String title;

  /// Rows inside the card; dividers are inserted between them.
  final List<Widget> children;

  /// Persistent helper note under the card.
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: QCopySpacing.space2,
            bottom: QCopySpacing.space2,
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: QCopyIconSize.sm,
                  color: qcopyToneColor(QCopyTone.brand, theme.brightness)),
              const SizedBox(width: QCopySpacing.space2),
              // English group titles are long enough to wrap on a narrow
              // phone, so the label must be able to claim the remaining width.
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            ],
          ),
        ),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: isLight
                ? QCopyColors.bgSurfaceLight
                : QCopyColors.bgSurfaceDark,
            borderRadius: BorderRadius.circular(QCopyRadius.lg),
            border: Border.all(
              color: isLight
                  ? QCopyColors.borderSubtleLight
                  : QCopyColors.borderSubtleDark,
            ),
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
                    color: isLight
                        ? QCopyColors.borderSubtleLight
                        : QCopyColors.borderSubtleDark,
                  ),
                children[i],
              ],
            ],
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.only(
              left: QCopySpacing.space2,
              top: QCopySpacing.space2,
            ),
            child: Text(
              footer!,
              style: theme.textTheme.labelSmall,
            ),
          ),
      ],
    );
  }
}

/// One row inside a [SettingsGroup].
///
/// Give it a [trailing] control, an [onTap] (which adds the chevron and the
/// button semantics), or a [child] block for rows that own a wider control.
class SettingsTile extends StatelessWidget {
  /// Constructs a row.
  const SettingsTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconTone = QCopyTone.neutral,
    this.tone = QCopyTone.neutral,
    this.trailing,
    this.onTap,
    this.child,
    this.selected = false,
  });

  final String title;

  /// Secondary line under the title — put the "why", not the "what", here.
  final String? subtitle;

  final IconData? icon;
  final QCopyTone iconTone;

  /// Accent for the title; [QCopyTone.danger] marks destructive rows.
  final QCopyTone tone;

  final Widget? trailing;

  /// Makes the whole row tappable (settings navigation, not a button label).
  final VoidCallback? onTap;

  /// Full-width control block under the title row.
  final Widget? child;

  /// Marks a picked row (language list) for assistive technology.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final titleColor = tone == QCopyTone.neutral
        ? theme.colorScheme.onSurface
        : qcopyToneColor(tone, theme.brightness);

    final header = Row(
      crossAxisAlignment:
          child == null ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          SizedBox(
            width: QCopySettingsDimens.leadingIconSize,
            child: Center(
              child: Icon(
                icon,
                size: QCopySettingsDimens.leadingIconSize,
                color: qcopyToneColor(iconTone, theme.brightness),
              ),
            ),
          ),
          const SizedBox(width: QCopySpacing.space3),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: titleColor,
                  fontWeight:
                      tone == QCopyTone.neutral ? null : FontWeight.w600,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: QCopySpacing.space3),
          trailing!,
        ],
        if (onTap != null)
          Icon(
            Icons.chevron_right,
            size: QCopyIconSize.md,
            color: isLight
                ? QCopyColors.fgTertiaryLight
                : QCopyColors.fgTertiaryDark,
          ),
      ],
    );

    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space3,
      ),
      child: ConstrainedBox(
        // Density contract (PRD AS-5 / AC-T4-1): the desktop band (window
        // ≥480) sits on the 44 token; the compact band keeps the 56 floor so
        // the 48dp touch target survives.
        constraints: BoxConstraints(
          minHeight: qcopySettingsCompactBand(context)
              ? QCopySettingsDimens.rowMinHeight
              : QCopySettingsDimens.settingsRowHeightDesktop,
        ),
        child: child == null
            ? header
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: QCopySpacing.space3),
                  child!,
                ],
              ),
      ),
    );

    if (onTap == null) return content;
    // No explicit label: the row's own Text children are the label, so adding
    // one here would make a screen reader read the title twice.
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(QCopyRadius.lg),
        child: content,
      ),
    );
  }
}

/// Monospace value in a tinted container, with an optional copy action.
class SettingsValueChip extends StatelessWidget {
  /// Constructs the chip.
  const SettingsValueChip({
    super.key,
    required this.value,
    this.onCopy,
    this.copyTooltip,
    this.selectable = false,
  });

  final String value;
  final VoidCallback? onCopy;
  final String? copyTooltip;

  /// Allows text selection on desktop; the copy button stays as the
  /// keyboard-free path.
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;

    final text = TextStyle(
      fontFamily: QCopyTypography.monoFontFamily,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.5,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: theme.colorScheme.onSurface,
    );

    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space3,
              vertical: QCopySpacing.space2,
            ),
            decoration: BoxDecoration(
              color: isLight
                  ? QCopyColors.bgWindowLight
                  : QCopyColors.bgWindowDark,
              borderRadius: BorderRadius.circular(QCopyRadius.sm),
              border: Border.all(
                color: isLight
                    ? QCopyColors.borderSubtleLight
                    : QCopyColors.borderSubtleDark,
              ),
            ),
            child: selectable
                ? SelectableText(value, style: text)
                : Text(value, style: text),
          ),
        ),
        if (onCopy != null)
          IconButton(
            icon: const Icon(Icons.copy, size: QCopyIconSize.md),
            tooltip: copyTooltip,
            onPressed: onCopy,
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}
