// T-36 (UI design §6): fingerprint & trust group — the trusted hub fingerprint
// (monospace, selectable, copyable) or the "not paired yet" entry, plus the
// re-pair action kept as the last, danger-toned row of the card so a destructive
// control never sits next than a routine one. The confirm dialog and the
// /pairing navigation stay with the page (injected as [onRepair]).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// How long the copy action stays locked after firing (flutter-dev 规范:
/// 按钮防抖).
@visibleForTesting
const Duration kCopyThrottle = Duration(milliseconds: 500);

/// The fingerprint & trust group (AC-T36-2).
class FingerprintSection extends ConsumerStatefulWidget {
  /// Constructs the section.
  const FingerprintSection({super.key, required this.onRepair});

  /// Invoked for both the re-pair and the start-pairing rows (the page owns
  /// the danger dialog + /pairing navigation).
  final VoidCallback onRepair;

  @override
  ConsumerState<FingerprintSection> createState() => _FingerprintSectionState();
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
    _throttleTimer = Timer(kCopyThrottle, () {
      _actionAllowed = true;
      if (mounted) setState(() {});
    });
    action();
  }

  Future<void> _copy(String raw) async {
    await Clipboard.setData(ClipboardData(text: raw));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content:
              Text(AppLocalizations.of(context)!.settingsFingerprintCopied),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(settingsNotifierProvider).valueOrNull;
    final display = settings?.fingerprintDisplay;

    if (display == null) {
      // Unpaired: no trusted fingerprint exists yet — the group becomes the
      // single entry into pairing.
      return SettingsGroup(
        icon: Icons.fingerprint,
        title: l10n.settingsFingerprintSection,
        children: [
          SettingsTile(
            title: l10n.settingsStartPairing,
            subtitle: l10n.settingsFingerprintNone,
            icon: Icons.add_link,
            iconTone: QCopyTone.brand,
            onTap: widget.onRepair,
          ),
        ],
      );
    }

    return SettingsGroup(
      icon: Icons.fingerprint,
      title: l10n.settingsFingerprintSection,
      footer: l10n.settingsFingerprintHint,
      children: [
        SettingsTile(
          title: l10n.settingsFingerprintLabel,
          icon: Icons.verified_user_outlined,
          iconTone: QCopyTone.brand,
          child: SettingsValueChip(
            value: display,
            selectable: true,
            copyTooltip: l10n.settingsCopyFingerprint,
            // The chip previews the first 8 bytes for eyeballing against the
            // dashboard; the copy action hands over the full stored value.
            onCopy: _actionAllowed
                ? () =>
                    _runThrottled(() => _copy(settings?.fingerprint ?? display))
                : null,
          ),
        ),
        SettingsTile(
          key: const ValueKey('settings-repair-row'),
          title: l10n.settingsRePair,
          icon: Icons.warning_amber_rounded,
          iconTone: QCopyTone.danger,
          tone: QCopyTone.danger,
          onTap: widget.onRepair,
        ),
      ],
    );
  }
}
