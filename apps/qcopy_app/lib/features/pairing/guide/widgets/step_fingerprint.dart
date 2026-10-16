// T-22 (UI §6.1 step-2): fingerprint verification gate (BR-P10).
//
// Shows the server fingerprint (first 8 bytes as two monospace groups) inside
// a panel with the address being verified. The user MUST select "match" to
// proceed; selecting "mismatch" aborts the flow with a danger dialog. The
// confirm CTA lives in the window action bar.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/guide_frame.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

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

    return GuideStepBody(
      title: l10n.pairingGuideVerifyFingerprint,
      lead: l10n.pairingGuideLeadFingerprint,
      children: [
        GuidePanel(
          tone: QCopyTone.brand,
          leading: Icon(
            Icons.fingerprint,
            size: 18,
            color: theme.colorScheme.primary,
          ),
          title: l10n.pairingGuideServerFingerprint,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Fingerprint display — two groups, large monospace, tappable to
              // copy.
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
                    borderRadius: BorderRadius.circular(QCopyRadius.sm),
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
            ],
          ),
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
      ],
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
