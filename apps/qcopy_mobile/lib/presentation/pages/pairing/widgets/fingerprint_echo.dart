// T-32 (UI design §5.2 step-m2, PM decision 4): the fingerprint echo — the
// first 8 fingerprint bytes split into two mono groups, each tap-to-copy.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// Two 8-hex-character groups in large mono type; tapping a group copies it.
class FingerprintEcho extends StatelessWidget {
  /// Constructs the echo from the state's [PairingMobileState
  /// .fingerprintGroups].
  const FingerprintEcho({super.key, required this.groups});

  /// Exactly two 8-hex-char groups (empty list renders nothing).
  final List<String> groups;

  @override
  Widget build(BuildContext context) {
    if (groups.length < 2) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in groups)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: QCopySpacing.space1),
            child: InkWell(
              borderRadius: BorderRadius.circular(QCopyRadius.sm),
              onTap: () => _copy(context, group),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: QCopySpacing.space2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        group,
                        style: TextStyle(
                          fontFamily: QCopyTypography.monoFontFamily,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 2,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.copy,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _copy(BuildContext context, String group) {
    Clipboard.setData(ClipboardData(text: group));
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = AppLocalizations.of(context);
    if (messenger != null && l10n != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.pairingFingerprintCopied)),
      );
    }
  }
}
