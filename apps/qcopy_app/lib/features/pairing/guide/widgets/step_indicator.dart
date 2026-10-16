// T-22 (UI §6.1): progress rail for the pairing guide.
//
// Two densities, chosen by window width: a named-segment rail on desktop (all
// five steps readable at once, the active one marked by weight + glyph) and a
// compact "name · n / m" bar when the window is narrow. Progress is never
// carried by colour alone, and the rail publishes a text announcement for
// screen readers.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Progress rail at the top of the pairing guide (UI §6.1).
class PairingStepIndicator extends StatelessWidget {
  /// Creates the step rail.
  const PairingStepIndicator({
    super.key,
    required this.currentStep,
    this.isFailure = false,
  });

  /// The active step.
  final PairingStep currentStep;

  /// Renders the active segment in the danger tone (failure screens).
  final bool isFailure;

  /// 0-based index of [currentStep] in the five-step flow.
  int get stepIndex {
    switch (currentStep) {
      case PairingStep.discovery:
        return 0;
      case PairingStep.hostInput:
        return 1;
      case PairingStep.fingerprint:
        return 2;
      case PairingStep.totp:
        return 3;
      case PairingStep.handshake:
      case PairingStep.success:
      case PairingStep.failure:
        return 4;
    }
  }

  static const List<IconData> _icons = [
    Icons.radar,
    Icons.link,
    Icons.fingerprint,
    Icons.pin,
    Icons.handshake,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final labels = [
      l10n.pairingGuideStepDiscovery,
      l10n.pairingGuideStepAddress,
      l10n.pairingGuideStepFingerprint,
      l10n.pairingGuideStepCode,
      l10n.pairingGuideStepHandshake,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space5,
        QCopySpacing.space4,
        QCopySpacing.space5,
        QCopySpacing.space3,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth < QCopyGuideDimens.railCompactBreakpoint;
          return Semantics(
            label: l10n.pairingGuideStepAnnouncement(
              stepIndex + 1,
              labels.length,
              labels[stepIndex],
            ),
            // The rail is one status announcement; reading every segment label
            // out loud would duplicate it.
            excludeSemantics: true,
            child: compact
                ? _CompactRail(
                    label: labels[stepIndex],
                    icon: _icons[stepIndex],
                    progress: (stepIndex + 1) / labels.length,
                    count: '${stepIndex + 1}/${labels.length}',
                    isFailure: isFailure,
                  )
                : _SegmentRail(
                    labels: labels,
                    icons: _icons,
                    index: stepIndex,
                    isFailure: isFailure,
                  ),
          );
        },
      ),
    );
  }
}

/// Accent for the rail: brand while progressing, danger on the failed step.
Color _railAccent(Brightness brightness, bool isFailure) {
  final isLight = brightness == Brightness.light;
  if (isFailure) {
    return isLight ? QCopyColors.dangerLight : QCopyColors.dangerDark;
  }
  return isLight ? QCopyColors.brandLight : QCopyColors.brandDark;
}

enum _SegmentState { done, current, failed, upcoming }

class _SegmentRail extends StatelessWidget {
  const _SegmentRail({
    required this.labels,
    required this.icons,
    required this.index,
    required this.isFailure,
  });

  final List<String> labels;
  final List<IconData> icons;
  final int index;
  final bool isFailure;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: QCopySpacing.space3),
          Expanded(
            child: _Segment(
              label: labels[i],
              icon: icons[i],
              state: i < index
                  ? _SegmentState.done
                  : i == index
                      ? (isFailure
                          ? _SegmentState.failed
                          : _SegmentState.current)
                      : _SegmentState.upcoming,
            ),
          ),
        ],
      ],
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.icon,
    required this.state,
  });

  final String label;
  final IconData icon;
  final _SegmentState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final accent = _railAccent(theme.brightness, state == _SegmentState.failed);
    final muted =
        isLight ? QCopyColors.fgTertiaryLight : QCopyColors.fgTertiaryDark;
    final track =
        isLight ? QCopyColors.borderSubtleLight : QCopyColors.borderSubtleDark;

    final Color labelColor;
    final FontWeight labelWeight;
    final IconData glyph;
    final Color glyphColor;
    switch (state) {
      case _SegmentState.done:
        labelColor = isLight
            ? QCopyColors.fgSecondaryLight
            : QCopyColors.fgSecondaryDark;
        labelWeight = FontWeight.w500;
        glyph = Icons.check_circle;
        glyphColor = accent.withValues(alpha: QCopyAlpha.accentMuted);
      case _SegmentState.current:
        labelColor = accent;
        labelWeight = FontWeight.w600;
        glyph = icon;
        glyphColor = accent;
      case _SegmentState.failed:
        labelColor = accent;
        labelWeight = FontWeight.w600;
        glyph = Icons.error;
        glyphColor = accent;
      case _SegmentState.upcoming:
        labelColor = muted;
        labelWeight = FontWeight.w400;
        glyph = icon;
        glyphColor = muted;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(glyph, size: QCopyIconSize.sm, color: glyphColor),
            const SizedBox(width: QCopySpacing.space1),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: labelColor, fontWeight: labelWeight),
              ),
            ),
          ],
        ),
        const SizedBox(height: QCopySpacing.space2),
        AnimatedContainer(
          duration: QCopyMotion.normal,
          curve: QCopyMotion.easeOut,
          height: 4,
          decoration: BoxDecoration(
            color: switch (state) {
              _SegmentState.upcoming => track,
              _SegmentState.done =>
                accent.withValues(alpha: QCopyAlpha.accentDim),
              _SegmentState.current || _SegmentState.failed => accent,
            },
            borderRadius: BorderRadius.circular(QCopyRadius.pill),
          ),
        ),
      ],
    );
  }
}

class _CompactRail extends StatelessWidget {
  const _CompactRail({
    required this.label,
    required this.icon,
    required this.progress,
    required this.count,
    required this.isFailure,
  });

  final String label;
  final IconData icon;
  final double progress;
  final String count;
  final bool isFailure;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final accent = _railAccent(theme.brightness, isFailure);
    final track =
        isLight ? QCopyColors.borderSubtleLight : QCopyColors.borderSubtleDark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: QCopyIconSize.sm, color: accent),
            const SizedBox(width: QCopySpacing.space2),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(color: accent),
              ),
            ),
            Text(count, style: theme.textTheme.labelSmall),
          ],
        ),
        const SizedBox(height: QCopySpacing.space2),
        SizedBox(
          height: 4,
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: track,
                    borderRadius: BorderRadius.circular(QCopyRadius.pill),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: AnimatedFractionallySizedBox(
                  duration: QCopyMotion.normal,
                  curve: QCopyMotion.easeOut,
                  widthFactor: progress,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(QCopyRadius.pill),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
