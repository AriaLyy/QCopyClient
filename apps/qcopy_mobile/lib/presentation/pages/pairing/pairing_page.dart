/// Pairing guide page — T-25 scaffold placeholder.
///
/// The full mobile 5-step state machine (scan → fingerprint confirm → TOTP →
/// handshake → result, UI design §5) lands in T-32. This shell keeps the
/// manual-fallback entry so the route graph is exercisable now.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/routes.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// Full-screen pairing guide (route `/pairing`).
class PairingPage extends StatelessWidget {
  /// Constructs the page.
  const PairingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.pairingTitle)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(QCopySpacing.space4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.pairingBody,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.textTheme.bodySmall?.color,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: QCopySpacing.space6),
              ElevatedButton(
                onPressed: () =>
                    Navigator.of(context).pushNamed(Routes.pairingManual),
                child: Text(l10n.pairingManualEntry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
