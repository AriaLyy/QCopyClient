import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'QCopy';

  @override
  String get bootChecking => 'Preparing QCopy…';

  @override
  String get assistantTitle => 'QCopy';

  @override
  String get assistantEmptyBody => 'Nothing synced yet — pair with your hub to get started';

  @override
  String get assistantSettingsTooltip => 'Settings';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsScaffoldBody => 'Settings sections arrive in an upcoming release';

  @override
  String get pairingTitle => 'Scan to pair';

  @override
  String get pairingBody => 'Pair with the QCopy hub to sync your clipboard and files';

  @override
  String get pairingManualEntry => 'Manual setup';

  @override
  String get pairingManualTitle => 'Manual setup';

  @override
  String get pairingManualBody => 'Enter the hub address and a one-time code to pair';

  @override
  String get revokedTitle => 'Device removed';

  @override
  String get revokedBody => 'This device was removed from the hub. Pair again to continue.';

  @override
  String get revokedRepairAction => 'Pair again';
}
