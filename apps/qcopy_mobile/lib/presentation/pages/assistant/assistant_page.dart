/// File assistant page (home) — T-25 scaffold placeholder.
///
/// The full assistant surface (status strip, search + filter chips, list,
/// input bar — UI design §3) lands in T-33. This shell keeps the real
/// AppBar with the settings entry point so navigation is exercisable now.
///
/// T-34: mounts the A12 missed-files banner (notification-permission
/// degradation) above the body — it shows only when receipts were kept
/// in-app while notifications were denied.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/routes.dart';
import 'package:qcopy_mobile/presentation/widgets/missed_files_banner.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// Home page of the app: the file assistant (route `/assistant`).
class AssistantPage extends StatelessWidget {
  /// Constructs the page.
  const AssistantPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.assistantTitle),
        actions: [
          Semantics(
            label: l10n.assistantSettingsTooltip,
            button: true,
            child: IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: l10n.assistantSettingsTooltip,
              onPressed: () =>
                  Navigator.of(context).pushNamed(Routes.settings),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const MissedFilesBanner(),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(QCopySpacing.space4),
                child: Text(
                  l10n.assistantEmptyBody,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.textTheme.bodySmall?.color,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
