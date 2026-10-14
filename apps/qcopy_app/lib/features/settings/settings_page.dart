/// Settings page (route `/settings`, T-36 / UI design §6).
///
/// Six groups with instant-apply semantics (no save button): 中枢 (hub
/// host:port + test connection), 指纹与信任, 通知, 外观主题, 语言, 关于.
/// Every mutation writes a provider the shell or the sync layer already
/// watches, so changes take effect immediately.
///
/// The page owns the re-pair policy shared by the fingerprint section and
/// the mismatch warning banner: a danger confirmation dialog, then
/// [SettingsNotifier.repairPairing] (clears local trust) and a push to
/// /pairing.
///
/// AC-T36-4: theme changes animate through a page-level [AnimatedTheme]
/// (200ms, ease-in-out; snaps to zero under reduce-motion — the same
/// MediaQuery.disableAnimationsOf convention as the scan frame).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/about_section.dart';
import 'package:qcopy_app/features/settings/widgets/appearance_section.dart';
import 'package:qcopy_app/features/settings/widgets/fingerprint_section.dart';
import 'package:qcopy_app/features/settings/widgets/fingerprint_warning_bar.dart';
import 'package:qcopy_app/features/settings/widgets/hub_section.dart';
import 'package:qcopy_app/features/settings/widgets/language_section.dart';
import 'package:qcopy_app/features/settings/widgets/notification_section.dart';
import 'package:qcopy_app/features/settings/widgets/settings_section.dart';
import 'dart:io' show Platform;
import 'package:qcopy_app/features/settings/widgets/autostart_section.dart';
import 'package:qcopy_app/features/settings/widgets/minimize_to_tray_section.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Theme transition duration (UI design §6: 200ms).
const Duration kThemeTransitionDuration = Duration(milliseconds: 200);

/// Settings page (route `/settings`), entered from the assistant gear icon.
class SettingsPage extends ConsumerWidget {
  /// Constructs the page.
  const SettingsPage({super.key});

  /// Danger confirm → clear trust → /pairing (AC-T36-2).
  Future<void> _confirmAndRepair(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final danger = theme.brightness == Brightness.light
        ? QCopyColors.dangerLight
        : QCopyColors.dangerDark;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(l10n.settingsRePairConfirmTitle),
          content: Text(l10n.settingsRePairConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.settingsCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: danger),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.settingsRePairConfirmButton),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) return;
    await ref.read(settingsNotifierProvider.notifier).repairPairing();
    if (!context.mounted) return;
    await Navigator.of(context).pushNamed(pairingEntryRoute());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return AnimatedTheme(
      data: theme,
      duration: disableAnimations ? Duration.zero : kThemeTransitionDuration,
      curve: QCopyMotion.easeInOut,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.settingsTitle)),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // AC-T36-5: mismatch warning leads the page (self-hiding).
              FingerprintWarningBar(
                onRepair: () => _confirmAndRepair(context, ref),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(QCopySpacing.space4),
                  children: [
                    SettingsSection(
                      title: l10n.settingsHubSection,
                      child: const HubSection(),
                    ),
                    SizedBox(height: QCopySpacing.space4),
                    SettingsSection(
                      title: l10n.settingsFingerprintSection,
                      child: FingerprintSection(
                        onRepair: () => _confirmAndRepair(context, ref),
                      ),
                    ),
                    SizedBox(height: QCopySpacing.space4),
                    SettingsSection(
                      title: l10n.settingsNotificationsSection,
                      child: const NotificationSection(),
                    ),
                    SizedBox(height: QCopySpacing.space4),
                    SettingsSection(
                      title: l10n.settingsAppearanceSection,
                      child: const AppearanceSection(),
                    ),
                    SizedBox(height: QCopySpacing.space4),
                    SettingsSection(
                      title: l10n.settingsLanguageSection,
                      child: const LanguageSection(),
                    ),
                    SizedBox(height: QCopySpacing.space4),
                    SettingsSection(
                      title: l10n.settingsAboutSection,
                      child: const AboutSection(),
                    ),
                    if (Platform.isWindows || Platform.isMacOS) ...[
                      SizedBox(height: QCopySpacing.space4),
                      SettingsSection(
                        title: l10n.settingsAutostart,
                        child: const AutostartSection(),
                      ),
                      SizedBox(height: QCopySpacing.space4),
                      SettingsSection(
                        title: l10n.settingsMinimizeToTray,
                        child: const MinimizeToTraySection(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
