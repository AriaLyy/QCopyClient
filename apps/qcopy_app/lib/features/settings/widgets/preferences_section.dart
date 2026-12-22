// The merged 偏好 section (T-4, settings redesign 2026-12).
//
// One SettingsSection hosting the notification (mobile hosts only, gated by
// the caller) / theme / language rows. The three fragments draw rows only —
// the section card is drawn ONCE here (PRD AS-2: 一卡三行).
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/features/settings/widgets/appearance_section.dart';
import 'package:qcopy_app/features/settings/widgets/background_section.dart';
import 'package:qcopy_app/features/settings/widgets/language_section.dart';
import 'package:qcopy_app/features/settings/widgets/notification_section.dart';
import 'package:qcopy_app/features/settings/widgets/settings_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// The merged preferences section.
class PreferencesSection extends StatelessWidget {
  /// Constructs the section; [showNotifications] gates the mobile-only
  /// permission row (the caller owns the capability fork).
  const PreferencesSection({super.key, this.showNotifications = false});

  /// Whether the notification permission row renders.
  final bool showNotifications;

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      icon: Icons.tune_outlined,
      title: AppLocalizations.of(context)!.settingsSectionPreferences,
      subtitle: AppLocalizations.of(context)!.settingsPreferencesSubtitle,
      children: [
        if (showNotifications) const NotificationSection(),
        const AppearanceSection(),
        // 液态玻璃 B (T-2 AA-4): the four aurora presets (晨光/苔原/暮色/墨色).
        const BackgroundSection(),
        const LanguageSection(),
      ],
    );
  }
}

