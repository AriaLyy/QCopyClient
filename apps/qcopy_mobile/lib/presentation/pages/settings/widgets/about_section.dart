// T-36 (UI design §6): about section — app identity + version row.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';

/// Displayed app version. Manually kept in sync with the `version:` field
/// in apps/qcopy_mobile/pubspec.yaml (no build-time injection — T-36
/// legacy list).
const String kSettingsAppVersion = '1.0.0';

/// The about section (UI §6 关于).
class AboutSection extends StatelessWidget {
  /// Constructs the section.
  const AboutSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Row(
      children: [
        Text(l10n.appTitle, style: theme.textTheme.titleSmall),
        const Spacer(),
        Text(
          l10n.settingsAboutVersion(kSettingsAppVersion),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
