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

  @override
  String get shareSending => 'Sending…';

  @override
  String get shareSent => 'Sent';

  @override
  String get shareDuplicate => 'Synced (duplicate)';

  @override
  String get shareQueued => 'Queued — will send when back online';

  @override
  String get shareDeduped => 'Unchanged, skipped';

  @override
  String get shareFailed => 'Send failed';

  @override
  String shareSyncedItems(int count) {
    return 'Synced $count items';
  }

  @override
  String get shareRetryAction => 'Retry';

  @override
  String get toastReceivedText => 'Text received';

  @override
  String get toastReceivedImage => 'Image received';

  @override
  String get toastDismissTooltip => 'Dismiss';

  @override
  String bannerMissedFilesTitle(int count) {
    return '$count new files are kept here while notifications are off';
  }

  @override
  String get bannerMissedFilesView => 'View';

  @override
  String get bannerMissedFilesEnable => 'Turn on notifications';

  @override
  String get notificationFileTitle => 'QCopy received a file';

  @override
  String notificationFileBody(String name, String size, String device) {
    return '$name · $size · from $device';
  }

  @override
  String notificationSummaryTitle(int count) {
    return '$count new files received';
  }

  @override
  String notificationSummaryBody(String files) {
    return '$files';
  }
}
