/// 液态玻璃 B: background preset picker (T-2 AA-4) — the four aurora
/// palettes from the B-final design (晨光 / 苔原 / 暮色 / 墨色). Writes
/// [glassPrefsProvider] (persisted, applies instantly). Structured exactly
/// like [AppearanceSection] — SettingsTile + SegmentedButton — so the row
/// aligns with its siblings.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/glass/glass_preset.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/data/glass/glass_providers.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';

/// Chinese display names straight from the B-final design (core.js
/// `core.palettes`); the settings module has no l10n entries for these yet.
/// 纯色 (2026-12-17 用户追加): no aurora — a plain base fill.
const Map<GlassPreset, String> _kPresetNames = {
  GlassPreset.auroraDawn: '晨光',
  GlassPreset.tundra: '苔原',
  GlassPreset.dusk: '暮色',
  GlassPreset.ink: '墨色',
  GlassPreset.solid: '纯色',
};

/// One SettingsTile row: 背景主题 + the four-preset segmented control.
class BackgroundSection extends ConsumerWidget {
  const BackgroundSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preset = ref.watch(glassPrefsProvider);

    void select(GlassPreset next) =>
        ref.read(glassPrefsProvider.notifier).updatePreset(next);

    return SettingsTile(
      title: '背景主题',
      icon: Icons.palette_outlined,
      iconTone: QCopyTone.brand,
      child: SegmentedButton<GlassPreset>(
        selected: {preset},
        // 2026-12-20 用户指令「移除对勾」：选中态由高亮表达（对勾还把窄段
        // 的「暮色」挤成两行）。
        showSelectedIcon: false,
        segments: [
          for (final entry in _kPresetNames.entries)
            ButtonSegment(
              value: entry.key,
              label: Text(entry.value),
            ),
        ],
        onSelectionChanged: (set) => select(set.first),
      ),
    );
  }
}
