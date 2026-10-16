// T-22 (UI §6.1 step-2): fingerprint verification gate (BR-P10).
//
// Displays the server fingerprint first 8 bytes as two groups of 8 hex chars
// in large monospace text. The user MUST select "match" to proceed; selecting
// "mismatch" aborts the flow with a danger dialog.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';

/// Step 2: fingerprint verification (AC-T22-2 / BR-P10).
class StepFingerprint extends ConsumerWidget {
  /// Creates the fingerprint step.
  const StepFingerprint({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = ref.watch(pairingGuideNotifierProvider);
    final notifier = ref.read(pairingGuideNotifierProvider.notifier);

    final fpDisplay = state.fingerprintDisplay ?? '-------- --------';

    return Padding(
      padding: EdgeInsets.all(QCopyStyleProfile.of(context).gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.pairingGuideVerifyFingerprint,
              style: theme.textTheme.titleMedium),
          const SizedBox(height: QCopySpacing.space4),
          Text(l10n.pairingGuideServerFingerprint,
              style: theme.textTheme.bodySmall),
          const SizedBox(height: QCopySpacing.space3),
          // Fingerprint display — two groups, large monospace, tappable to copy.
          InkWell(
            onTap: () {
              Clipboard.setData(
                  ClipboardData(text: fpDisplay.replaceAll(' ', '')));
            },
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: QCopySpacing.space4,
                vertical: QCopySpacing.space4,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(
                    QCopyStyleProfile.of(context).cardRadius),
                border: Border.all(
                  color: theme.brightness == Brightness.light
                      ? QCopyColors.borderSubtleLight
                      : QCopyColors.borderSubtleDark,
                ),
              ),
              child: Text(
                fpDisplay,
                style: TextStyle(
                  fontFamily: QCopyTypography.monoFontFamily,
                  fontSize: QCopyTypography.displaySm,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          const SizedBox(height: QCopySpacing.space3),
          Text(
            l10n.pairingGuideFingerprintInstruction,
            style: theme.textTheme.labelSmall,
          ),
          const SizedBox(height: QCopySpacing.space4),
          // Radio group: match / mismatch.
          RadioListTile<FingerprintConfirm>(
            value: FingerprintConfirm.match,
            groupValue: state.fingerprintConfirm,
            onChanged: (v) => notifier.setFingerprintConfirm(v!),
            title: Text(l10n.pairingGuideFingerprintMatch),
          ),
          RadioListTile<FingerprintConfirm>(
            value: FingerprintConfirm.mismatch,
            groupValue: state.fingerprintConfirm,
            onChanged: (v) {
              notifier.setFingerprintConfirm(v!);
              _showMismatchDialog(context, l10n, notifier);
            },
            title: Text(l10n.pairingGuideFingerprintMismatch),
          ),
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () {
                  // Go back to the host + pairing-code step.
                  notifier.retryFromHostInput();
                },
                child: Text(l10n.pairingGuideBack),
              ),
              FilledButton(
                onPressed: state.isFingerprintConfirmed
                    ? () => notifier.confirmAndPair()
                    : null,
                child: Text(l10n.pairingGuideConfirmContinue),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showMismatchDialog(
    BuildContext context,
    AppLocalizations l10n,
    PairingGuideNotifier notifier,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      showDialog(
        context: context,
        builder: (ctx) {
          return AlertDialog(
            icon: Icon(Icons.dangerous,
                color: Theme.of(ctx).brightness == Brightness.light
                    ? QCopyColors.dangerLight
                    : QCopyColors.dangerDark),
            title: Text(l10n.pairingGuideFingerprintMismatchTitle),
            content: Text(l10n.pairingGuideFingerprintMismatchBody),
            actions: [
              FilledButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  notifier.retryFromDiscovery();
                },
                child: Text(l10n.pairingGuideClose),
              ),
            ],
          );
        },
      );
    });
  }
}
