/// Settings page (route `/settings`, T-36 / UI design §6).
///
/// A grouped list, ordered by what a user comes here to answer: *am I
/// connected* (status card), *to what* (hub address + probe), *is it my hub*
/// (fingerprint + re-pair), then preferences (notifications, theme, language,
/// desktop auto-start) and finally build info. Six groups with instant-apply
/// semantics (no save button): every mutation writes a provider the shell or
/// the sync layer already watches.
///
/// The page owns the re-pair policy shared by the fingerprint section's
/// paired rows and the mismatch warning banner: a danger confirmation dialog,
/// then [SettingsNotifier.repairPairing] (clears local trust) and a push to
/// `/pairing/guide`. The UNPAIRED start-pairing tile is a different policy:
/// a direct push into the pairing flow with no dialog (nothing to clear,
/// 2026-11-28).
///
/// AC-T36-4: theme changes animate through a page-level [AnimatedTheme]
/// (200ms, ease-in-out; snaps to zero under reduce-motion).
library;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/about_section.dart';
import 'package:qcopy_app/features/settings/widgets/appearance_section.dart';
import 'package:qcopy_app/features/settings/widgets/connection_status_card.dart';
import 'package:qcopy_app/features/settings/widgets/fingerprint_section.dart';
import 'package:qcopy_app/features/settings/widgets/fingerprint_warning_bar.dart';
import 'package:qcopy_app/features/settings/widgets/hub_section.dart';
import 'package:qcopy_app/features/settings/widgets/hotkey_section.dart';
import 'package:qcopy_app/features/settings/widgets/language_section.dart';
import 'package:qcopy_app/features/settings/widgets/notification_section.dart';
import 'package:qcopy_app/features/settings/widgets/widget_section.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'dart:io' show Platform;
import 'package:qcopy_app/features/settings/widgets/autostart_section.dart';
import 'package:qcopy_app/features/settings/widgets/minimize_to_tray_section.dart';
import 'package:qcopy_app/features/settings/widgets/sync_limit_section.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';

/// Theme transition duration — 200ms is pinned by AC-T36-4 (UI design §6).
const Duration kThemeTransitionDuration = Duration(milliseconds: 200);

/// Settings page (route `/settings`), entered from the assistant gear icon.
class SettingsPage extends ConsumerWidget {
  /// Constructs the page.
  const SettingsPage({super.key});

  /// Danger confirm → clear trust → /pairing (AC-T36-2).
  Future<void> _confirmAndRepair(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final danger = qcopyToneColor(QCopyTone.danger, theme.brightness);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: danger),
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
    await Navigator.of(context).pushNamed(Routes.pairingGuide);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isDesktop = Platform.isWindows || Platform.isMacOS;
    // The runtime notification prompt is a mobile entitlement (Android's
    // POST_NOTIFICATIONS, iOS's UNUserNotificationCenter request); this mirrors
    // the mobileNotificationsProvider gate so the desktop page never renders
    // the section against a provider that throws.
    final isMobileHost = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;

    return AnimatedTheme(
      data: theme,
      duration: disableAnimations ? Duration.zero : kThemeTransitionDuration,
      curve: QCopyMotion.easeInOut,
      // Config/guide family surface (style guide §11.1): the page reads as the
      // macOS grouped list, so shared widgets under it take the macos shape.
      child: QCopyStyleScope.macos(
        child: Scaffold(
          // 需求 8: 桌面/平板端由左 rail 承载导航，页内不需要标题栏与返回；
          // 手机（无 rail 的 shell mode）保持 AppBar（AC5 零回归）。
          appBar: QCopyShellScope.modeOf(context) == QCopyShellMode.none
              ? AppBar(title: Text(l10n.settingsTitle))
              : null,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // AC-T36-5: mismatch warning leads the page (self-hiding).
                FingerprintWarningBar(
                  onRepair: () => _confirmAndRepair(context, ref),
                ),
                Expanded(
                  child: Center(
                    // The same route renders in a resizable desktop window; cap
                    // the measure so rows stay readable when maximised.
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: QCopySettingsDimens.maxContentWidth,
                      ),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(
                          QCopySpacing.space4,
                          QCopySpacing.space3,
                          QCopySpacing.space4,
                          QCopySpacing.space8,
                        ),
                        children: [
                          SettingsGroup(
                            icon: Icons.monitor_heart_outlined,
                            title: l10n.settingsStatusSection,
                            children: const [ConnectionStatusCard()],
                          ),
                          SizedBox(height: QCopySpacing.space5),
                          const HubSection(),
                          SizedBox(height: QCopySpacing.space5),
                          FingerprintSection(
                            onRepair: () => _confirmAndRepair(context, ref),
                            // Unpaired start-pairing entry: a DIRECT push —
                            // nothing to clear, so the danger dialog that
                            // guards the re-pair rows must not gate it
                            // (2026-11-28).
                            onStartPairing: () {
                              Navigator.of(context)
                                  .pushNamed(Routes.pairingGuide);
                            },
                          ),
                          if (isMobileHost) ...[
                            SizedBox(height: QCopySpacing.space5),
                            const NotificationSection(),
                          ],
                          SizedBox(height: QCopySpacing.space5),
                          const AppearanceSection(),
                          SizedBox(height: QCopySpacing.space5),
                          const LanguageSection(),
                          if (isDesktop) ...[
                            SizedBox(height: QCopySpacing.space5),
                            const AutostartSection(),
                            SizedBox(height: QCopySpacing.space5),
                            const MinimizeToTraySection(),
                            SizedBox(height: QCopySpacing.space5),
                            SizedBox(height: QCopySpacing.space5),
                            const SyncLimitSection(),
                            SizedBox(height: QCopySpacing.space5),
                            const HotkeySection(),
                          ],
                          // One-tap pin of the QCopy widgets (widget round
                          // 12): Android only — requestPinAppWidget is an
                          // Android API and the section is useless elsewhere.
                          if (Platform.isAndroid) ...[
                            SizedBox(height: QCopySpacing.space5),
                            const WidgetSection(),
                            SizedBox(height: QCopySpacing.space5),
                          ],
                          SizedBox(height: QCopySpacing.space5),
                          const AboutSection(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
