import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'QCopy';

  @override
  String get statusOnline => 'Connected';

  @override
  String get statusReconnecting => 'Reconnecting…';

  @override
  String get statusOffline => 'Disconnected';

  @override
  String get statusPairing => 'Pairing';

  @override
  String get statusPaused => 'Sync paused';

  @override
  String get bootPlaceholder => 'QCopy Desktop — starting up';

  @override
  String get trayTooltipOnline => 'QCopy — Connected';

  @override
  String trayTooltipReconnecting(int attempt, int seconds) {
    return 'QCopy — Reconnecting… (attempt $attempt, retry in ${seconds}s)';
  }

  @override
  String trayTooltipReconnectingNoCountdown(int attempt) {
    return 'QCopy — Reconnecting… (attempt $attempt)';
  }

  @override
  String get trayTooltipOffline => 'QCopy — Disconnected · offline changes will sync after reconnect';

  @override
  String get trayTooltipPairing => 'QCopy — Pairing';

  @override
  String get trayTooltipPaused => 'QCopy — Sync paused';

  @override
  String get trayMenuOpenPopup => 'Open history popup';

  @override
  String get trayMenuStatusConnected => '● Connected';

  @override
  String get trayMenuStatusReconnecting => '● Reconnecting';

  @override
  String get trayMenuStatusDisconnected => '● Disconnected';

  @override
  String get trayMenuStatusPairing => '● Pairing';

  @override
  String get trayMenuStatusPaused => '● Paused';

  @override
  String get trayMenuPause => 'Pause sync';

  @override
  String get trayMenuResume => 'Resume sync';

  @override
  String get trayMenuSettings => 'Settings…';

  @override
  String get trayMenuRepairPairing => 'Repair pairing…';

  @override
  String get trayMenuQuit => 'Quit QCopy';

  @override
  String get trayKickedToast => 'This device has been revoked';
}
