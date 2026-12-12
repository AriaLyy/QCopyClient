// The merged 桌面 section (T-4, settings redesign 2026-12).
//
// One SettingsSection hosting the desktop-only rows: autostart, tray, the
// sync-size limit and the two shortcut rows (PRD AS-1: 一卡多行). The caller
// gates the whole section on desktop hosts.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/features/settings/widgets/autostart_section.dart';
import 'package:qcopy_app/features/settings/widgets/hotkey_section.dart';
import 'package:qcopy_app/features/settings/widgets/minimize_to_tray_section.dart';
import 'package:qcopy_app/features/settings/widgets/settings_section.dart';
import 'package:qcopy_app/features/settings/widgets/sync_limit_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// The merged desktop section.
class DesktopSection extends StatelessWidget {
  /// Constructs the section.
  const DesktopSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SettingsSection(
      icon: Icons.desktop_windows_outlined,
      title: l10n.settingsSectionDesktop,
      subtitle: l10n.settingsDesktopSubtitle,
      children: const [
        AutostartSection(),
        MinimizeToTraySection(),
        SyncLimitSection(),
        HotkeySection(),
      ],
    );
  }
}
