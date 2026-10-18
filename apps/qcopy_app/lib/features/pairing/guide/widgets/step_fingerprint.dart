// T-22 (UI §6.1 step-2): fingerprint verification gate (BR-P10).
//
// Shows the hub fingerprint as four monospace blocks — chunked so the eye can
// compare one group at a time against the dashboard — plus the address being
// verified and why the check exists. The match / mismatch controls live in the
// window action bar; choosing "mismatch" surfaces the abort dialog here.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_state.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/guide_frame.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_banner.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Step 2: fingerprint verification (AC-T22-2 / BR-P10).
///
/// Renders the value only. The match / mismatch decision is a single press in
/// the window action bar, and the action bar raises the abort dialog — driving
/// the dialog off this step's state would re-open it on unrelated rebuilds,
/// because the choice stays in the wizard state until the next proof attempt.
class StepFingerprint extends ConsumerWidget {
  /// Creates the fingerprint step.
  const StepFingerprint({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = ref.watch(pairingGuideNotifierProvider);

    final groups = _fingerprintGroups(state.serverFingerprint);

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
          trailing: IconButton(
            onPressed: () => _copy(context, state, l10n),
            icon: const Icon(Icons.copy, size: 18),
            tooltip: l10n.pairingGuideCopyFingerprint,
            visualDensity: VisualDensity.compact,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Four blocks stay on one row when the window is wide and fold
              // to 2+2 when it is narrow.
              Wrap(
                spacing: QCopySpacing.space2,
                runSpacing: QCopySpacing.space2,
                alignment: WrapAlignment.center,
                children: [
                  for (final group in groups) _HexBlock(text: group),
                ],
              ),
              const SizedBox(height: QCopySpacing.space4),
              const Divider(height: 1),
              const SizedBox(height: QCopySpacing.space3),
              GuideFactRow(
                icon: Icons.link,
                label: l10n.pairingGuideHubAddressLabel,
                detail: state.hostPort,
              ),
            ],
          ),
        ),
        const SizedBox(height: QCopySpacing.space4),
        if (state.qrFingerprintMismatch) ...[
          QCopyBanner(
            tone: QCopyTone.warning,
            icon: Icons.warning_amber_outlined,
            message: l10n.pairingGuideFingerprintQrMismatch,
          ),
          const SizedBox(height: QCopySpacing.space3),
        ],
        QCopyBanner(
          tone: QCopyTone.info,
          icon: Icons.verified_user_outlined,
          message: l10n.pairingGuideFingerprintInstruction,
          detail: l10n.pairingGuideFingerprintWhy,
        ),
      ],
    );
  }

  /// First 8 bytes of the fingerprint, chunked into four 4-hex blocks.
  List<String> _fingerprintGroups(String? fingerprint) {
    final raw = (fingerprint ?? '').replaceAll(':', '');
    if (raw.length < 16) {
      return const ['----', '----', '----', '----'];
    }
    final head = raw.substring(0, 16);
    return [
      for (var i = 0; i < 16; i += 4) head.substring(i, i + 4),
    ];
  }

  void _copy(
    BuildContext context,
    PairingGuideState state,
    AppLocalizations l10n,
  ) {
    final raw =
        (state.serverFingerprint ?? '').replaceAll(':', '').replaceAll(' ', '');
    if (raw.isEmpty) return;
    Clipboard.setData(ClipboardData(text: raw));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.pairingGuideCopiedToast),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}

/// Abort dialog for a fingerprint mismatch (BR-P10). Modal by design: the only
/// way out is back to discovery, so a mis-click cannot dismiss it silently.
void showFingerprintMismatchDialog(
  BuildContext context,
  AppLocalizations l10n,
  PairingGuideNotifier notifier,
) {
  showDialog(
    context: context,
    barrierDismissible: false,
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
}

/// One 4-hex chunk in a tinted, monospace, tabular block.
class _HexBlock extends StatelessWidget {
  const _HexBlock({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return Container(
      padding: const EdgeInsets.all(QCopySpacing.space2),
      decoration: BoxDecoration(
        color: isLight ? QCopyColors.bgWindowLight : QCopyColors.bgWindowDark,
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
        border: Border.all(
          color: isLight
              ? QCopyColors.borderSubtleLight
              : QCopyColors.borderSubtleDark,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: QCopyTypography.monoFontFamily,
          fontSize: QCopyTypographyCompact.titleLg,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.5,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }
}
