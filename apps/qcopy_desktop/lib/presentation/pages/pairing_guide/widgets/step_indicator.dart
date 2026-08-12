// T-22 (UI §6.1): Top 5-step progress bar for the pairing guide.
//
// Shows the current step with filled/hollow circles connected by a line.
// The indicator reacts to step changes with a 300ms ease-out animation.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/pairing_guide_state.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';

/// 5-step progress indicator at the top of the pairing guide (UI §6.1).
class PairingStepIndicator extends StatelessWidget {
  /// Creates the step indicator.
  const PairingStepIndicator({
    super.key,
    required this.currentStep,
  });

  /// The active step.
  final PairingStep currentStep;

  /// Maps a [PairingStep] to its 0-based index in the 5-step flow.
  int get _index {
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final labels = [
      l10n.pairingGuideStepDiscovery,
      l10n.pairingGuideStepAddress,
      l10n.pairingGuideStepFingerprint,
      l10n.pairingGuideStepCode,
      l10n.pairingGuideStepHandshake,
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space3,
      ),
      child: Column(
        children: [
          // Circles + connector lines.
          Row(
            children: List.generate(5, (i) {
              final isActive = i <= _index;
              return Expanded(
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: QCopyMotion.normal,
                      curve: QCopyMotion.easeOut,
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isActive
                            ? theme.colorScheme.primary
                            : theme.colorScheme.surface,
                        border: Border.all(
                          color: isActive
                              ? theme.colorScheme.primary
                              : (theme.brightness == Brightness.light
                                  ? QCopyColors.borderStrongLight
                                  : QCopyColors.borderStrongDark),
                          width: 2,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: QCopyTypography.caption,
                            fontWeight: FontWeight.w600,
                            color: isActive
                                ? Colors.white
                                : (theme.brightness == Brightness.light
                                    ? QCopyColors.fgTertiaryLight
                                    : QCopyColors.fgTertiaryDark),
                          ),
                        ),
                      ),
                    ),
                    if (i < 4)
                      Expanded(
                        child: AnimatedContainer(
                          duration: QCopyMotion.normal,
                          curve: QCopyMotion.easeOut,
                          height: 2,
                          color: i < _index
                              ? theme.colorScheme.primary
                              : (theme.brightness == Brightness.light
                                  ? QCopyColors.borderSubtleLight
                                  : QCopyColors.borderSubtleDark),
                        ),
                      ),
                  ],
                ),
              );
            }),
          ),
          const SizedBox(height: QCopySpacing.space1),
          // Step labels.
          Row(
            children: List.generate(5, (i) {
              final isActive = i <= _index;
              return Expanded(
                child: Text(
                  labels[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: QCopyTypography.caption,
                    color: isActive
                        ? theme.colorScheme.primary
                        : (theme.brightness == Brightness.light
                            ? QCopyColors.fgTertiaryLight
                            : QCopyColors.fgTertiaryDark),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
