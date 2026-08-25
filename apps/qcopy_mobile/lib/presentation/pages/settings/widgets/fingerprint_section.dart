// T-36 (UI design §6): fingerprint & trust section — the first 8 bytes of
// the trusted server fingerprint (mono, copyable) or the not-paired copy,
// plus the re-pair entry (danger styling; the confirm dialog and navigation
// stay with the page, injected as [onRepair]).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/settings/settings_providers.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// How long the copy action stays locked after firing (flutter-dev 规范:
/// 按钮防抖).
@visibleForTesting
const Duration kCopyThrottle = Duration(milliseconds: 500);

/// The fingerprint & trust section (AC-T36-2).
class FingerprintSection extends ConsumerStatefulWidget {
  /// Constructs the section.
  const FingerprintSection({super.key, required this.onRepair});

  /// Invoked for both the re-pair and the start-pairing buttons (the page
  /// owns the danger dialog + /pairing navigation).
  final VoidCallback onRepair;

  @override
  ConsumerState<FingerprintSection> createState() =>
      _FingerprintSectionState();
}

class _FingerprintSectionState extends ConsumerState<FingerprintSection> {
  bool _actionAllowed = true;
  Timer? _throttleTimer;

  @override
  void dispose() {
    _throttleTimer?.cancel();
    super.dispose();
  }

  void _runThrottled(VoidCallback action) {
    if (!_actionAllowed) return;
    _actionAllowed = false;
    _throttleTimer?.cancel();
    _throttleTimer = Timer(kCopyThrottle, () => _actionAllowed = true);
    action();
  }

  Future<void> _copy(String display) async {
    await Clipboard.setData(ClipboardData(text: display));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.settingsFingerprintCopied),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final display =
        ref.watch(settingsNotifierProvider).valueOrNull?.fingerprintDisplay;

    if (display == null) {
      // Unpaired: no trusted fingerprint exists yet.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.link_off,
                size: 18,
                color: theme.brightness == Brightness.light
                    ? QCopyColors.fgTertiaryLight
                    : QCopyColors.fgTertiaryDark,
              ),
              const SizedBox(width: QCopySpacing.space2),
              Expanded(
                child: Text(
                  l10n.settingsFingerprintNone,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
          SizedBox(height: QCopySpacing.space3),
          SizedBox(
            height: QCopyMobileDimens.touchTargetMin,
            child: FilledButton(
              onPressed: widget.onRepair,
              child: Text(l10n.settingsStartPairing),
            ),
          ),
        ],
      );
    }

    final danger = theme.brightness == Brightness.light
        ? QCopyColors.dangerLight
        : QCopyColors.dangerDark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.settingsFingerprintLabel, style: theme.textTheme.bodySmall),
        SizedBox(height: QCopySpacing.space2),
        Row(
          children: [
            Expanded(
              child: SelectableText(
                display,
                style: TextStyle(
                  fontFamily: QCopyTypography.monoFontFamily,
                  fontSize: QCopyTypographyMobile.titleLg,
                  fontWeight: FontWeight.w600,
                  color: theme.textTheme.titleLarge?.color,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            SizedBox(width: QCopySpacing.space2),
            SizedBox(
              height: QCopyMobileDimens.touchTargetMin,
              child: OutlinedButton(
                onPressed: _actionAllowed
                    ? () => _runThrottled(() => _copy(display))
                    : null,
                child: Text(l10n.settingsCopyFingerprint),
              ),
            ),
          ],
        ),
        SizedBox(height: QCopySpacing.space3),
        SizedBox(
          height: QCopyMobileDimens.touchTargetMin,
          child: OutlinedButton.icon(
            onPressed: widget.onRepair,
            style: OutlinedButton.styleFrom(
              foregroundColor: danger,
              side: BorderSide(color: danger),
            ),
            icon: const Icon(Icons.warning_amber_rounded, size: 18),
            label: Text(l10n.settingsRePair),
          ),
        ),
      ],
    );
  }
}
