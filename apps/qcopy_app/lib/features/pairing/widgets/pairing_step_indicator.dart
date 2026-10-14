// T-32 (UI design §5.1 / spec §7.3): the numbered step circles shared by the
// pairing guide pages. Three states per circle — done (success fill + check),
// current (brand fill), todo (fg-tertiary outline).
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// A horizontal "1 label · 2 label · 3 label" progress indicator.
///
/// [labels] carries the localized step names; [currentIndex] marks the
/// active step (0-based). Steps before it render as completed.
class PairingStepIndicator extends StatelessWidget {
  /// Constructs the indicator.
  const PairingStepIndicator({
    super.key,
    required this.labels,
    required this.currentIndex,
  });

  /// Localized step labels (2–3 entries).
  final List<String> labels;

  /// 0-based index of the current step.
  final int currentIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: QCopySpacing.space2),
              child: Text(
                '·',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          _StepChip(
            label: labels[i],
            index: i,
            state: i < currentIndex
                ? _StepState.done
                : i == currentIndex
                    ? _StepState.current
                    : _StepState.todo,
          ),
        ],
      ],
    );
  }
}

enum _StepState { done, current, todo }

class _StepChip extends StatelessWidget {
  const _StepChip({
    required this.label,
    required this.index,
    required this.state,
  });

  final String label;
  final int index;
  final _StepState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final Color fill;
    final Color foreground;
    switch (state) {
      case _StepState.done:
        fill = isDark ? QCopyColors.statusOnlineDark : QCopyColors.statusOnlineLight;
        // statusOnlineDark is a light green — white would be 2:1 on it.
        foreground =
            isDark ? QCopyColors.bgWindowDark : Colors.white;
      case _StepState.current:
        fill = isDark ? QCopyColors.brandDark : QCopyColors.brandLight;
        foreground = Colors.white;
      case _StepState.todo:
        fill = Colors.transparent;
        foreground =
            isDark ? QCopyColors.fgTertiaryDark : QCopyColors.fgTertiaryLight;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: QCopySpacing.space5,
          height: QCopySpacing.space5,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border: state == _StepState.todo
                ? Border.all(
                    color: isDark
                        ? QCopyColors.fgTertiaryDark
                        : QCopyColors.fgTertiaryLight,
                  )
                : null,
          ),
          alignment: Alignment.center,
          child: state == _StepState.done
              ? const Icon(Icons.check, size: 14, color: Colors.white)
              : Text(
                  '${index + 1}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground,
                  ),
                ),
        ),
        const SizedBox(width: QCopySpacing.space1),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: state == _StepState.todo
                ? foreground
                : theme.colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}
