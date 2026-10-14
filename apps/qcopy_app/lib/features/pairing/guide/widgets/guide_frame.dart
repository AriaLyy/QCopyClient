// Shared layout vocabulary for the pairing guide wizard.
//
// Every step renders its content through [GuideStepBody] and sits above the
// window-level [GuideActionBar], so vertical rhythm, card treatment and CTA
// placement stay identical across the five steps instead of drifting per file.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// The scrollable content region of one wizard step.
///
/// Keeps the section rhythm (title → lead → content) and reserves clearance so
/// the last row is never hidden behind the action bar.
class GuideStepBody extends StatelessWidget {
  const GuideStepBody({
    super.key,
    required this.title,
    required this.lead,
    required this.children,
    this.trailing,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final String title;
  final String lead;
  final List<Widget> children;

  /// Optional action rendered on the title row (e.g. a refresh button).
  final Widget? trailing;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space5,
        QCopySpacing.space5,
        QCopySpacing.space5,
        QCopySpacing.space6,
      ),
      child: Column(
        crossAxisAlignment: crossAxisAlignment,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleLarge),
                    const SizedBox(height: QCopySpacing.space1),
                    Text(
                      lead,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: QCopySpacing.space2),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: QCopySpacing.space5),
          ...children,
        ],
      ),
    );
  }
}

/// A titled surface block that groups related step content.
class GuidePanel extends StatelessWidget {
  const GuidePanel({
    super.key,
    required this.child,
    this.tone = QCopyTone.neutral,
    this.leading,
    this.title,
    this.trailing,
    this.dense = false,
  });

  final Widget child;
  final QCopyTone tone;
  final Widget? leading;
  final String? title;
  final Widget? trailing;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final hasHeader = leading != null || title != null || trailing != null;

    return Container(
      padding:
          EdgeInsets.all(dense ? QCopySpacing.space3 : QCopySpacing.space4),
      decoration: BoxDecoration(
        color: isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasHeader) ...[
            Row(
              children: [
                if (leading != null) ...[
                  _PanelBadge(tone: tone, child: leading!),
                  const SizedBox(width: QCopySpacing.space3),
                ],
                Expanded(
                  child: title == null
                      ? const SizedBox.shrink()
                      : Text(
                          title!,
                          style: theme.textTheme.titleSmall,
                        ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: QCopySpacing.space3),
          ],
          child,
        ],
      ),
    );
  }
}

/// Colored square behind a panel's leading icon.
class _PanelBadge extends StatelessWidget {
  const _PanelBadge({required this.tone, required this.child});

  final QCopyTone tone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = qcopyToneColor(tone, Theme.of(context).brightness);
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
      ),
      child: Center(child: child),
    );
  }
}

/// A tinted message row — always pairs an icon and text, never color alone.
class GuideBanner extends StatelessWidget {
  const GuideBanner({
    super.key,
    required this.tone,
    required this.icon,
    required this.message,
    this.detail,
    this.action,
  });

  final QCopyTone tone;
  final IconData icon;
  final String message;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = qcopyToneColor(tone, theme.brightness);
    final surface = qcopyToneContainer(tone, theme.brightness);

    return Container(
      padding: const EdgeInsets.all(QCopySpacing.space3),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(QCopyRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: QCopySpacing.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: QCopySpacing.space1),
                  Text(
                    detail!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: tone == QCopyTone.danger
                          ? color
                          : theme.textTheme.labelSmall?.color,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: QCopySpacing.space2),
            action!,
          ],
        ],
      ),
    );
  }
}

/// A numbered/checked line inside a panel — used by the discovery checklist
/// and the handshake status list.
class GuideFactRow extends StatelessWidget {
  const GuideFactRow({
    super.key,
    required this.icon,
    required this.label,
    this.detail,
    this.tone = QCopyTone.neutral,
  });

  final IconData icon;
  final String label;
  final String? detail;
  final QCopyTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = qcopyToneColor(tone, theme.brightness);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: QCopySpacing.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
              if (detail != null)
                Text(
                  detail!,
                  style: theme.textTheme.labelSmall,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Full-width surface label above a group of fields.
class GuideFieldLabel extends StatelessWidget {
  const GuideFieldLabel(this.text, {super.key, this.hint});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: QCopySpacing.space2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(text, style: theme.textTheme.titleSmall),
          if (hint != null) ...[
            const SizedBox(width: QCopySpacing.space2),
            Expanded(
              child: Text(
                hint!,
                style: theme.textTheme.labelSmall,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The window-level action bar. One row, one primary CTA, stable height across
/// all steps so switching steps never shifts the layout.
class GuideActionBar extends StatelessWidget {
  const GuideActionBar({
    super.key,
    this.leading,
    required this.actions,
  });

  /// Back / dismiss affordance, pinned to the leading edge.
  final Widget? leading;

  /// Right-aligned actions, primary last.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return Container(
      constraints:
          const BoxConstraints(minHeight: QCopyGuideDimens.actionBarHeight),
      decoration: BoxDecoration(
        color: isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
        border: Border(
          top: BorderSide(
            color: isLight
                ? QCopyColors.borderSubtleLight
                : QCopyColors.borderSubtleDark,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space5,
        vertical: QCopySpacing.space3,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Long labels plus three actions do not fit a narrow window; stack
          // them full-width (primary first) instead of overflowing the row.
          if (constraints.maxWidth < QCopyGuideDimens.actionStackBreakpoint) {
            final stacked = [
              ...actions.reversed,
              if (leading != null) leading!,
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < stacked.length; i++) ...[
                  if (i > 0) const SizedBox(height: QCopySpacing.space2),
                  stacked[i],
                ],
              ],
            );
          }
          return Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: QCopySpacing.space3),
              ],
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: _spaced(actions),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static List<Widget> _spaced(List<Widget> items) {
    final out = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) out.add(const SizedBox(width: QCopySpacing.space3));
      out.add(items[i]);
    }
    return out;
  }
}
