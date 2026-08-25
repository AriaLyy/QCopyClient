// T-36 (UI design §6): notifications settings section — the
// POST_NOTIFICATIONS status row (granted ✓ / not granted ⚠ + the enable
// action).
//
// The enable action re-requests the permission through the T-34 seam
// ([requestNotificationsProvider]). Jumping directly into the system
// notification-settings screen would need an app-settings plugin — the
// accepted stand-in is the permission re-request (T-34 遗留问题 decision,
// recorded again in the T-36 legacy list).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/data/platform/android_notifications.dart';
import 'package:qcopy_mobile/di/broadcast_providers.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/settings/settings_providers.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// How long the enable action stays locked after firing (flutter-dev 规范:
/// 按钮防抖).
@visibleForTesting
const Duration kEnableNotificationsThrottle = Duration(milliseconds: 500);

/// The notifications permission section (AC-T36-3).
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
    final theme = Theme.of(context);
    final statusAsync = ref.watch(notificationPermissionStatusProvider);

    // granted → enabled row; anything else (denied / unknown / loading /
    // channel error) renders the not-enabled look — the safe default for a
    // permission surface.
    final granted =
        statusAsync.valueOrNull == NotificationPermissionStatus.granted;

    final statusColor = granted
        ? (theme.brightness == Brightness.light
            ? QCopyColors.successLight
            : QCopyColors.successDark)
        : (theme.brightness == Brightness.light
            ? QCopyColors.warningLight
            : QCopyColors.warningDark);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.settingsNotificationsLabel, style: theme.textTheme.bodyMedium),
        SizedBox(height: QCopySpacing.space2),
        Row(
          children: [
            Icon(
              granted ? Icons.check_circle : Icons.warning_amber_rounded,
              color: statusColor,
              size: 20,
            ),
            const SizedBox(width: QCopySpacing.space2),
            Expanded(
              child: Text(
                granted
                    ? l10n.settingsNotificationsEnabled
                    : l10n.settingsNotificationsDisabled,
                style: theme.textTheme.bodySmall?.copyWith(color: statusColor),
              ),
            ),
            if (!granted)
              SizedBox(
                height: QCopyMobileDimens.touchTargetMin,
                child: TextButton(
                  onPressed: _actionAllowed
                      ? () => _runThrottled(_enable)
                      : null,
                  child: Text(l10n.settingsNotificationsEnableAction),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
