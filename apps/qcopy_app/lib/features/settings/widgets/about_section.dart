// T-36 (UI design §6): about section — app identity + version row.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Displayed app version. Manually kept in sync with the `version:` field
/// in apps/qcopy_app/pubspec.yaml (no build-time injection — T-36
/// legacy list).
const String kSettingsAppVersion = '1.0.0';

/// The about section (UI §6 关于).
class AboutSection extends StatelessWidget {
  /// Constructs the section.
  const AboutSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return SettingsGroup(
      icon: Icons.info_outline,
      title: l10n.settingsAboutSection,
      children: [
        SettingsTile(
          title: l10n.appTitle,
          subtitle: l10n.settingsAboutVersion(kSettingsAppVersion),
          icon: Icons.apps,
          iconTone: QCopyTone.brand,
        ),
      ],
    );
  }
}
