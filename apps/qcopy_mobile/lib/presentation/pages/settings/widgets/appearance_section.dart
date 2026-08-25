// T-36 (UI design §6): appearance section — the three-way theme choice
// (follow system / light / dark). Writing [themeModeProvider] takes effect
// immediately; the page-level [AnimatedTheme] renders the 200ms transition
// (see settings_page.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/settings/settings_providers.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

/// The appearance section (AC-T36-4).
class AppearanceSection extends ConsumerWidget {
  /// Constructs the section.
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final mode = ref.watch(themeModeProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.settingsThemeLabel, style: theme.textTheme.bodyMedium),
        SizedBox(height: QCopySpacing.space2),
        Wrap(
          spacing: QCopySpacing.space2,
          children: [
            ChoiceChip(
              label: Text(l10n.settingsThemeSystem),
              selected: mode == ThemeMode.system,
              onSelected: (_) => ref.read(themeModeProvider.notifier).state =
                  ThemeMode.system,
            ),
            ChoiceChip(
              label: Text(l10n.settingsThemeLight),
              selected: mode == ThemeMode.light,
              onSelected: (_) => ref.read(themeModeProvider.notifier).state =
                  ThemeMode.light,
            ),
            ChoiceChip(
              label: Text(l10n.settingsThemeDark),
              selected: mode == ThemeMode.dark,
              onSelected: (_) => ref.read(themeModeProvider.notifier).state =
                  ThemeMode.dark,
            ),
          ],
        ),
      ],
    );
  }
}
