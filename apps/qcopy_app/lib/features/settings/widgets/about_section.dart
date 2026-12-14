// T-36 (UI design §6): about section — app identity + version row, then the
// paired hub's software version (2026-12, settings shows the hub version).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/di/hub_info_providers.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Displayed app version. Manually kept in sync with the `version:` field
/// in apps/qcopy_app/pubspec.yaml (no build-time injection — T-36
/// legacy list).
const String kSettingsAppVersion = '1.0.0';

/// The about section (UI §6 关于).
class AboutSection extends ConsumerWidget {
  /// Constructs the section.
  const AboutSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    // Unpaired / offline / probe failed → null → '—' (progressive
    // degradation, same placeholder grammar as the pairing card).
    final hubVersion = ref.watch(hubVersionProvider).valueOrNull;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsTile(
          title: l10n.appTitle,
          subtitle: l10n.settingsAboutVersion(kSettingsAppVersion),
          icon: Icons.apps,
          iconTone: QCopyTone.brand,
        ),
        SettingsTile(
          title: l10n.settingsAboutHubTitle,
          subtitle: l10n.settingsAboutVersion(hubVersion ?? '—'),
          icon: Icons.dns,
          iconTone: QCopyTone.brand,
        ),
      ],
    );
  }
}
