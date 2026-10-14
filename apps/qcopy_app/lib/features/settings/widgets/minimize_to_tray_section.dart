/// 「点击关闭最小化到托盘」toggle (desktop only): the Settings switch writes
/// the choice to the persisted [WindowPreferences] AND the process-wide
/// [minimizeToTraySetting] notifier that `main.dart`'s resident window
/// listener reads — ON: ✕ hides to the tray; OFF: ✕ really quits.
///
/// The settings page already frames this in a titled SettingsSection card —
/// the row carries only the hint + switch (same shape as AutostartSection).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/desktop_providers.dart'
    show windowPreferences;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/services/window_preferences.dart';

/// Desktop-only minimize-to-tray toggle row.
class MinimizeToTraySection extends ConsumerStatefulWidget {
  /// Creates the row. [prefs] is injectable (tests use a memory double).
  const MinimizeToTraySection({super.key, WindowPreferences? prefs})
      : _prefs = prefs;

  final WindowPreferences? _prefs;

  @override
  ConsumerState<MinimizeToTraySection> createState() =>
      _MinimizeToTraySectionState();
}

class _MinimizeToTraySectionState extends ConsumerState<MinimizeToTraySection> {
  bool? _enabled;

  WindowPreferences get _prefs => widget._prefs ?? windowPreferences;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await _prefs.loadMinimizeToTray();
    if (mounted) setState(() => _enabled = enabled);
  }

  Future<void> _toggle(bool enabled) async {
    // Runtime first: the resident window listener reads the notifier, so the
    // next minimize honours the new value immediately.
    minimizeToTraySetting.value = enabled;
    await _prefs.saveMinimizeToTray(enabled);
    if (mounted) setState(() => _enabled = enabled);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final enabled = _enabled ?? true;
    return Row(
      children: [
        Expanded(
          // The hint states what ✕ does RIGHT NOW, so flipping the switch
          // answers the question again instead of repeating one sentence that
          // only fits half the states.
          child: Text(
            enabled
                ? l10n.settingsMinimizeToTrayHintOn
                : l10n.settingsMinimizeToTrayHintOff,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        Semantics(
          label: l10n.settingsMinimizeToTray,
          toggled: enabled,
          child: Switch(
            value: enabled,
            onChanged: _toggle,
          ),
        ),
      ],
    );
  }
}
