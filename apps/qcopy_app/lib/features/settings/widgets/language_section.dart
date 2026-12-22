// T-36 (UI design §6): language section — follow system / 简体中文 / English
// as one segmented control, the same shape the theme choice above uses:
// exactly one of three short, self-evident labels. (An earlier list form was
// rejected in favour of coherence with the adjacent control — the language
// names are endonyms, so their segment widths are stable across locales.)
// Writing [settingsLocaleProvider] re-localizes the whole shell on the next
// frame (the MaterialApp watches it — instant switch, no restart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// Resolves the current choice from the locale override.
AppLanguageChoice _choiceOf(Locale? locale) {
  if (locale == null) return AppLanguageChoice.system;
  if (locale.languageCode == 'zh') return AppLanguageChoice.chinese;
  return AppLanguageChoice.english;
}

/// The language section (AC-T36-4).
class LanguageSection extends ConsumerWidget {
  /// Constructs the section.
  const LanguageSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final choice = _choiceOf(ref.watch(settingsLocaleProvider));

    void select(AppLanguageChoice next) {
      ref.read(settingsLocaleProvider.notifier).state = switch (next) {
        AppLanguageChoice.system => null,
        AppLanguageChoice.chinese => const Locale('zh'),
        AppLanguageChoice.english => const Locale('en'),
      };
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsTile(
          title: l10n.settingsLanguageLabel,
          icon: Icons.translate,
          iconTone: QCopyTone.brand,
          child: SettingsControlBox(
          child: SegmentedButton<AppLanguageChoice>(
            selected: {choice},
            // 2026-12-20 用户指令「移除对勾」：选中态由高亮表达。
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: AppLanguageChoice.system,
                label: Text(l10n.settingsLanguageSystem),
              ),
              ButtonSegment(
                value: AppLanguageChoice.chinese,
                label: Text(l10n.settingsLanguageChinese),
              ),
              ButtonSegment(
                value: AppLanguageChoice.english,
                label: Text(l10n.settingsLanguageEnglish),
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
