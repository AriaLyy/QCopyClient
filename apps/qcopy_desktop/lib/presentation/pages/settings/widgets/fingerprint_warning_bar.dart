// T-23 (AC-T23-4): Fingerprint mismatch warning bar.
//
// UI design §5.3: "⚠ 检测到中枢指纹变化，可能是迁移或劫持，已拒绝连接".
// This is a safety-critical state — shown when the auth layer (T-06/T-14)
// detects that the live server fingerprint diverges from the persisted value.
// The bar includes a "Re-pair" action button so the user can immediately
// initiate re-pairing.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';

/// Warning bar shown when a fingerprint mismatch is detected (AC-T23-4).
///
/// Displays a warning icon + message + a "Re-pair" primary button. The bar
/// uses the warning semantic color from [QCopyColors].
class FingerprintWarningBar extends StatelessWidget {
  /// Creates the warning bar.
  const FingerprintWarningBar({
    super.key,
    required this.onRePair,
  });

  /// Callback invoked when the user taps "Re-pair".
  final VoidCallback onRePair;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final warningColor = isLight
        ? QCopyColors.warningLight
        : QCopyColors.warningDark;
    final warningBg = isLight
        ? QCopyColors.dangerContainerLight
        : QCopyColors.dangerContainerDark;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space3,
      ),
      decoration: BoxDecoration(
        color: warningBg,
        borderRadius: BorderRadius.circular(QCopyRadius.lg),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: warningColor, size: 20),
          const SizedBox(width: QCopySpacing.space2),
          Expanded(
            child: Text(
              l10n.settingsFingerprintWarning,
              style: theme.textTheme.bodySmall?.copyWith(
                color: isLight
                    ? QCopyColors.fgPrimaryLight
                    : QCopyColors.fgPrimaryDark,
              ),
            ),
          ),
          const SizedBox(width: QCopySpacing.space2),
          FilledButton(
            onPressed: onRePair,
            style: FilledButton.styleFrom(
              backgroundColor: warningColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 32),
              padding:
                  const EdgeInsets.symmetric(horizontal: QCopySpacing.space3),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(QCopyRadius.sm),
              ),
            ),
            child: Text(l10n.settingsRePairConfirmButton),
          ),
        ],
      ),
    );
  }
}
