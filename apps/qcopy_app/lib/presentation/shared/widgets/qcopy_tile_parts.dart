/// Shared building blocks for list tiles (style guide §5.2).
///
/// The list surfaces (assistant / history popup / file list) keep their own row
/// widgets but render selection, hover, two-line copy and inline actions
/// through these parts. The corner radius, wash alphas and the leading
/// selection indicator all come from the [QCopyStyleProfile] in force, so one
/// implementation serves the Fluent and the macOS look instead of two.
library;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/platform/desktop/global_hotkey.dart'
    show GlobalHotkey;
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart';

/// Selection / hover decoration for a list row.
///
/// Fluent marks the selected row with a 3px leading indicator; macOS uses a
/// fuller accent wash and no bar — the difference is data ([QCopyStyleProfile]),
/// not a second widget.
BoxDecoration qcopyTileDecoration(
  BuildContext context, {
  required bool selected,
  bool hovered = false,
}) {
  final theme = Theme.of(context);
  final style = QCopyStyleProfile.of(context);
  final accent = theme.colorScheme.primary;

  final Color? fill;
  if (selected) {
    fill = accent.withValues(alpha: style.rowSelectedAlpha);
  } else if (hovered && style.hasHover) {
    fill = accent.withValues(alpha: style.rowHoverAlpha);
  } else {
    fill = null;
  }

  final indicator = style.selectionIndicatorWidth;
  return BoxDecoration(
    color: fill,
    borderRadius: BorderRadius.circular(style.rowRadius),
    border: selected && indicator > 0
        ? Border(
            left: BorderSide(color: accent, width: indicator),
          )
        : null,
  );
}

/// Hover/tap inline action for a list row (pin / delete / …).
class QCopyTileActionButton extends StatelessWidget {
  /// Constructs the button.
  const QCopyTileActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    super.key,
  });

  /// Action glyph (rendered at [QCopyIconSize.md]).
  final IconData icon;

  /// Localized tooltip (required — icon-only affordance).
  final String tooltip;

  /// Press callback.
  final VoidCallback onPressed;

  /// Optional glyph tint (defaults to onSurfaceVariant).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: style.controlHeight <= 32
            ? QCopyDesktopDimens.touchTargetMin
            : QCopyCompactDimens.touchTargetMin,
        height: style.controlHeight <= 32
            ? QCopyDesktopDimens.touchTargetMin
            : QCopyCompactDimens.touchTargetMin,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(style.controlRadius),
          child: Icon(
            icon,
            size: QCopyIconSize.md,
            color: color ?? theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Leading kind chip: a tinted square carrying the kind glyph (or, for
/// unknown file kinds, the uppercase extension).
///
/// One implementation for every list surface — the chat row's leading box and
/// the files table's name cell both use it, so the tint recipe
/// ([QCopyAlpha.faint] / [QCopyAlpha.soft] over [color]) cannot drift.
class QCopyKindChip extends StatelessWidget {
  /// Constructs the chip.
  const QCopyKindChip({
    required this.size,
    required this.icon,
    required this.color,
    this.badge = '',
    this.glyphSize = QCopyIconSize.md,
    this.radius,
    super.key,
  });

  /// Edge length of the square.
  final double size;

  /// Glyph shown when there is no [badge].
  final IconData icon;

  /// Kind colour — also the tint source for the chip background.
  final Color color;

  /// Mono extension label ('ZIP'), rendered instead of [icon] when set.
  final String badge;

  /// Glyph size inside the chip.
  final double glyphSize;

  /// Corner radius; defaults to the profile's control radius.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final isLight = theme.brightness == Brightness.light;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        // Tone-container ramp (tokens §5.1): lighter wash in light mode.
        color: color.withValues(
          alpha: isLight ? QCopyAlpha.faint : QCopyAlpha.soft,
        ),
        borderRadius: BorderRadius.circular(radius ?? style.controlRadius),
      ),
      child: badge.isNotEmpty
          ? Text(
              badge,
              style: theme.textTheme.labelSmall?.copyWith(
                fontFamily: QCopyTypography.monoFontFamily,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: color,
              ),
            )
          : Icon(icon, size: glyphSize, color: color),
    );
  }
}

