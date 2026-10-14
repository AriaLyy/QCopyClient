// Auto-start row (desktop only, T-102): "Launch QCopy at login" switch
// backed by the platform autostart provider (LaunchAgent / registry Run key).
// Hidden on Android — the concept does not exist there.
//
// The settings page already frames this in a titled SettingsSection card
// (header = settingsAutostart), so the row carries only the hint + switch —
// repeating the title inside the card rendered it three times.
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/desktop_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// Desktop-only auto-start toggle row (UI design §5.2).
class AutostartSection extends ConsumerStatefulWidget {
  const AutostartSection({super.key});

  @override
  ConsumerState<AutostartSection> createState() => _AutostartSectionState();
}

class _AutostartSectionState extends ConsumerState<AutostartSection> {
  bool? _enabled;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final enabled = await ref.read(autostartProvider).isEnabled();
      if (mounted) setState(() => _enabled = enabled);
    } catch (_) {
      if (mounted) setState(() => _enabled = false);
    }
  }

  Future<void> _toggle(bool enabled) async {
    final autostart = ref.read(autostartProvider);
    try {
      if (enabled) {
        await autostart.enable(executablePath: Platform.resolvedExecutable);
      } else {
        await autostart.disable();
      }
      if (mounted) setState(() => _enabled = enabled);
    } catch (_) {
      if (mounted) setState(() => _enabled = !enabled);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Row(
      children: [
        Expanded(
          child: Text(
            l10n.settingsAutostartHint,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        Semantics(
          label: l10n.settingsAutostart,
          toggled: _enabled ?? false,
          child: Switch(
            value: _enabled ?? false,
            onChanged: _toggle,
          ),
        ),
      ],
    );
  }
}
