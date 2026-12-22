// T-2 (liquid glass): the 背景 preset row inside the merged 偏好 section.
//
// One SettingsTile with a four-segment SegmentedButton (AA-3: 首发四套 —
// 晨光/苔原/暮色/墨色), mirroring the sibling appearance row's shape. Writes
// flow through two mirrors like every settings row:
//   1. the glass prefs store (`window_prefs.json` → `backgroundPreset`),
//   2. glassPrefsProvider — the in-memory mirror the shell backdrop reads.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/glass/glass_prefs_providers.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// The 背景 preset section.
class GlassBackgroundSection extends ConsumerWidget {
  /// Creates the section.
  const GlassBackgroundSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final preset =
        ref.watch(glassPrefsProvider).valueOrNull ?? GlassPreset.auroraDawn;

    void select(GlassPreset next) {
      ref.read(glassPrefsProvider.notifier).updatePreset(next);
    }

    return SettingsTile(
      title: l10n.settingsGlassBackgroundLabel,
      icon: Icons.palette_outlined,
      child: SettingsControlBox(
        child: SegmentedButton<GlassPreset>(
          selected: {preset},
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: GlassPreset.auroraDawn,
              label: Text(l10n.glassPresetDawn),
            ),
            ButtonSegment(
              value: GlassPreset.tundra,
              label: Text(l10n.glassPresetTundra),
            ),
            ButtonSegment(
              value: GlassPreset.dusk,
              label: Text(l10n.glassPresetDusk),
            ),
            ButtonSegment(
              value: GlassPreset.ink,
              label: Text(l10n.glassPresetInk),
            ),
          ],
          onSelectionChanged: (set) => select(set.first),
        ),
      ),
    );
  }
}
