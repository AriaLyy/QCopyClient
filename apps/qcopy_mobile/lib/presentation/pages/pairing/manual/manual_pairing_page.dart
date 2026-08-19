/// Manual pairing fallback page — T-25 scaffold placeholder.
///
/// The host:port + TOTP form with the mDNS discovery section (tech design
/// §5.7) lands in T-32.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// Manual host:port pairing fallback (route `/pairing/manual`).
class ManualPairingPage extends StatelessWidget {
  /// Constructs the page.
  const ManualPairingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.pairingManualTitle)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(QCopySpacing.space4),
          child: Text(
            l10n.pairingManualBody,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.textTheme.bodySmall?.color,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
