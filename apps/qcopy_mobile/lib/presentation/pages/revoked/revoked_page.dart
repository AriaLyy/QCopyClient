/// Revoked-device page — T-25 scaffold placeholder.
///
/// Explains that the device was removed from the hub (KICKED/REVOKED) or the
/// local key is gone, and routes back into pairing (UI design §5.7, US-T08
/// AC8/AC9). Reached from the sync session events (T-28) and route table.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/routes.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// Revoked / broken-key explanation page (route `/revoked`).
class RevokedPage extends StatelessWidget {
  /// Constructs the page.
  const RevokedPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.revokedTitle)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(QCopySpacing.space4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.revokedBody,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.textTheme.bodySmall?.color,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: QCopySpacing.space6),
              ElevatedButton(
                onPressed: () =>
                    Navigator.of(context).pushReplacementNamed(Routes.pairing),
                child: Text(l10n.revokedRepairAction),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
