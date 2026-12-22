// T-36 (UI design §6): appearance section — the three-way theme choice
// (follow system / light / dark) as one segmented control, which states
// "exactly one of these" better than loose chips. Writing [themeModeProvider]
// takes effect immediately; the page-level [AnimatedTheme] renders the 200ms
// transition (see settings_page.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// The appearance section (AC-T36-4).
class AppearanceSection extends ConsumerWidget {
  /// Constructs the section.
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final mode = ref.watch(themeModeProvider);

    void select(ThemeMode next) =>
        ref.read(themeModeProvider.notifier).state = next;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsTile(
          title: l10n.settingsThemeLabel,
          icon: Icons.brightness_6_outlined,
          iconTone: QCopyTone.brand,
          child: SettingsControlBox(
          child: SegmentedButton<ThemeMode>(
            selected: {mode},
            // 2026-12-20 用户指令「移除对勾」：选中态由高亮表达，不再画 ✓
            // （对勾还挤得窄段标签换行——背景主题的「暮色」就折成了两行）。
            showSelectedIcon: false,
            segments: [
              // Labels only: three icons plus "Follow system" truncates inside
              // a phone-width segment.
              ButtonSegment(
                value: ThemeMode.system,
                label: Text(l10n.settingsThemeSystem),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                label: Text(l10n.settingsThemeLight),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                label: Text(l10n.settingsThemeDark),
              ),
            ],
            onSelectionChanged: (set) => select(set.first),
          ),
          ),
        ),
      ],
    );
  }
}
