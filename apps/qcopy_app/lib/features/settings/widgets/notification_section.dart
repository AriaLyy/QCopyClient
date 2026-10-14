// T-36 (UI design §6): notifications settings group — the POST_NOTIFICATIONS
// status row (granted / not granted) with the enable action.
//
// The enable action re-requests the permission through the T-34 seam
// ([requestNotificationsProvider]). Jumping directly into the system
// notification-settings screen would need an app-settings plugin — the accepted
// stand-in is the permission re-request (T-34 遗留问题 decision, recorded again
// in the T-36 legacy list).
library;

import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/platform/mobile/android_notifications.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// How long the enable action stays locked after firing (flutter-dev 规范:
/// 按钮防抖).
@visibleForTesting
const Duration kEnableNotificationsThrottle = Duration(milliseconds: 500);

/// The notifications permission group (AC-T36-3).
class NotificationSection extends ConsumerStatefulWidget {
  /// Constructs the section.
  const NotificationSection({super.key});

  @override
  ConsumerState<NotificationSection> createState() =>
      _NotificationSectionState();
}

class _NotificationSectionState extends ConsumerState<NotificationSection> {
  bool _actionAllowed = true;
  Timer? _throttleTimer;

  @override
  void dispose() {
    _throttleTimer?.cancel();
    super.dispose();
  }

  /// Re-requests the permission, then refreshes the status row.
  Future<void> _enable() async {
    try {
      await ref.read(requestNotificationsProvider)();

      // Granting flips the platform status — re-read it (T-34 seam decision:
      // re-request instead of a system-settings deep link).
      ref.invalidate(notificationPermissionStatusProvider);
      if (mounted) setState(() {});
    } catch (_) {
      // Channel errors (host VM, missing plugin) keep the row as-is.
    }
  }

  void _runThrottled(VoidCallback action) {
    if (!_actionAllowed) return;
    _actionAllowed = false;
    _throttleTimer?.cancel();
    _throttleTimer = Timer(kEnableNotificationsThrottle, () {
      _actionAllowed = true;
      if (mounted) setState(() {});
    });
    action();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    // granted → enabled row; anything else (denied / unknown / loading /
    // channel error) renders the not-enabled look — the safe default for a
    // permission surface.
    final granted =
        ref.watch(notificationPermissionStatusProvider).valueOrNull ==
            NotificationPermissionStatus.granted;

    return SettingsGroup(
      icon: Icons.notifications_none,
      title: l10n.settingsNotificationsSection,
      footer: l10n.settingsNotificationsHint,
      children: [
        SettingsTile(
          title: l10n.settingsNotificationsLabel,
          subtitle: granted
              ? l10n.settingsNotificationsEnabled
              : l10n.settingsNotificationsDisabled,
          icon: granted ? Icons.check_circle : Icons.warning_amber_rounded,
          iconTone: granted ? QCopyTone.success : QCopyTone.warning,
          trailing: granted
              ? null
              : TextButton(
                  onPressed:
                      _actionAllowed ? () => _runThrottled(_enable) : null,
                  child: Text(l10n.settingsNotificationsEnableAction),
                ),
        ),
      ],
    );
  }
}
