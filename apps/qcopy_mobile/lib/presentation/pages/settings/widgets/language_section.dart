// T-36 (UI design §6): language section — follow system / 简体中文 / English.
// Writing [settingsLocaleProvider] re-localizes the whole shell on the next
// frame (the MaterialApp watches it — instant switch, no restart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/settings/settings_providers.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: QCopySpacing.space2,
          children: [
            ChoiceChip(
              label: Text(l10n.settingsLanguageSystem),
              selected: choice == AppLanguageChoice.system,
              onSelected: (_) => select(AppLanguageChoice.system),
            ),
            ChoiceChip(
              label: Text(l10n.settingsLanguageChinese),
              selected: choice == AppLanguageChoice.chinese,
              onSelected: (_) => select(AppLanguageChoice.chinese),
            ),
            ChoiceChip(
              label: Text(l10n.settingsLanguageEnglish),
              selected: choice == AppLanguageChoice.english,
              onSelected: (_) => select(AppLanguageChoice.english),
            ),
          ],
        ),
      ],
    );
  }
}
