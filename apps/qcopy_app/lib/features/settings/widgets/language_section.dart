// T-36 (UI design §6): language section — follow system / 简体中文 / English as
// a picked list (trailing check on the active row). A list instead of a
// segmented control because the three labels differ a lot in width per locale,
// and a row can never truncate a language name.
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

    final options = <(AppLanguageChoice, String, IconData)>[
      (
        AppLanguageChoice.system,
        l10n.settingsLanguageSystem,
        Icons.brightness_auto
      ),
      (
        AppLanguageChoice.chinese,
        l10n.settingsLanguageChinese,
        Icons.translate
      ),
      (AppLanguageChoice.english, l10n.settingsLanguageEnglish, Icons.language),
    ];

    return SettingsGroup(
      icon: Icons.translate,
      title: l10n.settingsLanguageSection,
      children: [
        for (final (value, label, icon) in options)
          SettingsTile(
            title: label,
            selected: value == choice,
            icon: icon,
            iconTone: value == choice ? QCopyTone.brand : QCopyTone.neutral,
            onTap: () => select(value),
            trailing: value == choice
                ? Icon(
                    Icons.check,
                    size: QCopyIconSize.md,
                    color: qcopyToneColor(
                      QCopyTone.brand,
                      Theme.of(context).brightness,
                    ),
                  )
                : null,
          ),
      ],
    );
  }
}
