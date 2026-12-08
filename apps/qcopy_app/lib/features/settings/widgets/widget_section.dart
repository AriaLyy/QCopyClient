// Settings → 桌面小组件 (widget iteration round 12): two tiles that pin the
// QCopy widgets onto the launcher via the system confirmation dialog
// (requestPinAppWidget, Android 8+). Android-only — the settings page only
// mounts this section there. When the launcher doesn't support pinning the
// pinner answers false and the section surfaces the manual-add guidance.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/platform/mobile/widget_pinner.dart';

/// The home-screen widget section (settings §6, mobile only).
class WidgetSection extends StatelessWidget {
  /// Constructs the section; [pinner] is injectable for tests.
  const WidgetSection({super.key, this.pinner = const WidgetPinner()});

  final WidgetPinner pinner;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return SettingsGroup(
      icon: Icons.dashboard_customize_outlined,
      title: l10n.settingsWidgetSection,
      children: [
        SettingsTile(
          title: l10n.settingsWidgetListTile,
          subtitle: '4×2',
          icon: Icons.view_list_outlined,
          iconTone: QCopyTone.brand,
          onTap: () => _pin(context, WidgetPinTarget.list),
        ),
        SettingsTile(
          title: l10n.settingsWidgetHybridTile,
          subtitle: '4×3',
          icon: Icons.dashboard_outlined,
          iconTone: QCopyTone.brand,
          onTap: () => _pin(context, WidgetPinTarget.hybrid),
        ),
      ],
    );
  }

  Future<void> _pin(BuildContext context, WidgetPinTarget target) async {
    final l10n = AppLocalizations.of(context)!;
    final requested = await pinner.pin(target);
    if (!context.mounted) return;
    if (!requested) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.settingsWidgetManualFallback)),
      );
    }
  }
}
