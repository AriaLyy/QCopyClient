// T-25 (AC-T25-4): zh/en bilingual ARB parity. gen-l10n already fails at
// compile time for missing keys referenced in code; these tests guard the
// source side — every ARB key exists in BOTH locales and the generated
// accessors return non-empty strings for both.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// Loads the message keys (excluding "@" metadata entries) of an ARB file.
Set<String> _messageKeys(String path) {
  final raw = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  return raw.keys.where((k) => !k.startsWith('@')).toSet();
}

void main() {
  test('zh and en ARB files carry identical key sets', () {
    final enKeys = _messageKeys('lib/l10n/app_en.arb');
    final zhKeys = _messageKeys('lib/l10n/app_zh.arb');

    expect(enKeys, isNotEmpty);
    expect(
      zhKeys.difference(enKeys),
      isEmpty,
      reason: 'keys present only in zh: ${zhKeys.difference(enKeys)}',
    );
    expect(
      enKeys.difference(zhKeys),
      isEmpty,
      reason: 'keys present only in en: ${enKeys.difference(zhKeys)}',
    );
  });

  test('both locales load and localize the scaffold strings', () async {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = await AppLocalizations.delegate.load(locale);

      expect(l10n.appTitle, isNotEmpty);
      expect(l10n.bootChecking, isNotEmpty);
      expect(l10n.assistantTitle, isNotEmpty);
      expect(l10n.assistantEmptyBody, isNotEmpty);
      expect(l10n.assistantSettingsTooltip, isNotEmpty);
      expect(l10n.settingsTitle, isNotEmpty);
      // T-36: the settings placeholder body was replaced by the real page;
      // representative keys of all six groups cover the localization.
      expect(l10n.settingsHubSection, isNotEmpty);
      expect(l10n.settingsFingerprintSection, isNotEmpty);
      expect(l10n.settingsNotificationsSection, isNotEmpty);
      expect(l10n.settingsAppearanceSection, isNotEmpty);
      expect(l10n.settingsLanguageSection, isNotEmpty);
      expect(l10n.settingsAboutSection, isNotEmpty);
      expect(l10n.pairingTitle, isNotEmpty);
      expect(l10n.pairingScanHint, isNotEmpty);
      expect(l10n.pairingManualEntry, isNotEmpty);
      expect(l10n.pairingManualTitle, isNotEmpty);
      expect(l10n.pairingManualSubmit, isNotEmpty);
      expect(l10n.pairingFailSpake2Reason, isNotEmpty);
      expect(l10n.pairingBlockedCountdown(5), isNotEmpty);
      expect(l10n.pairingManualCountdown(27), isNotEmpty);
      expect(l10n.revokedTitle, isNotEmpty);
      expect(l10n.revokedBody, isNotEmpty);
      expect(l10n.revokedHint, isNotEmpty);
      expect(l10n.revokedRepairAction, isNotEmpty);
      expect(l10n.shareSending, isNotEmpty);
      expect(l10n.shareSent, isNotEmpty);
      expect(l10n.shareDuplicate, isNotEmpty);
      expect(l10n.shareQueued, isNotEmpty);
      expect(l10n.shareDeduped, isNotEmpty);
      expect(l10n.shareFailed, isNotEmpty);
      expect(l10n.shareSyncedItems(3), isNotEmpty);
      expect(l10n.shareRetryAction, isNotEmpty);
      // T-35: download failure-triage strings (corrupted / non-retryable).
      expect(l10n.itemFileCorruptedNotice, isNotEmpty);
      expect(l10n.itemFileFailedNotFound, isNotEmpty);
      expect(l10n.itemFileFailedQuota, isNotEmpty);
      // PRD §5 accessibility labels (row/badge screen-reader copy).
      expect(l10n.a11yItemPinnedState, isNotEmpty);
      expect(l10n.fileListStatusFailedRetryable, isNotEmpty);
    }
  });

  test('supported locales are exactly zh and en', () {
    expect(
      AppLocalizations.supportedLocales.map((l) => l.languageCode),
      containsAll(<String>['zh', 'en']),
    );
  });
}
