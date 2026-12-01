/// Localized string bundle for the system-tray service (T-19).
///
/// The tray controller is a headless service without a [BuildContext], so it
/// cannot call [AppLocalizations.of] directly. Instead the wiring layer builds
/// a [TrayL10n] once (from the resolved [AppLocalizations]) and injects it.
/// Tests inject [TrayL10n.fixtures] for deterministic English strings.
///
// All strings flow from the ARB (app_en/app_zh) — no hardcoded user-visible
// literals live in the controller.
library;

import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// Immutable collection of every user-visible tray string.
class TrayL10n {
  const TrayL10n({
    required this.tooltipOnline,
    required this.tooltipReconnecting,
    required this.tooltipReconnectingNoCountdown,
    required this.tooltipOffline,
    required this.tooltipPairing,
    required this.tooltipPaused,
    required this.menuOpenPopup,
    required this.menuStatusConnected,
    required this.menuStatusReconnecting,
    required this.menuStatusDisconnected,
    required this.menuStatusPairing,
    required this.menuStatusPaused,
    required this.menuPause,
    required this.menuResume,
    required this.menuFiles,
    required this.menuAssistant,
    required this.menuSettings,
    required this.menuRepairPairing,
    required this.menuQuit,
    required this.kickedToast,
  });

  /// Builds the bundle from resolved [AppLocalizations] (wiring layer).
  factory TrayL10n.fromAppLocalizations(AppLocalizations l10n) {
    return TrayL10n(
      tooltipOnline: l10n.trayTooltipOnline,
      tooltipReconnecting: (attempt, seconds) =>
          l10n.trayTooltipReconnecting(attempt, seconds),
      tooltipReconnectingNoCountdown: (attempt) =>
          l10n.trayTooltipReconnectingNoCountdown(attempt),
      tooltipOffline: l10n.trayTooltipOffline,
      tooltipPairing: l10n.trayTooltipPairing,
      tooltipPaused: l10n.trayTooltipPaused,
      menuOpenPopup: l10n.trayMenuOpenPopup,
      menuStatusConnected: l10n.trayMenuStatusConnected,
      menuStatusReconnecting: l10n.trayMenuStatusReconnecting,
      menuStatusDisconnected: l10n.trayMenuStatusDisconnected,
      menuStatusPairing: l10n.trayMenuStatusPairing,
      menuStatusPaused: l10n.trayMenuStatusPaused,
      menuPause: l10n.trayMenuPause,
      menuResume: l10n.trayMenuResume,
      menuFiles: l10n.trayMenuFiles,
      menuAssistant: l10n.trayMenuAssistant,
      menuSettings: l10n.trayMenuSettings,
      menuRepairPairing: l10n.trayMenuRepairPairing,
      menuQuit: l10n.trayMenuQuit,
      kickedToast: l10n.trayKickedToast,
    );
  }

  /// Deterministic English fixtures for unit tests.
  const TrayL10n.fixtures()
      : tooltipOnline = 'QCopy — Connected',
        tooltipReconnecting = _reconnecting,
        tooltipReconnectingNoCountdown = _reconnectingNoCountdown,
        tooltipOffline = 'QCopy — Disconnected · offline changes will sync after reconnect',
        tooltipPairing = 'QCopy — Pairing',
        tooltipPaused = 'QCopy — Sync paused',
        menuOpenPopup = 'Open history popup',
        menuStatusConnected = '● Connected',
        menuStatusReconnecting = '● Reconnecting',
        menuStatusDisconnected = '● Disconnected',
        menuStatusPairing = '● Pairing',
        menuStatusPaused = '● Paused',
        menuPause = 'Pause sync',
        menuResume = 'Resume sync',
        menuFiles = 'Files',
        menuAssistant = 'Assistant',
        menuSettings = 'Settings…',
        menuRepairPairing = 'Repair pairing…',
        menuQuit = 'Quit QCopy',
        kickedToast = 'This device was blacklisted or removed';

  final String tooltipOnline;
  final String Function(int attempt, int seconds) tooltipReconnecting;
  final String Function(int attempt) tooltipReconnectingNoCountdown;
  final String tooltipOffline;
  final String tooltipPairing;
  final String tooltipPaused;
  final String menuOpenPopup;
  final String menuStatusConnected;
  final String menuStatusReconnecting;
  final String menuStatusDisconnected;
  final String menuStatusPairing;
  final String menuStatusPaused;
  final String menuPause;
  final String menuResume;
  final String menuFiles;
  final String menuAssistant;
  final String menuSettings;
  final String menuRepairPairing;
  final String menuQuit;
  final String kickedToast;

  static String _reconnecting(int attempt, int seconds) =>
      'QCopy — Reconnecting… (attempt $attempt, retry in ${seconds}s)';
  static String _reconnectingNoCountdown(int attempt) =>
      'QCopy — Reconnecting… (attempt $attempt)';
}