/// The search surfaces' keyboard hint, rendered as one keycap per key
/// (`⌘` `F` / `Ctrl` `F`) — the rail field and the files toolbar alike.
///
/// The modifier follows the HOST, not the locale: key names are not
/// translatable — a single localized 'Ctrl K' string taught macOS users a
/// shortcut that does nothing there. The chip reads the LIVE in-app SEARCH
/// shortcut ([searchHotkeySetting], 设置 → 快捷键) and rebuilds when the user
/// picks a new combo. It used to read the popup hotkey (2026-12 用户报告
/// 「搜索框角标的 Ctrl K 不生效」) — that combo summons the history strip, never
/// the search panel the chip sits on; an explicit `keys` list stays fixed.
class QCopyKeyHint extends StatelessWidget {
  /// Constructs the hint from explicit [keys].
  const QCopyKeyHint({required this.keys, super.key});

  /// Constructs the hint for the in-app search shortcut as it is in force
  /// RIGHT NOW.
  const QCopyKeyHint.search({super.key}) : keys = null;

  /// One label per keycap, in reading order; null = the live search shortcut.
  final List<String>? keys;

  /// Host-correct keycaps: `⌘` `F` on macOS, `Ctrl` `F` elsewhere — until the
  /// user customizes the accelerator, after which the caps spell exactly what
  /// was recorded.
  static List<String> get searchShortcutKeys {
    final accelerator = searchHotkeySetting.value;
    final isDefaultAccelerator = accelerator ==
        GlobalHotkey.normalizeAccelerator(searchHotkeyAccelerator);
    if (isDefaultAccelerator) {
      return defaultTargetPlatform == TargetPlatform.macOS
          ? const ['⌘', 'F']
          : const ['Ctrl', 'F'];
    }
    return acceleratorKeyCaps(accelerator);
  }

  /// The whole shortcut as one string — what a screen reader announces and
  /// what a tooltip shows (the caps are read piecewise otherwise).
  static String searchShortcutLabel({TargetPlatform? platformOverride}) {
    final platform = platformOverride ?? defaultTargetPlatform;
    final accelerator = searchHotkeySetting.value;
    final isDefaultAccelerator = accelerator ==
        GlobalHotkey.normalizeAccelerator(searchHotkeyAccelerator);
    if (isDefaultAccelerator) {
      return platform == TargetPlatform.macOS ? '⌘F' : 'Ctrl F';
    }
    return acceleratorLabel(accelerator);
  }

  @override
  Widget build(BuildContext context) {
    final fixed = keys;
    if (fixed != null) return _caps(context, fixed);
    return ValueListenableBuilder<String>(
      valueListenable: searchHotkeySetting,
      builder: (context, _, __) => _caps(context, searchShortcutKeys),
    );
  }

  Widget _caps(BuildContext context, List<String> caps) {
    return Semantics(
      label: caps.join(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, key) in caps.indexed) ...[
            if (index > 0) const SizedBox(width: QCopySpacing.space1),
            _KeyCap(label: key),
          ],
        ],
      ),
    );
  }
}

/// One keycap: a hairline-outlined tile, sized to sit inside a 34px field
/// without touching its edges (the filled block this replaces had no height
/// of its own, so the input decorator's 48px suffix box pushed it below the
/// field's bottom border).
class _KeyCap extends StatelessWidget {
  const _KeyCap({required this.label});

  final String label;

  /// Cap height — 16px of text box inside a 34px field leaves ≥8px clear
  /// above and below, so the hint never overlaps the border.
  static const double height = 18;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      height: height,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space1),
      constraints: const BoxConstraints(minWidth: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(QCopyRadius.xs),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: QCopyTypography.badge,
          height: 1.1,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Two-line tile copy: primary line (title-sm, mono when carrying a
/// filename/address) + secondary metadata line.
class QCopyTileBody extends StatelessWidget {
  /// Constructs the body.
  const QCopyTileBody({
    required this.primary,
    required this.secondary,
    this.primaryMono = false,
    super.key,
  });

  /// Primary line copy (file name / preview / URI).
  final String primary;

  /// Secondary line copy (` · `-joined metadata).
  final String secondary;

  /// Renders the primary line in the monospace family at w500.
  final bool primaryMono;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          primary,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            height: 1.2,
            fontFamily: primaryMono ? QCopyTypography.monoFontFamily : null,
            fontWeight: primaryMono ? FontWeight.w500 : null,
          ),
        ),
        Text(
          secondary,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            height: 1.2,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
