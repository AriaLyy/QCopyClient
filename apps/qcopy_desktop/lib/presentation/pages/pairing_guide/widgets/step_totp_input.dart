// T-22 (UI §6.1 step-3): 6-cell TOTP input + 30s countdown.
//
// Six independent digit cells with auto-advance on input and Backspace
// regression. A 30s linear progress bar shows the remaining TOTP window,
// switching to warning color in the last 5 seconds.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/pairing_guide_providers.dart';
import 'package:qcopy_desktop/presentation/pages/pairing_guide/pairing_guide_state.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';

/// Step 3: TOTP 6-digit input with countdown (AC-T22-3).
class StepTotpInput extends ConsumerStatefulWidget {
  /// Creates the TOTP input step.
  const StepTotpInput({super.key});

  @override
  ConsumerState<StepTotpInput> createState() => _StepTotpInputState();
}

class _StepTotpInputState extends ConsumerState<StepTotpInput> {
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(6, (_) => TextEditingController());
    _focusNodes = List.generate(6, (_) => FocusNode());
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _onChanged(int index, String value) {
    final notifier = ref.read(pairingGuideNotifierProvider.notifier);

    // Handle paste (multi-char input).
    if (value.length > 1) {
      notifier.pasteTotp(value);
      _syncControllers();
      // Focus the next empty cell or the last.
      final state = ref.read(pairingGuideNotifierProvider).valueOrNull;
      final totpLen = state?.totp.length ?? 0;
      if (totpLen < 6) {
        _focusNodes[totpLen].requestFocus();
      } else {
        _focusNodes[5].unfocus();
      }
      return;
    }

    if (value.isEmpty) return;

    notifier.setTotpDigit(index, value);

    // Auto-advance to next cell.
    if (index < 5) {
      _focusNodes[index + 1].requestFocus();
    } else {
      _focusNodes[index].unfocus();
    }
  }

  void _syncControllers() {
    final state = ref.read(pairingGuideNotifierProvider).valueOrNull;
    final totp = state?.totp ?? '';
    for (var i = 0; i < 6; i++) {
      final char = i < totp.length ? totp[i] : '';
      if (_controllers[i].text != char) {
        _controllers[i].text = char;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = ref.watch(pairingGuideNotifierProvider).valueOrNull ??
        const PairingGuideState();
    final notifier = ref.read(pairingGuideNotifierProvider.notifier);

    // Sync controllers on every build.
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncControllers());

    final remaining = state.totpRemainingSeconds;
    final progress = remaining / kTotpStepSeconds;
    final isExpiringSoon = remaining < 5;

    return Padding(
      padding: const EdgeInsets.all(QCopySpacing.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.pairingGuideEnterTotp, style: theme.textTheme.titleMedium),
          const SizedBox(height: QCopySpacing.space3),
          Text(l10n.pairingGuideTotpLabel, style: theme.textTheme.bodySmall),
          const SizedBox(height: QCopySpacing.space4),
          // 6-cell TOTP input row.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(6, (i) {
              return SizedBox(
                width: 40,
                height: 48,
                child: TextField(
                  controller: _controllers[i],
                  focusNode: _focusNodes[i],
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 1,
                  style: TextStyle(
                    fontSize: QCopyTypography.titleLg,
                    fontWeight: FontWeight.w600,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  decoration: const InputDecoration(
                    counterText: '',
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (v) => _onChanged(i, v),
                ),
              );
            }),
          ),
          const SizedBox(height: QCopySpacing.space4),
          // Countdown progress bar.
          ClipRRect(
            borderRadius: BorderRadius.circular(QCopyRadius.pill),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: theme.brightness == Brightness.light
                  ? QCopyColors.borderSubtleLight
                  : QCopyColors.borderSubtleDark,
              valueColor: AlwaysStoppedAnimation(
                isExpiringSoon
                    ? (theme.brightness == Brightness.light
                        ? QCopyColors.warningLight
                        : QCopyColors.warningDark)
                    : theme.colorScheme.primary,
              ),
            ),
          ),
          const SizedBox(height: QCopySpacing.space2),
          Text(
            isExpiringSoon
                ? l10n.pairingGuideTotpExpiringSoon
                : l10n.pairingGuideTotpRefreshIn(remaining),
            style: theme.textTheme.labelSmall,
            textAlign: TextAlign.center,
          ),
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () {
                  // Go back to fingerprint step.
                  notifier.setFingerprintConfirm(FingerprintConfirm.none);
                },
                child: Text(l10n.pairingGuideBack),
              ),
              FilledButton(
                onPressed: state.isTotpComplete
                    ? () => notifier.startHandshake()
                    : null,
                child: Text(l10n.pairingGuideStartPairing),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
