// T-36 (UI design §6): fingerprint-mismatch warning banner (AC-T36-5).
//
// A SessionFingerprintMismatch event (the hub's fingerprint changed since
// pairing — possibly a MITM) raises this banner above the settings list. It is
// pinned outside the scroll view so it cannot be scrolled away, states what
// happened plus what to do, and its single 重新配对 action reuses the
// page-level danger-dialog policy (see SettingsPage._confirmAndRepair).
//
// Data-driven via [settingsFingerprintMismatchProvider] — the banner disappears
// when a later event lowers the flag.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// How long the re-pair action stays locked after firing (flutter-dev 规范:
/// 按钮防抖). State-owned leading-edge throttle timer, canceled on dispose.
@visibleForTesting
const Duration kFingerprintWarningThrottle = Duration(milliseconds: 500);

/// Test/semantics handle for the banner's repair affordance.
const Key kRepairFromBannerKey = ValueKey('settings-repair-banner');

/// The fingerprint-mismatch warning banner (AC-T36-5).
class FingerprintWarningBar extends ConsumerStatefulWidget {
  /// Constructs the banner; [onRepair] launches the shared re-pair policy.
  const FingerprintWarningBar({required this.onRepair, super.key});

  /// Opens the danger confirmation dialog (SettingsPage._confirmAndRepair).
  final VoidCallback onRepair;

  @override
  ConsumerState<FingerprintWarningBar> createState() =>
      _FingerprintWarningBarState();
}

class _FingerprintWarningBarState extends ConsumerState<FingerprintWarningBar> {
  Timer? _throttleTimer;
  bool _actionAllowed = true;

  @override
  void dispose() {
    _throttleTimer?.cancel();
    super.dispose();
  }

  /// Leading-edge throttle: the first tap fires, taps inside the window are
  /// dropped (the dialog is modal, so repeats are redundant anyway).
  void _runThrottled() {
    if (!_actionAllowed) return;
    _actionAllowed = false;
    _throttleTimer?.cancel();
    _throttleTimer = Timer(kFingerprintWarningThrottle, () {
      if (mounted) _actionAllowed = true;
    });
    widget.onRepair();
  }

  @override
  Widget build(BuildContext context) {
    // The session seam may still be a placeholder (syncSessionConfigProvider
    // throws until the T-32/T-36 startup wiring lands); Riverpod propagates
    // the dependency error through the watch. No session → no banner, and
    // the page stays usable instead of crashing.
    bool mismatch;
    try {
      mismatch = ref.watch(settingsFingerprintMismatchProvider);
    } catch (_) {
      mismatch = false;
    }
    if (!mismatch) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final danger = qcopyToneColor(QCopyTone.danger, theme.brightness);

    return Semantics(
      container: true,
      liveRegion: true,
      label: l10n.settingsFingerprintWarning,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(
          QCopySpacing.space4,
          QCopySpacing.space3,
          QCopySpacing.space4,
          0,
        ),
        padding: const EdgeInsets.all(QCopySpacing.space3),
        decoration: BoxDecoration(
          color: qcopyToneContainer(QCopyTone.danger, theme.brightness),
          borderRadius: BorderRadius.circular(QCopyRadius.lg),
          border: Border.all(color: danger.withValues(alpha: 0.45)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(Icons.fingerprint, size: 20, color: danger),
            const SizedBox(width: QCopySpacing.space3),
            Expanded(
              child: Text(
                l10n.settingsFingerprintWarning,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurface),
              ),
            ),
            const SizedBox(width: QCopySpacing.space2),
            FilledButton(
              key: kRepairFromBannerKey,
              onPressed: _runThrottled,
              style: FilledButton.styleFrom(
                backgroundColor: danger,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(
                  horizontal: QCopySpacing.space3,
                ),
              ),
              child: Text(l10n.settingsRePair),
            ),
          ],
        ),
      ),
    );
  }
}
