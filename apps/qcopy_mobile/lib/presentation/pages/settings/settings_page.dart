/// Settings page — T-25 scaffold placeholder.
///
/// The real sections (hub, fingerprint & trust, notifications, appearance,
/// language, about — UI design §6) land in T-35; the appearance section will
/// write [themeModeProvider].
library;

import 'package:flutter/material.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// Settings page (route `/settings`), entered from the assistant gear icon.
class SettingsPage extends StatelessWidget {
  /// Constructs the page.
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(QCopySpacing.space4),
          child: Text(
            l10n.settingsScaffoldBody,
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
