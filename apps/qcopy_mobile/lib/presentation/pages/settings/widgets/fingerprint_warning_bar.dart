// T-36 (UI design §6): fingerprint-mismatch warning banner (AC-T36-5).
//
// A SessionFingerprintMismatch event (the hub's fingerprint changed since
// pairing — possibly a MITM) raises this banner at the top of the settings
// page. Its single 重新配对 action reuses the page-level danger-dialog
// policy (see SettingsPage._confirmAndRepair): confirm → clear trust →
// /pairing.
//
// Same visual language as MissedFilesBanner (T-34): warning-toned border on
// a surface container. Data-driven via [settingsFingerprintMismatchProvider]
// — the banner disappears when a later event lowers the flag.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/settings/settings_providers.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// How long the re-pair action stays locked after firing (flutter-dev 规范:
/// 按钮防抖). State-owned leading-edge throttle timer, canceled on dispose.
@visibleForTesting
const Duration kFingerprintWarningThrottle = Duration(milliseconds: 500);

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
    final warning = theme.brightness == Brightness.dark
        ? QCopyColors.warningDark
        : QCopyColors.warningLight;

    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(
          QCopySpacing.space4,
          QCopySpacing.space3,
          QCopySpacing.space4,
          0,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: QCopySpacing.space3,
          vertical: QCopySpacing.space2,
        ),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(QCopyRadius.lg),
          border: Border.all(color: warning),
        ),
        child: Row(
          children: [
            Icon(Icons.fingerprint, color: warning),
            const SizedBox(width: QCopySpacing.space2),
            Expanded(
              child: Text(
                l10n.settingsFingerprintWarning,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurface),
              ),
            ),
            TextButton(
              onPressed: _runThrottled,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: QCopySpacing.space2,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: warning,
                textStyle: theme.textTheme.labelLarge,
              ),
              child: Text(l10n.settingsRePair),
            ),
          ],
        ),
      ),
    );
  }
}
