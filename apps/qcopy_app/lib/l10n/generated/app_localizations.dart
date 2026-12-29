import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh')
  ];

  /// Application name shown in the app title and system surfaces.
  ///
  /// In en, this message translates to:
  /// **'QCopy'**
  String get appTitle;

  /// Startup gate placeholder shown while the pairing check resolves.
  ///
  /// In en, this message translates to:
  /// **'Preparing QCopy…'**
  String get bootChecking;

  /// File assistant page (home) AppBar title.
  ///
  /// In en, this message translates to:
  /// **'QCopy'**
  String get assistantTitle;

  /// File assistant scaffold placeholder body before the real list lands (T-33).
  ///
  /// In en, this message translates to:
  /// **'Nothing synced yet — pair a hub to get started'**
  String get assistantEmptyBody;

  /// Semantic label for the AppBar settings gear icon.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get assistantSettingsTooltip;

  /// Settings page AppBar title.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// Settings section header: hub connection (T-36).
  ///
  /// In en, this message translates to:
  /// **'Hub'**
  String get settingsHubSection;

  /// Label above the hub host:port input (T-36).
  ///
  /// In en, this message translates to:
  /// **'Hub address'**
  String get settingsHostLabel;

  /// Placeholder hint of the hub host:port input (T-36).
  ///
  /// In en, this message translates to:
  /// **'Paste a URL to auto-extract host:port — Enter saves'**
  String get settingsHostHint;

  /// Validation error under the hub input on invalid host:port (T-36).
  ///
  /// In en, this message translates to:
  /// **'Enter a valid host:port such as 192.168.1.10:8443'**
  String get settingsHostError;

  /// Button probing the hub address (T-36).
  ///
  /// In en, this message translates to:
  /// **'Test connection'**
  String get settingsTestConnection;

  /// Button label while a connection probe is in flight (T-36).
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get settingsTesting;

  /// SnackBar after a successful connection probe (T-36).
  ///
  /// In en, this message translates to:
  /// **'Connected · {ms}ms latency'**
  String settingsTestSuccess(int ms);

  /// SnackBar after a failed connection probe (T-36); fallback for unknown reasons.
  ///
  /// In en, this message translates to:
  /// **'Cannot connect: {reason}'**
  String settingsTestFail(String reason);

  /// Probe failure: the connect budget expired (T-37 TCP probe).
  ///
  /// In en, this message translates to:
  /// **'Cannot connect: timed out'**
  String get settingsTestFailTimeout;

  /// Probe failure: reachable host, nothing listening (T-37 TCP probe).
  ///
  /// In en, this message translates to:
  /// **'Cannot connect: connection refused (hub not listening)'**
  String get settingsTestFailRefused;

  /// Probe failure: host/route unreachable (T-37 TCP probe).
  ///
  /// In en, this message translates to:
  /// **'Cannot connect: network unreachable'**
  String get settingsTestFailUnreachable;

  /// Probe failure: the address could not be parsed (T-37 TCP probe).
  ///
  /// In en, this message translates to:
  /// **'Cannot connect: invalid address'**
  String get settingsTestFailInvalid;

  /// Settings section header: fingerprint & trust (T-36).
  ///
  /// In en, this message translates to:
  /// **'Fingerprint & trust'**
  String get settingsFingerprintSection;

  /// Label above the trusted fingerprint echo (T-36).
  ///
  /// In en, this message translates to:
  /// **'Trusted fingerprint (first 8 bytes)'**
  String get settingsFingerprintLabel;

  /// Fingerprint row copy while the device has no pairing (T-36).
  ///
  /// In en, this message translates to:
  /// **'Not paired yet'**
  String get settingsFingerprintNone;

  /// Action starting the pairing guide from settings (T-36).
  ///
  /// In en, this message translates to:
  /// **'Start pairing'**
  String get settingsStartPairing;

  /// Danger action re-running pairing from settings (T-36).
  ///
  /// In en, this message translates to:
  /// **'Re-pair'**
  String get settingsRePair;

  /// Danger confirmation dialog title (T-36).
  ///
  /// In en, this message translates to:
  /// **'Re-pair with the hub?'**
  String get settingsRePairConfirmTitle;

  /// Danger confirmation dialog body (T-36).
  ///
  /// In en, this message translates to:
  /// **'This clears the current trust and starts a new pairing flow. Use it after a fingerprint change, a damaged key, or when switching hubs.'**
  String get settingsRePairConfirmBody;

  /// Confirm button of the re-pair danger dialog (T-36).
  ///
  /// In en, this message translates to:
  /// **'Clear trust & re-pair'**
  String get settingsRePairConfirmButton;

  /// Generic cancel action (T-36).
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get settingsCancel;

  /// Copy action next to the fingerprint echo (T-36).
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get settingsCopyFingerprint;

  /// SnackBar after copying the fingerprint (T-36).
  ///
  /// In en, this message translates to:
  /// **'Fingerprint copied'**
  String get settingsFingerprintCopied;

  /// Settings section header: notifications (T-36).
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get settingsNotificationsSection;

  /// Label of the notification permission status row (T-36).
  ///
  /// In en, this message translates to:
  /// **'Notification permission'**
  String get settingsNotificationsLabel;

  /// Notification permission status: granted (T-36).
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get settingsNotificationsEnabled;

  /// Notification permission status: not granted (T-36).
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsNotificationsDisabled;

  /// Action re-requesting the notification permission (T-36).
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get settingsNotificationsEnableAction;

  /// Settings section header: appearance (T-36).
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearanceSection;

  /// Label above the theme choice chips (T-36).
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsThemeLabel;

  /// Theme choice: follow the system (T-36).
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get settingsThemeSystem;

  /// Theme choice: light (T-36).
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// Theme choice: dark (T-36).
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// Settings section header: language (T-36).
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageSection;

  /// Tile label for the language segmented control.
  ///
  /// In en, this message translates to:
  /// **'Display language'**
  String get settingsLanguageLabel;

  /// Language choice: follow the system (T-36).
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get settingsLanguageSystem;

  /// Language choice: Simplified Chinese (T-36).
  ///
  /// In en, this message translates to:
  /// **'简体中文'**
  String get settingsLanguageChinese;

  /// Language choice: English (T-36).
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLanguageEnglish;

  /// Settings section header: about (T-36).
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAboutSection;

  /// App version row of the about section (T-36).
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String settingsAboutVersion(String version);

  /// About-section row title for the paired hub's software version.
  ///
  /// In en, this message translates to:
  /// **'Hub version'**
  String get settingsAboutHubTitle;

  /// Top warning banner when the hub fingerprint mismatches (T-36).
  ///
  /// In en, this message translates to:
  /// **'The hub fingerprint changed — possibly a migration or an interception. The connection was refused.'**
  String get settingsFingerprintWarning;

  /// Pairing guide page AppBar title (mobile scan path).
  ///
  /// In en, this message translates to:
  /// **'Scan to pair'**
  String get pairingTitle;

  /// Step indicator label 1 of the QR main path (UI §5.1).
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get pairingStepScan;

  /// Step indicator label 2 of the QR main path (UI §5.1).
  ///
  /// In en, this message translates to:
  /// **'Fingerprint'**
  String get pairingStepFingerprint;

  /// Step indicator label 3 of both pairing paths (UI §5.1).
  ///
  /// In en, this message translates to:
  /// **'Handshake'**
  String get pairingStepHandshake;

  /// Step indicator label 1 of the manual fallback path (UI §5.1).
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get pairingStepAddress;

  /// Step indicator label 2 of the manual fallback path (UI §5.1).
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get pairingStepCode;

  /// Hint under the scan frame on the scan page (UI §5.2 step-m1).
  ///
  /// In en, this message translates to:
  /// **'Align the hub dashboard QR code inside the frame'**
  String get pairingScanHint;

  /// Tooltip of the 48dp torch button on the scan page.
  ///
  /// In en, this message translates to:
  /// **'Torch'**
  String get pairingTorchTooltip;

  /// Tooltip of the close (X) button on the pairing page.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get pairingCloseTooltip;

  /// Secondary text button on the scan page opening the manual fallback (always visible, PM decision 3).
  ///
  /// In en, this message translates to:
  /// **'Enter address manually'**
  String get pairingManualEntry;

  /// Inline message when a scanned code is not a qcopy://pair payload (stays on scan page, UI §5.5).
  ///
  /// In en, this message translates to:
  /// **'Not a QCopy pairing QR code'**
  String get pairingInvalidQr;

  /// Guidance-state title after camera permission denial (PM decision 3).
  ///
  /// In en, this message translates to:
  /// **'Camera permission needed to scan'**
  String get pairingCameraDeniedTitle;

  /// Guidance-state body after camera permission denial (PM decision 3).
  ///
  /// In en, this message translates to:
  /// **'Enable the camera in system settings, or connect by entering the address manually'**
  String get pairingCameraDeniedBody;

  /// Primary action of the camera-denied guidance state (jumps to the fallback).
  ///
  /// In en, this message translates to:
  /// **'Enter address manually'**
  String get pairingCameraDeniedAction;

  /// Fingerprint echo confirmation title (UI §5.2 step-m2, PM decision 4).
  ///
  /// In en, this message translates to:
  /// **'Confirm hub fingerprint'**
  String get pairingFingerprintTitle;

  /// Label above the address/fingerprint card explaining the QR is the OOB channel.
  ///
  /// In en, this message translates to:
  /// **'Secure channel from the QR code (OOB):'**
  String get pairingFingerprintOob;

  /// Row label for the hub address on the fingerprint page.
  ///
  /// In en, this message translates to:
  /// **'Hub address'**
  String get pairingFingerprintAddressLabel;

  /// Row label for the fingerprint groups on the fingerprint page.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint (first 8 bytes):'**
  String get pairingFingerprintLabel;

  /// Helper telling the user what to compare the fingerprint against.
  ///
  /// In en, this message translates to:
  /// **'Compare with the first 8 fingerprint bytes shown in the hub dashboard device list'**
  String get pairingFingerprintHint;

  /// Primary one-tap confirm button (48dp, UI §5.2 step-m2).
  ///
  /// In en, this message translates to:
  /// **'Confirm and start pairing'**
  String get pairingFingerprintConfirm;

  /// Tertiary text link opening the mismatch danger dialog (UI A6).
  ///
  /// In en, this message translates to:
  /// **'Fingerprint mismatch?'**
  String get pairingFingerprintMismatchLink;

  /// SnackBar after tapping a fingerprint group to copy it.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get pairingFingerprintCopied;

  /// Danger dialog title when the user reports a fingerprint mismatch.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint mismatch?'**
  String get pairingMismatchDialogTitle;

  /// Danger dialog body: pairing aborts and a security event is recorded.
  ///
  /// In en, this message translates to:
  /// **'The connection may be tampered with. Pairing will stop and a security event will be recorded.'**
  String get pairingMismatchDialogBody;

  /// Confirming action of the mismatch danger dialog.
  ///
  /// In en, this message translates to:
  /// **'Stop pairing'**
  String get pairingMismatchDialogStop;

  /// Generic cancel action shared by pairing dialogs.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// Handshake view title (UI §5.2 step-m3).
  ///
  /// In en, this message translates to:
  /// **'Handshaking with the hub…'**
  String get pairingHandshakeTitle;

  /// Handshake view body line explaining the automated TOTP.
  ///
  /// In en, this message translates to:
  /// **'SPAKE2 verification · the pairing code was provided automatically by the QR code'**
  String get pairingHandshakeBody;

  /// Handshake view hint (do not leave the page).
  ///
  /// In en, this message translates to:
  /// **'Usually 2–3 seconds; please stay on this page'**
  String get pairingHandshakeHint;

  /// Success view title (UI §5.2 step-m4).
  ///
  /// In en, this message translates to:
  /// **'Paired successfully'**
  String get pairingSuccessTitle;

  /// Label of the device id row on the success view.
  ///
  /// In en, this message translates to:
  /// **'Device ID'**
  String get pairingSuccessDeviceIdLabel;

  /// Success view body: fingerprint persisted and auto-verified later.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint saved; later connections verify it automatically'**
  String get pairingSuccessBody;

  /// Primary button on the success view; replaces the route with the assistant.
  ///
  /// In en, this message translates to:
  /// **'Done, start using'**
  String get pairingSuccessDone;

  /// Failure view title (UI §5.2 failure card).
  ///
  /// In en, this message translates to:
  /// **'Pairing failed'**
  String get pairingFailureTitle;

  /// Row label for the failure reason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get pairingFailureReasonLabel;

  /// Row label for the failure advice.
  ///
  /// In en, this message translates to:
  /// **'Suggestion'**
  String get pairingFailureAdviceLabel;

  /// PAIRING_SPAKE2_FAIL reason copy (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'Pairing code verification failed'**
  String get pairingFailSpake2Reason;

  /// PAIRING_SPAKE2_FAIL advice copy (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'The QR code may have been refreshed — regenerate it on the dashboard'**
  String get pairingFailSpake2Advice;

  /// PAIRING_SIG_FAIL reason copy (UI §5.6, danger emphasis).
  ///
  /// In en, this message translates to:
  /// **'Signature verification failed'**
  String get pairingFailSigReason;

  /// PAIRING_SIG_FAIL advice copy (UI §5.6, danger emphasis).
  ///
  /// In en, this message translates to:
  /// **'The connection may be tampered with — check the network environment'**
  String get pairingFailSigAdvice;

  /// PAIRING_USED reason copy (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'Invitation already used'**
  String get pairingFailUsedReason;

  /// PAIRING_USED advice copy (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'Each invitation pairs exactly one device — regenerate it on the dashboard'**
  String get pairingFailUsedAdvice;

  /// PAIRING_EXPIRED reason copy (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'Invitation expired'**
  String get pairingFailExpiredReason;

  /// PAIRING_EXPIRED advice copy (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'The QR code validity has passed — regenerate it on the dashboard'**
  String get pairingFailExpiredAdvice;

  /// BLOCKED reason copy (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'Too many attempts — rate limited'**
  String get pairingFailBlockedReason;

  /// BLOCKED unban countdown text disabling the retry button (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'Unblocked in {minutes} min'**
  String pairingBlockedCountdown(int minutes);

  /// Network error / timeout reason copy (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'Network error or timeout'**
  String get pairingFailNetworkReason;

  /// Network error / timeout advice copy (UI §5.6).
  ///
  /// In en, this message translates to:
  /// **'Check Wi-Fi and the hub address'**
  String get pairingFailNetworkAdvice;

  /// Fingerprint mismatch failure reason (hello fp differs from the QR anchor).
  ///
  /// In en, this message translates to:
  /// **'Fingerprint mismatch'**
  String get pairingFailMismatchReason;

  /// Fingerprint mismatch failure advice.
  ///
  /// In en, this message translates to:
  /// **'Please verify the fingerprint on the dashboard and scan again'**
  String get pairingFailMismatchAdvice;

  /// Primary failure-view action returning to the scan page.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get pairingRetryScan;

  /// Secondary failure-view action opening the manual fallback.
  ///
  /// In en, this message translates to:
  /// **'Use manual entry'**
  String get pairingUseManual;

  /// Primary failure-view action for network errors (retry the handshake).
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get pairingRetry;

  /// Toast shown when the system back is intercepted on the first-route pairing page (UI §5.3).
  ///
  /// In en, this message translates to:
  /// **'Pairing must be completed before use'**
  String get pairingBackBlockedToast;

  /// Exit-confirmation dialog title while the handshake runs (UI §5.3).
  ///
  /// In en, this message translates to:
  /// **'Interrupting the handshake restarts pairing'**
  String get pairingExitDialogTitle;

  /// Exit-confirmation dialog body while the handshake runs.
  ///
  /// In en, this message translates to:
  /// **'Leaving now interrupts the handshake and nothing typed will be submitted. Exit anyway?'**
  String get pairingExitDialogBody;

  /// Confirming action of the handshake exit dialog.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get pairingExitDialogExit;

  /// Manual pairing fallback page AppBar title.
  ///
  /// In en, this message translates to:
  /// **'Manual entry'**
  String get pairingManualTitle;

  /// Field label of the manual host:port input (UI §5.2 step-f1).
  ///
  /// In en, this message translates to:
  /// **'Hub address'**
  String get pairingManualHostLabel;

  /// Focus-loss validation error of the manual host:port field.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid host:port, e.g. 192.168.1.10:8443'**
  String get pairingManualHostInvalid;

  /// Label above the six TOTP cells (read from the dashboard).
  ///
  /// In en, this message translates to:
  /// **'6-digit pairing code from the dashboard (rotates every 30s):'**
  String get pairingManualTotpLabel;

  /// TOTP window countdown text above the progress bar (UI §5.2 step-f1).
  ///
  /// In en, this message translates to:
  /// **'Code refreshes in {seconds}s'**
  String pairingManualCountdown(int seconds);

  /// SnackBar when the 30s window rolled over and the digits were cleared (UI §5.3).
  ///
  /// In en, this message translates to:
  /// **'The pairing code has refreshed — please re-enter it'**
  String get pairingManualExpiredToast;

  /// Manual fallback submit button (enabled when the address is valid and all six digits are in).
  ///
  /// In en, this message translates to:
  /// **'Start pairing'**
  String get pairingManualSubmit;

  /// Tooltip of the paste action filling all six TOTP cells.
  ///
  /// In en, this message translates to:
  /// **'Paste pairing code'**
  String get pairingManualPasteTooltip;

  /// Header of the mDNS-discovered hub list at the top of the manual pairing fallback page (T-33).
  ///
  /// In en, this message translates to:
  /// **'Hubs found on this network'**
  String get pairingManualDiscoveredTitle;

  /// Compact progress hint shown while mDNS discovery is scanning the local network.
  ///
  /// In en, this message translates to:
  /// **'Searching this network for hubs…'**
  String get pairingManualDiscoveredSearching;

  /// Revoked-device full-screen page title (UI §5.8).
  ///
  /// In en, this message translates to:
  /// **'Device removed'**
  String get revokedTitle;

  /// Revoked-device explanation shown before routing back to pairing.
  ///
  /// In en, this message translates to:
  /// **'The hub refused this device: it was blacklisted or removed. If the administrator has taken it off the blacklist, retry the connection; otherwise pair again.'**
  String get revokedBody;

  /// Secondary hint on the revoked page about switching devices / reinstalls.
  ///
  /// In en, this message translates to:
  /// **'If this comes from switching devices or reinstalling, blacklist or delete the old device on the dashboard before pairing the new one.'**
  String get revokedHint;

  /// Button on the revoked page that rebuilds the session from the persisted trust — for a device whose blacklist was lifted on the hub.
  ///
  /// In en, this message translates to:
  /// **'Retry connection'**
  String get revokedRetry;

  /// Button on the revoked page that clears trust and restarts the pairing flow.
  ///
  /// In en, this message translates to:
  /// **'Pair again'**
  String get revokedRepairAction;

  /// Progress title while a shared item is hashed / uploaded / pushed.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get shareSending;

  /// Completion summary for an accepted share.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get shareSent;

  /// Completion summary when the hub accepts the share as a benign duplicate.
  ///
  /// In en, this message translates to:
  /// **'Synced (duplicate)'**
  String get shareDuplicate;

  /// Completion summary for a share parked in the offline queue.
  ///
  /// In en, this message translates to:
  /// **'Queued — will send when back online'**
  String get shareQueued;

  /// Completion summary for a share deduplicated locally (unchanged content).
  ///
  /// In en, this message translates to:
  /// **'Unchanged, skipped'**
  String get shareDeduped;

  /// Failure summary prefix for a rejected share (raw error code appended).
  ///
  /// In en, this message translates to:
  /// **'Send failed'**
  String get shareFailed;

  /// Completion summary for a multi-file share batch.
  ///
  /// In en, this message translates to:
  /// **'Synced {count} items'**
  String shareSyncedItems(int count);

  /// Label of the retry action on the failed-share SnackBar / notification.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get shareRetryAction;

  /// Light toast label when a text broadcast arrives in the foreground (T-34).
  ///
  /// In en, this message translates to:
  /// **'Text received'**
  String get toastReceivedText;

  /// Light toast label when an image broadcast arrives in the foreground (T-34).
  ///
  /// In en, this message translates to:
  /// **'Image received'**
  String get toastReceivedImage;

  /// Semantic label for the foreground toast close button.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get toastDismissTooltip;

  /// Semantic label for the fullscreen image viewer close button.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get imageViewerClose;

  /// Semantic label for the fullscreen image viewer's previous-page button (hidden on the first picture).
  ///
  /// In en, this message translates to:
  /// **'Previous picture'**
  String get imageViewerPrevious;

  /// Semantic label for the fullscreen image viewer's next-page button (hidden on the last picture).
  ///
  /// In en, this message translates to:
  /// **'Next picture'**
  String get imageViewerNext;

  /// A12 degraded-mode banner title listing how many file receipts were kept in-app.
  ///
  /// In en, this message translates to:
  /// **'{count} new files are kept here while notifications are off'**
  String bannerMissedFilesTitle(int count);

  /// A12 banner action acknowledging and dismissing the missed-files notice.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get bannerMissedFilesView;

  /// A12 banner action re-requesting the notification permission.
  ///
  /// In en, this message translates to:
  /// **'Turn on notifications'**
  String get bannerMissedFilesEnable;

  /// System-notification heading for an individual received file (US-T06 AC2).
  ///
  /// In en, this message translates to:
  /// **'QCopy received a file'**
  String get notificationFileTitle;

  /// System-notification body for an individual received file: filename, humanized size, origin device.
  ///
  /// In en, this message translates to:
  /// **'{name} · {size} · from {device}'**
  String notificationFileBody(String name, String size, String device);

  /// Merged summary notification heading for offline-missed files (A11).
  ///
  /// In en, this message translates to:
  /// **'{count} new files received'**
  String notificationSummaryTitle(int count);

  /// Merged summary notification body: the covered filenames joined.
  ///
  /// In en, this message translates to:
  /// **'{files}'**
  String notificationSummaryBody(String files);

  /// Connection strip label while online (peer = hub address).
  ///
  /// In en, this message translates to:
  /// **'Connected · {peer}'**
  String stripOnline(String peer);

  /// Connection strip label while reconnecting, with the attempt counter and seconds to the next retry.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting… attempt {attempt} · retry in {seconds}s'**
  String stripReconnecting(int attempt, int seconds);

  /// Connection strip label while offline.
  ///
  /// In en, this message translates to:
  /// **'Offline · changes will sync when back'**
  String get stripOffline;

  /// Semantic label for tapping the connection strip.
  ///
  /// In en, this message translates to:
  /// **'Connection details'**
  String get stripTooltip;

  /// Connection detail bottom-sheet title (M-F06).
  ///
  /// In en, this message translates to:
  /// **'Connection details'**
  String get drawerTitle;

  /// Connection drawer row label for the hub host:port.
  ///
  /// In en, this message translates to:
  /// **'Hub address'**
  String get drawerHubAddress;

  /// Connection drawer row label for the local device id.
  ///
  /// In en, this message translates to:
  /// **'This device ID'**
  String get drawerDeviceId;

  /// Connection drawer row value for the offline queue length.
  ///
  /// In en, this message translates to:
  /// **'{count} items queued'**
  String drawerOfflineQueue(int count);

  /// Connection drawer action forcing an immediate reconnect.
  ///
  /// In en, this message translates to:
  /// **'Retry now'**
  String get drawerRetry;

  /// Connection drawer action navigating to the pairing guide.
  ///
  /// In en, this message translates to:
  /// **'Re-pair'**
  String get drawerRepair;

  /// Connection drawer close action.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get drawerClose;

  /// Assistant search field placeholder (UI §3.2).
  ///
  /// In en, this message translates to:
  /// **'Search clipboard…'**
  String get searchHint;

  /// Semantic label for the search field clear button.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get searchClear;

  /// Result count shown inside the mobile search page's field row (kit `.sp-cnt`; 2026-12-22 专门搜索页).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} result} other{{count} results}}'**
  String searchResultCount(int count);

  /// Mobile search page: group header for non-pinned matches (kit `.sp-grp` 近期).
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get searchGroupRecent;

  /// Filter chip: no type/pin restriction (UI §4.1).
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// Filter chip: text items only.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get filterText;

  /// Filter chip: image items only.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get filterImage;

  /// Filter chip: file items only.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get filterFile;

  /// Pinned section header with item count (M-F09).
  ///
  /// In en, this message translates to:
  /// **'Favorites ({count})'**
  String sectionPinned(int count);

  /// Recent section header (LWW order).
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get sectionRecent;

  /// Header of the in-flight send section (A4).
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get sectionSending;

  /// Fallback title for an image list item without dimensions.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get itemImageLabel;

  /// File item trailing action when not downloaded (US-T05 AC2).
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get itemFileDownload;

  /// File download badge while waiting in queue.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get itemFileQueued;

  /// File download badge with live percent.
  ///
  /// In en, this message translates to:
  /// **'Downloading {percent}%'**
  String itemFileDownloading(int percent);

  /// File download badge after success.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get itemFileDone;

  /// File download badge after failure.
  ///
  /// In en, this message translates to:
  /// **'Download failed'**
  String get itemFileFailed;

  /// File item trailing action after a failed download.
  ///
  /// In en, this message translates to:
  /// **'Retry download'**
  String get itemFileRetry;

  /// File item trailing action while downloading.
  ///
  /// In en, this message translates to:
  /// **'Cancel download'**
  String get itemFileCancel;

  /// Notice shown when a completed download fails sha256 verification and the partial is auto-cleaned (T-35 failure triage).
  ///
  /// In en, this message translates to:
  /// **'The file was corrupted and has been removed'**
  String get itemFileCorruptedNotice;

  /// Non-retryable download failure: the blob is gone from the hub (404).
  ///
  /// In en, this message translates to:
  /// **'The file no longer exists on the hub'**
  String get itemFileFailedNotFound;

  /// Non-retryable download failure: hub storage quota exceeded (507).
  ///
  /// In en, this message translates to:
  /// **'Hub storage quota exceeded'**
  String get itemFileFailedQuota;

  /// Context-menu / tooltip action to pin an item.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get itemPinAction;

  /// Context-menu / tooltip action to unpin an item.
  ///
  /// In en, this message translates to:
  /// **'Unfavorite'**
  String get itemUnpinAction;

  /// Context-menu action copying an item to the clipboard.
  ///
  /// In en, this message translates to:
  /// **'Copy to clipboard'**
  String get itemCopyAction;

  /// Context-menu action deleting an item.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get itemDeleteAction;

  /// File-card button / context-menu tile handing the clip to the OS near-field share surface (Android Quick Share, iOS AirDrop). Short enough to sit beside Download on the file card.
  ///
  /// In en, this message translates to:
  /// **'Share nearby'**
  String get itemShareAction;

  /// Context-menu dismissal action.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get menuCancel;

  /// Title of the scrollable full-text viewer dialog (2026-11 long-text report).
  ///
  /// In en, this message translates to:
  /// **'Full text'**
  String get clipTextViewerTitle;

  /// SnackBar confirmation after a copy (US-T05 AC3).
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copiedSnackbar;

  /// SnackBar when tapping a file/image bubble and the system viewer could not be launched (A-ARCH-4: never fake success).
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this file — the download may not be finished yet'**
  String get openFailedSnackbar;

  /// SnackBar when the near-field share surface (Quick Share / AirDrop) refused the file — never claim a completed transfer.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the system share sheet — the file is still in this device\'s cache'**
  String get shareFailedSnackbar;

  /// SnackBar when a share tap found the clip still un-downloaded (the lazy fetch did not land) — names the real cause instead of blaming the share sheet.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t bring this file down to the device — check the hub connection, then share again'**
  String get shareNotLocalSnackbar;

  /// SnackBar when the host has no image clipboard write arm (issue #202) — the write landed nothing, never claim a copy.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t copy — this device can\'t write images to the clipboard'**
  String get copyImageFailedSnackbar;

  /// SnackBar after a download was copied to the user-chosen location via the system save dialog.
  ///
  /// In en, this message translates to:
  /// **'Saved to \"{name}\"'**
  String fileSavedTo(Object name);

  /// SnackBar when the save dialog or the copy to the chosen location fails.
  ///
  /// In en, this message translates to:
  /// **'Save failed — the file stays cached for a retry'**
  String get fileSaveFailedSnackbar;

  /// SnackBar confirmation after a successful send.
  ///
  /// In en, this message translates to:
  /// **'Synced'**
  String get syncedSnackbar;

  /// SnackBar shown after a swipe delete, carrying the undo action.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get deletedSnackbar;

  /// SnackBar action restoring a just-deleted item.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undoAction;

  /// SnackBar confirmation when a send was parked in the offline queue.
  ///
  /// In en, this message translates to:
  /// **'Queued — will send when back online'**
  String get sendQueuedSnackbar;

  /// Retry action of a failed send entry in the sending section.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get sendRetryAction;

  /// Assistant empty state title (UI §3.5).
  ///
  /// In en, this message translates to:
  /// **'No clipboard history yet'**
  String get emptyTitle;

  /// Assistant empty state body (UI §3.5).
  ///
  /// In en, this message translates to:
  /// **'Copy on another device, or send your first item below'**
  String get emptyBody;

  /// Search/filter no-result state title (UI §3.5).
  ///
  /// In en, this message translates to:
  /// **'No matches found'**
  String get noResultsTitle;

  /// Search/filter no-result state action.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get noResultsClear;

  /// Pinned-filter empty state title (UI §4.3).
  ///
  /// In en, this message translates to:
  /// **'No favorites yet'**
  String get emptyPinnedTitle;

  /// Pinned-filter empty state body (UI §4.3).
  ///
  /// In en, this message translates to:
  /// **'Long-press or right-click any item to favorite it'**
  String get emptyPinnedBody;

  /// Type-filter empty state (UI §4.3).
  ///
  /// In en, this message translates to:
  /// **'No text items'**
  String get emptyFilterText;

  /// Type-filter empty state (UI §4.3).
  ///
  /// In en, this message translates to:
  /// **'No image items'**
  String get emptyFilterImage;

  /// Type-filter empty state (UI §4.3).
  ///
  /// In en, this message translates to:
  /// **'No file items'**
  String get emptyFilterFile;

  /// Local-cache error state title (UI §3.5).
  ///
  /// In en, this message translates to:
  /// **'Failed to read local data'**
  String get errorTitle;

  /// Local-cache error state action.
  ///
  /// In en, this message translates to:
  /// **'Retry loading'**
  String get errorRetry;

  /// Unpaired desktop state (chat/files surfaces): names the situation instead of a cache error.
  ///
  /// In en, this message translates to:
  /// **'Not paired with the hub yet — clipboard sync is off on this device'**
  String get unpairedMessage;

  /// Unpaired state action: opens the pairing guide.
  ///
  /// In en, this message translates to:
  /// **'Pair now'**
  String get unpairedAction;

  /// Bottom input bar placeholder (UI §3.2).
  ///
  /// In en, this message translates to:
  /// **'Type to send…'**
  String get inputHint;

  /// Bottom input bar send action (online).
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get inputSend;

  /// Bottom input bar send action while offline (queue mode).
  ///
  /// In en, this message translates to:
  /// **'Add to queue'**
  String get inputSendQueued;

  /// AppBar action toggling the search field (chat redesign).
  ///
  /// In en, this message translates to:
  /// **'Search history'**
  String get assistantSearchTooltip;

  /// AppBar action toggling the filter-chips row (chat redesign).
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get assistantFilterTooltip;

  /// Subtle hint shown when the resume instant-read fills the composer as a draft (fill, never auto-send).
  ///
  /// In en, this message translates to:
  /// **'Clipboard text filled below — it sends only when you tap send'**
  String get assistantClipboardDraftHint;

  /// Semantic label for the composer's + button opening the send-entry bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'More ways to send'**
  String get inputAttachMenuTooltip;

  /// Composer + sheet entry: system multi-file pick, sent as files.
  ///
  /// In en, this message translates to:
  /// **'Send files'**
  String get sheetSendFile;

  /// Composer + sheet entry: image-only pick, sent as image bytes.
  ///
  /// In en, this message translates to:
  /// **'Send images'**
  String get sheetSendImage;

  /// Semantic label for removing a pending composer attachment chip.
  ///
  /// In en, this message translates to:
  /// **'Remove attachment'**
  String get inputRemoveAttachment;

  /// Screen-reader label of another device's text bubble (chat redesign, PRD §5 accessibility).
  ///
  /// In en, this message translates to:
  /// **'Text from {device}, tap to copy'**
  String bubbleA11yOtherText(String device);

  /// Screen-reader label of another device's image bubble.
  ///
  /// In en, this message translates to:
  /// **'Image from {device}'**
  String bubbleA11yOtherImage(String device);

  /// Screen-reader label of another device's file bubble.
  ///
  /// In en, this message translates to:
  /// **'File from {device}'**
  String bubbleA11yOtherFile(String device);

  /// Screen-reader label of this device's text bubble.
  ///
  /// In en, this message translates to:
  /// **'Text you sent, tap to copy'**
  String get bubbleA11yMineText;

  /// Screen-reader label of this device's image bubble.
  ///
  /// In en, this message translates to:
  /// **'Image you sent'**
  String get bubbleA11yMineImage;

  /// Screen-reader label of this device's file bubble.
  ///
  /// In en, this message translates to:
  /// **'File you sent'**
  String get bubbleA11yMineFile;

  /// Connection status: online / connected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get statusOnline;

  /// Connection status: reconnecting with backoff.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get statusReconnecting;

  /// Connection status: offline / disconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get statusOffline;

  /// Connection status: pairing in progress.
  ///
  /// In en, this message translates to:
  /// **'Pairing'**
  String get statusPairing;

  /// Connection status: sync manually paused.
  ///
  /// In en, this message translates to:
  /// **'Sync paused'**
  String get statusPaused;

  /// Placeholder text shown while the desktop shell initializes.
  ///
  /// In en, this message translates to:
  /// **'QCopy Desktop — starting up'**
  String get bootPlaceholder;

  /// Tray tooltip shown when the connection is online.
  ///
  /// In en, this message translates to:
  /// **'QCopy — Connected'**
  String get trayTooltipOnline;

  /// Tray tooltip shown while reconnecting with a countdown.
  ///
  /// In en, this message translates to:
  /// **'QCopy — Reconnecting… (attempt {attempt}, retry in {seconds}s)'**
  String trayTooltipReconnecting(int attempt, int seconds);

  /// Tray tooltip shown while reconnecting without a known countdown.
  ///
  /// In en, this message translates to:
  /// **'QCopy — Reconnecting… (attempt {attempt})'**
  String trayTooltipReconnectingNoCountdown(int attempt);

  /// Tray tooltip shown when offline.
  ///
  /// In en, this message translates to:
  /// **'QCopy — Disconnected · offline changes will sync after reconnect'**
  String get trayTooltipOffline;

  /// Tray tooltip shown while pairing.
  ///
  /// In en, this message translates to:
  /// **'QCopy — Pairing'**
  String get trayTooltipPairing;

  /// Tray tooltip shown while sync is manually paused.
  ///
  /// In en, this message translates to:
  /// **'QCopy — Sync paused'**
  String get trayTooltipPaused;

  /// Context-menu item: open the history popup (⌘K).
  ///
  /// In en, this message translates to:
  /// **'Open history popup'**
  String get trayMenuOpenPopup;

  /// Context-menu status row when online (read-only).
  ///
  /// In en, this message translates to:
  /// **'● Connected'**
  String get trayMenuStatusConnected;

  /// Context-menu status row while reconnecting (read-only).
  ///
  /// In en, this message translates to:
  /// **'● Reconnecting'**
  String get trayMenuStatusReconnecting;

  /// Context-menu status row when offline (read-only).
  ///
  /// In en, this message translates to:
  /// **'● Disconnected'**
  String get trayMenuStatusDisconnected;

  /// Context-menu status row while pairing (read-only).
  ///
  /// In en, this message translates to:
  /// **'● Pairing'**
  String get trayMenuStatusPairing;

  /// Context-menu status row while sync is paused (read-only).
  ///
  /// In en, this message translates to:
  /// **'● Paused'**
  String get trayMenuStatusPaused;

  /// Context-menu item: pause clipboard sync.
  ///
  /// In en, this message translates to:
  /// **'Pause sync'**
  String get trayMenuPause;

  /// Context-menu item: resume clipboard sync.
  ///
  /// In en, this message translates to:
  /// **'Resume sync'**
  String get trayMenuResume;

  /// Context-menu item: open the settings window (⌘,).
  ///
  /// In en, this message translates to:
  /// **'Settings…'**
  String get trayMenuSettings;

  /// No description provided for @trayMenuAssistant.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get trayMenuAssistant;

  /// Context-menu item: open the file list window.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get trayMenuFiles;

  /// Context-menu item: re-enter the pairing flow.
  ///
  /// In en, this message translates to:
  /// **'Repair pairing…'**
  String get trayMenuRepairPairing;

  /// Context-menu item: quit the application.
  ///
  /// In en, this message translates to:
  /// **'Quit QCopy'**
  String get trayMenuQuit;

  /// System toast shown when the server kicks this device (blacklisted or deleted on the hub).
  ///
  /// In en, this message translates to:
  /// **'This device was blacklisted or removed'**
  String get trayKickedToast;

  /// No description provided for @panelAutoFillNeedPermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-fill needs Accessibility access'**
  String get panelAutoFillNeedPermissionTitle;

  /// No description provided for @panelAutoFillNeedPermissionBody.
  ///
  /// In en, this message translates to:
  /// **'macOS requires Accessibility access to paste the picked content into other apps. Open System Settings, enable QCopy in the list, then try again.'**
  String get panelAutoFillNeedPermissionBody;

  /// No description provided for @panelAutoFillOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get panelAutoFillOpenSettings;

  /// No description provided for @panelAutoFillLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get panelAutoFillLater;

  /// Toast when a picked picture cannot be written to the pasteboard on this host (non-macOS, or undecodable bytes).
  ///
  /// In en, this message translates to:
  /// **'This system can\'t auto-fill pictures — copied to the clipboard instead'**
  String get panelAutoFillUnsupportedToast;

  /// Placeholder text for the history popup search field.
  ///
  /// In en, this message translates to:
  /// **'Search clipboard…'**
  String get historySearchHint;

  /// Title shown when there is no clipboard history.
  ///
  /// In en, this message translates to:
  /// **'No clipboard history yet'**
  String get historyEmptyTitle;

  /// Description shown when there is no clipboard history.
  ///
  /// In en, this message translates to:
  /// **'Copied content will appear here'**
  String get historyEmptyDesc;

  /// Shown when the search query returns no results.
  ///
  /// In en, this message translates to:
  /// **'No results for \"{query}\"'**
  String historyNoResults(String query);

  /// Button label to clear the active search query.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get historyClearSearch;

  /// Toast shown after selecting an item (written to clipboard).
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get historyCopiedToast;

  /// SnackBar message shown after deleting an item.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get historyDeletedToast;

  /// SnackBar action to undo a deletion.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get historyUndo;

  /// Bottom bar shown when the connection is offline.
  ///
  /// In en, this message translates to:
  /// **'Offline · showing local cache only'**
  String get historyOfflineBar;

  /// Button to retry loading after an error.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get historyRetryButton;

  /// Error message shown when local cache cannot be read.
  ///
  /// In en, this message translates to:
  /// **'Failed to load local data'**
  String get historyLoadError;

  /// Tooltip for the pin button on a clip item.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get historyPinTooltip;

  /// Tooltip for the unpin button on a pinned clip item.
  ///
  /// In en, this message translates to:
  /// **'Unfavorite'**
  String get historyUnpinTooltip;

  /// Tooltip for the delete button on a clip item.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get historyDeleteTooltip;

  /// Tooltip for the download button on an undownloaded file item.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get historyDownloadTooltip;

  /// Label for an image clip item showing dimensions.
  ///
  /// In en, this message translates to:
  /// **'Image {width}x{height}'**
  String historyImageLabel(int width, int height);

  /// Generic label for an image clip item without known dimensions.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get historyImageGeneric;

  /// Label for a file_large item that has not been downloaded.
  ///
  /// In en, this message translates to:
  /// **'Not downloaded'**
  String get historyFileNotDownloaded;

  /// Caption shown in the sync progress bar.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get historySyncing;

  /// Section header for general settings.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsGeneralSection;

  /// Label for the auto-start toggle switch.
  ///
  /// In en, this message translates to:
  /// **'Launch QCopy at login'**
  String get settingsAutostart;

  /// Footer under the desktop auto-start row.
  ///
  /// In en, this message translates to:
  /// **'Keeps QCopy in the tray after you sign in, so nothing has to be started by hand.'**
  String get settingsAutostartHint;

  /// Group header for desktop window-behaviour toggles (close-to-tray).
  ///
  /// In en, this message translates to:
  /// **'Window'**
  String get settingsWindowSection;

  /// Section title for the close-hides-to-tray toggle (desktop).
  ///
  /// In en, this message translates to:
  /// **'Minimize to tray on close'**
  String get settingsMinimizeToTray;

  /// Row hint while the close-to-tray switch is ON — states what the ✕ button does right now. Wording stays platform-neutral: Windows restores with a tray double-click, macOS with a menu-bar click (or the Dock icon).
  ///
  /// In en, this message translates to:
  /// **'✕ hides to the tray; restore it from the tray icon'**
  String get settingsMinimizeToTrayHintOn;

  /// Row hint while the close-to-tray switch is OFF — states what the ✕ button does right now.
  ///
  /// In en, this message translates to:
  /// **'✕ quits the app'**
  String get settingsMinimizeToTrayHintOff;

  /// Settings group holding the shortcut rows (desktop only): the global history-strip hotkey and the in-app search shortcut.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts'**
  String get settingsShortcutSection;

  /// Row title: the global hotkey that summons the ⌘K bottom strip.
  ///
  /// In en, this message translates to:
  /// **'Show the history strip'**
  String get settingsPopupHotkey;

  /// Row hint under the popup hotkey.
  ///
  /// In en, this message translates to:
  /// **'Global — works from any application'**
  String get settingsPopupHotkeyHint;

  /// Row title: the in-app shortcut that opens the clip search panel.
  ///
  /// In en, this message translates to:
  /// **'Search clips'**
  String get settingsSearchHotkey;

  /// Row hint under the search shortcut.
  ///
  /// In en, this message translates to:
  /// **'In-app — works only while this app is focused'**
  String get settingsSearchHotkeyHint;

  /// Recorder hint when the combo belongs to the other shortcut row.
  ///
  /// In en, this message translates to:
  /// **'This combination is taken by the other shortcut — pick a different one'**
  String get settingsHotkeyReserved;

  /// Recording dialog title.
  ///
  /// In en, this message translates to:
  /// **'Change shortcut'**
  String get settingsHotkeyRecordTitle;

  /// Recording dialog instructions.
  ///
  /// In en, this message translates to:
  /// **'Press a new combination: at least one of ⌘/Ctrl/Alt plus a letter, digit, `,` `.` or Space. Esc cancels, ⌫ clears.'**
  String get settingsHotkeyRecordBody;

  /// Placeholder inside the recording field before any key is pressed.
  ///
  /// In en, this message translates to:
  /// **'Waiting for keys…'**
  String get settingsHotkeyRecordWaiting;

  /// Shown under the recording field when the caught combo cannot be armed.
  ///
  /// In en, this message translates to:
  /// **'Needs at least one ⌘/Ctrl/Alt modifier and a key that is a letter, digit, comma, period or space'**
  String get settingsHotkeyInvalid;

  /// Shown when the OS refused the new registration (the old hotkey stays armed).
  ///
  /// In en, this message translates to:
  /// **'Registration failed — another app may own this combination; the previous shortcut is kept'**
  String get settingsHotkeyConflict;

  /// Dialog action: back to the platform default (⌘K / Ctrl+K).
  ///
  /// In en, this message translates to:
  /// **'Reset to default'**
  String get settingsHotkeyReset;

  /// Dialog action: register and persist the recorded combination.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get settingsHotkeyApply;

  /// Status bar text when online with a device name.
  ///
  /// In en, this message translates to:
  /// **'Connected · {device}'**
  String settingsStatusOnlineDevice(String device);

  /// No description provided for @pairingGuideTotpFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Dynamic code'**
  String get pairingGuideTotpFieldLabel;

  /// No description provided for @pairingGuideTotpFieldHint.
  ///
  /// In en, this message translates to:
  /// **'6-digit code from the dashboard; required for invites.'**
  String get pairingGuideTotpFieldHint;

  /// No description provided for @pairingGuideTotpFieldError.
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit code'**
  String get pairingGuideTotpFieldError;

  /// Window title for the pairing guide.
  ///
  /// In en, this message translates to:
  /// **'Pairing Guide'**
  String get pairingGuideTitle;

  /// Step indicator label: discovery step.
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get pairingGuideStepDiscovery;

  /// Step indicator label: address input step.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get pairingGuideStepAddress;

  /// Step indicator label: fingerprint verification step.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint'**
  String get pairingGuideStepFingerprint;

  /// Step indicator label: handshake step.
  ///
  /// In en, this message translates to:
  /// **'Handshake'**
  String get pairingGuideStepHandshake;

  /// Loading text while mDNS discovery is in progress.
  ///
  /// In en, this message translates to:
  /// **'Searching local network…'**
  String get pairingGuideSearching;

  /// Empty state when no hub is discovered within the timeout.
  ///
  /// In en, this message translates to:
  /// **'No QCopy hub found on this network'**
  String get pairingGuideNoHubFound;

  /// Button to switch to manual host:port entry.
  ///
  /// In en, this message translates to:
  /// **'Enter address manually'**
  String get pairingGuideManualInput;

  /// Hint text under the manual input button.
  ///
  /// In en, this message translates to:
  /// **'If discovery fails, enter the hub address on the same local network manually.'**
  String get pairingGuideManualInputHint;

  /// Section header above the discovered hub list.
  ///
  /// In en, this message translates to:
  /// **'Select a QCopy hub'**
  String get pairingGuideSelectHub;

  /// Section header for the host:port + pairing-code input step.
  ///
  /// In en, this message translates to:
  /// **'Enter hub address and pairing code'**
  String get pairingGuideEnterAddress;

  /// Placeholder for the hub address input.
  ///
  /// In en, this message translates to:
  /// **'192.168.1.10:9443'**
  String get pairingGuideHostHint;

  /// Label for the one-time pairing-code input field.
  ///
  /// In en, this message translates to:
  /// **'Pairing code'**
  String get pairingGuidePairingCodeLabel;

  /// Placeholder for the pairing-code input.
  ///
  /// In en, this message translates to:
  /// **'8-char one-time code from the hub log'**
  String get pairingGuidePairingCodeHint;

  /// Helper text telling the user where the pairing code comes from.
  ///
  /// In en, this message translates to:
  /// **'The pairing code is generated when the hub starts — check the hub log. Valid for 5 minutes.'**
  String get pairingGuideEnsureInvite;

  /// Validation error for an invalid hub address.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid address, e.g. 192.168.1.10:9443'**
  String get pairingGuideHostError;

  /// Validation error for a malformed pairing code.
  ///
  /// In en, this message translates to:
  /// **'Please enter the 8-char pairing code (digits and uppercase letters, no I/L/O/U).'**
  String get pairingGuidePairingCodeError;

  /// Button to advance to the next step.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get pairingGuideNext;

  /// Button to return to the previous step.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get pairingGuideBack;

  /// Error toast when the hello request fails.
  ///
  /// In en, this message translates to:
  /// **'Cannot connect to hub: {reason}'**
  String pairingGuideHelloError(String reason);

  /// Section header for the fingerprint verification step.
  ///
  /// In en, this message translates to:
  /// **'Verify the fingerprint'**
  String get pairingGuideVerifyFingerprint;

  /// Title of the fingerprint verification panel.
  ///
  /// In en, this message translates to:
  /// **'Hub fingerprint (first 8 bytes)'**
  String get pairingGuideServerFingerprint;

  /// Instruction telling the user to compare fingerprints.
  ///
  /// In en, this message translates to:
  /// **'Go to the dashboard Device Management and check if the first 8 bytes match.'**
  String get pairingGuideFingerprintInstruction;

  /// Radio option: fingerprint confirmed matching.
  ///
  /// In en, this message translates to:
  /// **'They match'**
  String get pairingGuideFingerprintMatch;

  /// Radio option: fingerprint does not match.
  ///
  /// In en, this message translates to:
  /// **'They don\'t match (will abort)'**
  String get pairingGuideFingerprintMismatch;

  /// Button to proceed after confirming the fingerprint.
  ///
  /// In en, this message translates to:
  /// **'Confirmed, continue'**
  String get pairingGuideConfirmContinue;

  /// Title of the mismatch abort dialog.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint mismatch'**
  String get pairingGuideFingerprintMismatchTitle;

  /// Body text of the mismatch abort dialog.
  ///
  /// In en, this message translates to:
  /// **'Possible man-in-the-middle attack. Pairing has been aborted for your safety.'**
  String get pairingGuideFingerprintMismatchBody;

  /// Title shown during the handshake step.
  ///
  /// In en, this message translates to:
  /// **'Handshaking with hub…'**
  String get pairingGuideHandshaking;

  /// Status text during the pairing handshake.
  ///
  /// In en, this message translates to:
  /// **'Verifying device signature and session keys'**
  String get pairingGuideSpake2Status;

  /// Reassurance text during the handshake.
  ///
  /// In en, this message translates to:
  /// **'This usually takes 2-3 seconds. Please don\'t close the window.'**
  String get pairingGuideDoNotClose;

  /// Heading shown on the success step.
  ///
  /// In en, this message translates to:
  /// **'Pairing successful!'**
  String get pairingGuideSuccess;

  /// Label showing the paired device name.
  ///
  /// In en, this message translates to:
  /// **'Device: {name}'**
  String pairingGuideDeviceLabel(String name);

  /// Label showing the assigned device ID.
  ///
  /// In en, this message translates to:
  /// **'Device ID: {id}'**
  String pairingGuideDeviceIdLabel(String id);

  /// Confirmation text on the success step.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint saved. Future connections will verify automatically.'**
  String get pairingGuideFingerprintSaved;

  /// Button to close the pairing guide on success.
  ///
  /// In en, this message translates to:
  /// **'Done, start using'**
  String get pairingGuideDone;

  /// Heading shown on the failure step.
  ///
  /// In en, this message translates to:
  /// **'Pairing failed'**
  String get pairingGuideFailed;

  /// Failure reason for a rejected pairing code.
  ///
  /// In en, this message translates to:
  /// **'Pairing code mismatch or payload tampered. Check the code and try again.'**
  String get pairingGuideFailSpake2;

  /// Failure reason for ed25519 signature failure.
  ///
  /// In en, this message translates to:
  /// **'Signature verification error.'**
  String get pairingGuideFailSig;

  /// Failure reason for used/expired pairing code.
  ///
  /// In en, this message translates to:
  /// **'Pairing code already used or expired. Generate a fresh one (hub log) and retry.'**
  String get pairingGuideFailUsed;

  /// Failure reason when blocked by IP rate limiting.
  ///
  /// In en, this message translates to:
  /// **'Rate limited. Unblocks in {minutes} min.'**
  String pairingGuideFailBlocked(int minutes);

  /// Failure reason for network/timeout errors.
  ///
  /// In en, this message translates to:
  /// **'Network error. Please check your connection and retry.'**
  String get pairingGuideFailNetwork;

  /// Failure reason for unmapped errors.
  ///
  /// In en, this message translates to:
  /// **'Unknown error: {reason}'**
  String pairingGuideFailUnknown(String reason);

  /// Failure reason when the hub's post-pair AUTH start refuses a revoked device row (AUTH_FAIL REVOKED).
  ///
  /// In en, this message translates to:
  /// **'The hub registered the pairing, but this device has been removed on the hub; the same identity cannot re-pair. Resetting this device\'s identity will pair it as a new device.'**
  String get pairingGuideFailRevoked;

  /// Button on the failure step for the revoked case: regenerate the ed25519 keypair and clear local trust, then retry pairing as a new device.
  ///
  /// In en, this message translates to:
  /// **'Reset identity and re-pair'**
  String get pairingGuideResetIdentity;

  /// Button to go back to the host + pairing-code step from failure.
  ///
  /// In en, this message translates to:
  /// **'Back to input'**
  String get pairingGuideRetryInput;

  /// Button to restart discovery from the failure step.
  ///
  /// In en, this message translates to:
  /// **'Rediscover'**
  String get pairingGuideRediscover;

  /// Button to close the mismatch dialog.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get pairingGuideClose;

  /// Window title for the file list window.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get fileListTitle;

  /// Window title when downloads are in progress.
  ///
  /// In en, this message translates to:
  /// **'Files · Downloading {count}'**
  String fileListDownloadingTitle(int count);

  /// Placeholder for the file search input.
  ///
  /// In en, this message translates to:
  /// **'Search files…'**
  String get fileListSearchHint;

  /// Filter chip: show all file types.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get fileListFilterAll;

  /// Filter chip: show document files only.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get fileListFilterDocument;

  /// Filter chip: show image files only.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get fileListFilterImage;

  /// Filter chip: show archive files only.
  ///
  /// In en, this message translates to:
  /// **'Archives'**
  String get fileListFilterArchive;

  /// Filter chip: show other file types.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get fileListFilterOther;

  /// Section header for pinned files.
  ///
  /// In en, this message translates to:
  /// **'Favorites ({count})'**
  String fileListPinnedSection(int count);

  /// Section header for recent files.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get fileListRecentSection;

  /// Empty state heading when no files exist.
  ///
  /// In en, this message translates to:
  /// **'No files yet'**
  String get fileListEmptyTitle;

  /// Empty state subtext.
  ///
  /// In en, this message translates to:
  /// **'Files sent from other devices will appear here'**
  String get fileListEmptyBody;

  /// Shown when search/filter matches nothing.
  ///
  /// In en, this message translates to:
  /// **'No matching files'**
  String get fileListNoResults;

  /// Button to clear search and filters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get fileListClearFilters;

  /// Badge: file not yet downloaded.
  ///
  /// In en, this message translates to:
  /// **'Not downloaded'**
  String get fileListStatusNotDownloaded;

  /// Badge: download in progress with percentage.
  ///
  /// In en, this message translates to:
  /// **'Downloading {percent}%'**
  String fileListStatusDownloading(int percent);

  /// Badge: download waiting in queue.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get fileListStatusQueued;

  /// Badge: download complete.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get fileListStatusDownloaded;

  /// Badge: download failed.
  ///
  /// In en, this message translates to:
  /// **'Download failed'**
  String get fileListStatusFailed;

  /// Button: start download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get fileListButtonDownload;

  /// Tooltip for the file window close button (not the download Cancel command).
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get fileListButtonClose;

  /// Button: cancel active download.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get fileListButtonCancel;

  /// Button: open downloaded file.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get fileListButtonOpen;

  /// Button: retry failed download.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get fileListButtonRetry;

  /// Tooltip: pin file.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get fileListButtonPin;

  /// Tooltip: unpin file.
  ///
  /// In en, this message translates to:
  /// **'Unfavorite'**
  String get fileListButtonUnpin;

  /// Tooltip: delete file.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get fileListButtonDelete;

  /// Error reason: NOT_FOUND (non-retryable).
  ///
  /// In en, this message translates to:
  /// **'File no longer exists on hub'**
  String get fileListErrorNotFound;

  /// Error reason: QUOTA_EXCEEDED (non-retryable).
  ///
  /// In en, this message translates to:
  /// **'Storage quota exceeded'**
  String get fileListErrorQuota;

  /// Error reason: sha256 mismatch (non-retryable).
  ///
  /// In en, this message translates to:
  /// **'File corrupted, automatically cleaned'**
  String get fileListErrorIntegrity;

  /// Error reason: network error (retryable).
  ///
  /// In en, this message translates to:
  /// **'Network interrupted, tap retry'**
  String get fileListErrorNetwork;

  /// Error reason: timeout (retryable).
  ///
  /// In en, this message translates to:
  /// **'Download timed out, tap retry'**
  String get fileListErrorTimeout;

  /// Error message when local cache read fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to load file data'**
  String get fileListLoadError;

  /// Button to retry loading after error.
  ///
  /// In en, this message translates to:
  /// **'Retry loading'**
  String get fileListRetryLoad;

  /// SnackBar message after deleting a file.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get fileListDeletedToast;

  /// SnackBar action to undo deletion.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get fileListUndo;

  /// Bottom bar shown when offline.
  ///
  /// In en, this message translates to:
  /// **'Offline · downloaded files can be opened; new downloads resume when reconnected'**
  String get fileListOfflineBar;

  /// Relative age caption for a clip under a minute old.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get fileListTimeJustNow;

  /// Relative age caption in minutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min ago'**
  String fileListTimeMinutesAgo(int count);

  /// Relative age caption in hours.
  ///
  /// In en, this message translates to:
  /// **'{count} hr ago'**
  String fileListTimeHoursAgo(int count);

  /// Relative age caption in days.
  ///
  /// In en, this message translates to:
  /// **'{count} d ago'**
  String fileListTimeDaysAgo(int count);

  /// Overflow-menu action: copy a downloaded file elsewhere.
  ///
  /// In en, this message translates to:
  /// **'Save as…'**
  String get fileListButtonSaveAs;

  /// Tooltip for the file row overflow menu.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get fileListMoreActions;

  /// Caption: source device name.
  ///
  /// In en, this message translates to:
  /// **'from {device}'**
  String fileListFromDevice(String device);

  /// Status bar: number of active downloads.
  ///
  /// In en, this message translates to:
  /// **'Downloading {count}'**
  String fileListDownloadingCount(int count);

  /// Status bar: number of queued downloads.
  ///
  /// In en, this message translates to:
  /// **'Queued {count}'**
  String fileListQueuedCount(int count);

  /// Refresh button for the mDNS discovery list when no hub is found.
  ///
  /// In en, this message translates to:
  /// **'Search again'**
  String get pairingGuideRefresh;

  /// Screen-reader state appended to a list row whose item is pinned (PRD §5 accessibility).
  ///
  /// In en, this message translates to:
  /// **'Favorited'**
  String get a11yItemPinnedState;

  /// Screen-reader label of the file status badge when a failed download can be retried (PRD §5 accessibility).
  ///
  /// In en, this message translates to:
  /// **'Download failed, retry available'**
  String get fileListStatusFailedRetryable;

  /// Screen-reader announcement for the wizard progress rail.
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}: {name}'**
  String pairingGuideStepAnnouncement(int current, int total, String name);

  /// Sub-heading of the discovery step.
  ///
  /// In en, this message translates to:
  /// **'Pick the hub QCopy found nearby, or enter its address yourself.'**
  String get pairingGuideLeadDiscovery;

  /// Sub-heading of the address step.
  ///
  /// In en, this message translates to:
  /// **'Type the hub address and the pairing code shown on its dashboard.'**
  String get pairingGuideLeadAddress;

  /// Sub-heading of the fingerprint step.
  ///
  /// In en, this message translates to:
  /// **'Compare this value with the dashboard before continuing.'**
  String get pairingGuideLeadFingerprint;

  /// Sub-heading of the pairing code step.
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit code the dashboard shows right now.'**
  String get pairingGuideLeadCode;

  /// Count line above the discovered hub list.
  ///
  /// In en, this message translates to:
  /// **'{count} hub(s) found'**
  String pairingGuideHubCountFound(int count);

  /// Badge on a hub that came from mDNS discovery.
  ///
  /// In en, this message translates to:
  /// **'Discovered locally'**
  String get pairingGuideHubFromLan;

  /// First troubleshooting check in the discovery empty state.
  ///
  /// In en, this message translates to:
  /// **'QCopy is running on the hub machine'**
  String get pairingGuideEmptyCheckHub;

  /// Second troubleshooting check in the discovery empty state.
  ///
  /// In en, this message translates to:
  /// **'Both machines are on the same LAN or Wi-Fi'**
  String get pairingGuideEmptyCheckNetwork;

  /// Third troubleshooting check in the discovery empty state.
  ///
  /// In en, this message translates to:
  /// **'The firewall allows mDNS (UDP 5353)'**
  String get pairingGuideEmptyCheckFirewall;

  /// Lead-in to the manual entry action from the empty state.
  ///
  /// In en, this message translates to:
  /// **'Still nothing? Connect by address instead.'**
  String get pairingGuideEmptyActions;

  /// Title of the discovery panel shown when the local-network permission is not granted.
  ///
  /// In en, this message translates to:
  /// **'QCopy cannot reach your local network'**
  String get pairingGuideLanAccessTitle;

  /// Explanation of why discovery returns nothing without local network access.
  ///
  /// In en, this message translates to:
  /// **'Android blocks the mDNS traffic that hub discovery relies on until local network access is allowed.'**
  String get pairingGuideLanAccessBody;

  /// Button label that raises the local network permission prompt.
  ///
  /// In en, this message translates to:
  /// **'Allow local network access'**
  String get pairingGuideLanAccessAction;

  /// Shown when the permission is permanently denied.
  ///
  /// In en, this message translates to:
  /// **'The prompt will not appear again — grant it under System settings > Apps > QCopy > Permissions.'**
  String get pairingGuideLanAccessSettingsHint;

  /// Discovery action that opens the camera to scan the hub's pairing QR (mobile only).
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get pairingGuideScanQr;

  /// Title of the fullscreen QR scan page.
  ///
  /// In en, this message translates to:
  /// **'Scan the pairing QR code'**
  String get qrScanTitle;

  /// Guidance shown while the camera preview is live.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the pairing QR code on the hub dashboard.'**
  String get qrScanHint;

  /// Title of the panel shown when camera access is denied.
  ///
  /// In en, this message translates to:
  /// **'Camera permission not granted'**
  String get qrScanCameraDenied;

  /// Recovery hint for the denied-camera state.
  ///
  /// In en, this message translates to:
  /// **'Enable the camera under System settings > Apps > QCopy > Permissions, then try again.'**
  String get qrScanCameraDeniedHint;

  /// Button that re-requests camera access.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get qrScanRetry;

  /// Button on the denied-camera state that returns to the wizard (manual entry).
  ///
  /// In en, this message translates to:
  /// **'Enter manually instead'**
  String get qrScanUseManual;

  /// Shown after a code was read but it did not parse as a QCopy pairing payload.
  ///
  /// In en, this message translates to:
  /// **'That was not a QCopy pairing QR — aim at the code on the hub dashboard.'**
  String get qrScanInvalidHint;

  /// Warning on the fingerprint step when the AUTH_CHALLENGE fingerprint differs from the fp carried in the scanned QR.
  ///
  /// In en, this message translates to:
  /// **'Does not match the QR reference code — verify the hub before confirming.'**
  String get pairingGuideFingerprintQrMismatch;

  /// Accessibility label for the copy-address button.
  ///
  /// In en, this message translates to:
  /// **'Copy address'**
  String get pairingGuideCopyAddress;

  /// Accessibility label for the copy-fingerprint button.
  ///
  /// In en, this message translates to:
  /// **'Copy fingerprint'**
  String get pairingGuideCopyFingerprint;

  /// Toast shown after copying a value.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get pairingGuideCopiedToast;

  /// Button that pastes the pairing code from the clipboard.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get pairingGuidePaste;

  /// Label of the host:port field.
  ///
  /// In en, this message translates to:
  /// **'Hub address'**
  String get pairingGuideHubAddressLabel;

  /// Helper caption for the host:port field.
  ///
  /// In en, this message translates to:
  /// **'IP or hostname plus port'**
  String get pairingGuideHubAddressHelper;

  /// Helper caption for the pairing ID field.
  ///
  /// In en, this message translates to:
  /// **'From the pairing invite dialog'**
  String get pairingGuidePairingIdHelper;

  /// Row label for the fingerprint value in the summary card.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint'**
  String get pairingGuideFingerprintLabel;

  /// Detail line of the invite info banner on the address step.
  ///
  /// In en, this message translates to:
  /// **'Dashboard → Device management → Pair a new device. Invites expire quickly.'**
  String get pairingGuideInviteDetail;

  /// Explanation of why fingerprint verification is required.
  ///
  /// In en, this message translates to:
  /// **'The fingerprint is only visible on your two devices, so a match proves you are talking to your own hub.'**
  String get pairingGuideFingerprintWhy;

  /// Title of the device summary card on the success screen.
  ///
  /// In en, this message translates to:
  /// **'Paired hub'**
  String get pairingGuidePairedHubTitle;

  /// Row label for the assigned device ID in the summary card.
  ///
  /// In en, this message translates to:
  /// **'Device ID'**
  String get pairingGuideDeviceIdFieldLabel;

  /// Label of the machine error code chip on the failure screen.
  ///
  /// In en, this message translates to:
  /// **'Error code'**
  String get pairingGuideErrorCodeLabel;

  /// Group title for the live connection status card.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get settingsStatusSection;

  /// Fallback label when the session has not published a status yet.
  ///
  /// In en, this message translates to:
  /// **'Status unavailable'**
  String get settingsStatusUnknown;

  /// Status label when the session reports needsPairing.
  ///
  /// In en, this message translates to:
  /// **'This device must be paired again'**
  String get settingsStatusNeedsPairing;

  /// Manual reconnect action on the connection status card (offline / reconnecting).
  ///
  /// In en, this message translates to:
  /// **'Retry now'**
  String get settingsStatusRetry;

  /// Row label for the authenticated device id.
  ///
  /// In en, this message translates to:
  /// **'Device ID'**
  String get settingsDeviceIdLabel;

  /// Row label for the offline queue depth.
  ///
  /// In en, this message translates to:
  /// **'Queued offline changes'**
  String get settingsQueuedLabel;

  /// Footer under the hub address group.
  ///
  /// In en, this message translates to:
  /// **'Changes apply as you edit; there is no save button.'**
  String get settingsInstantApply;

  /// No description provided for @settingsSectionConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get settingsSectionConnection;

  /// No description provided for @settingsConnectionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Status · Hub · Trust'**
  String get settingsConnectionSubtitle;

  /// No description provided for @settingsSectionPreferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get settingsSectionPreferences;

  /// No description provided for @settingsPreferencesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications · Appearance · Language'**
  String get settingsPreferencesSubtitle;

  /// No description provided for @settingsSectionDesktop.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get settingsSectionDesktop;

  /// No description provided for @settingsDesktopSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Desktop only'**
  String get settingsDesktopSubtitle;

  /// No description provided for @settingsSectionAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsSectionAbout;

  /// No description provided for @settingsBandOnline.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get settingsBandOnline;

  /// No description provided for @settingsBandReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting'**
  String get settingsBandReconnecting;

  /// No description provided for @settingsBandOffline.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get settingsBandOffline;

  /// No description provided for @settingsBandNeedsPairing.
  ///
  /// In en, this message translates to:
  /// **'This device needs re-pairing'**
  String get settingsBandNeedsPairing;

  /// Footer under the fingerprint and trust group.
  ///
  /// In en, this message translates to:
  /// **'Compare this with the dashboard fingerprint. A mismatch means the connection was not to your own hub.'**
  String get settingsFingerprintHint;

  /// Footer under the notifications group.
  ///
  /// In en, this message translates to:
  /// **'Needed for clipboard and file updates pushed by the hub.'**
  String get settingsNotificationsHint;

  /// Group title for the desktop auto-start row.
  ///
  /// In en, this message translates to:
  /// **'Startup'**
  String get settingsStartupSection;

  /// Recap of the previous connection probe under the probe row.
  ///
  /// In en, this message translates to:
  /// **'Last probe: {result}'**
  String settingsLastProbe(String result);

  /// Shell rail tab: the chat surface (scheme E 2026-10).
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get shellTabChat;

  /// Shell rail tab: the files surface.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get shellTabFiles;

  /// Shell rail tab: favorites — a peer of the 文件 tab since 2026-12 (it used to be the last 文件 sub-item).
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get shellTabFavorites;

  /// Shell rail tab: settings (pinned to the rail bottom).
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get shellTabSettings;

  /// Shell rail tab: transfer queue (between favorites and settings).
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get shellTabQueue;

  /// Rail badge when there are no pending rows but confirmed transfers are in flight.
  ///
  /// In en, this message translates to:
  /// **'{n} active'**
  String queueBadgeActive(int n);

  /// Empty state of the transfer queue page.
  ///
  /// In en, this message translates to:
  /// **'Queue is all caught up'**
  String get queueEmptyTitle;

  /// Placeholder of the rail's top search field (opens the search panel).
  ///
  /// In en, this message translates to:
  /// **'Search clips…'**
  String get shellSearchPlaceholder;

  /// Rail bottom status line: sync enabled with online/offline terminal counts.
  ///
  /// In en, this message translates to:
  /// **'Sync on · {online} online, {offline} offline'**
  String syncStatusLine(int online, int offline);

  /// Pairing card title above the hub name.
  ///
  /// In en, this message translates to:
  /// **'Hub'**
  String get shellPairingHub;

  /// Pairing card verify-result chip: the fingerprint matches the trust anchor.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get shellPairingVerified;

  /// Pairing card verify-result chip: no fingerprint anchor stored yet.
  ///
  /// In en, this message translates to:
  /// **'Not verified'**
  String get shellPairingUnverified;

  /// Pairing card section row label: the trusted fingerprint.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint'**
  String get shellPairingFingerprintLabel;

  /// Pairing card key-value row label: the paired hub's software version.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get shellPairingVersionLabel;

  /// Pairing card key-value row label: number of paired terminals.
  ///
  /// In en, this message translates to:
  /// **'Terminals'**
  String get shellPairingTerminalsLabel;

  /// Pairing card key-value row value: terminal count (— when the hub protocol does not report it).
  ///
  /// In en, this message translates to:
  /// **'{count}'**
  String shellPairingTerminalCount(String count);

  /// Chat upload bar placeholder: text goes to the hub, Enter sends.
  ///
  /// In en, this message translates to:
  /// **'Type or paste — Enter uploads to the hub'**
  String get uploadBarHint;

  /// Chat upload bar primary button.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get uploadBarAction;

  /// Chat upload bar file-picker button.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get uploadBarFile;

  /// Summary panel type tab: pinned items only.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get panelTabFavorite;

  /// Summary panel type tab: saved snippets (empty state until the snippet store lands).
  ///
  /// In en, this message translates to:
  /// **'New snippet'**
  String get panelTabNewSnippet;

  /// Empty state of the New-snippet tab.
  ///
  /// In en, this message translates to:
  /// **'No snippets yet'**
  String get panelSnippetEmptyTitle;

  /// Summary panel bottom-bar hint: ←/→ moves the card selection.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get panelHintMove;

  /// Summary panel bottom-bar hint: Enter pastes the selection.
  ///
  /// In en, this message translates to:
  /// **'Paste to the front app'**
  String get panelPasteHint;

  /// Summary panel bottom-bar hint: Ctrl+Enter forwards via the hub (never a targeted send).
  ///
  /// In en, this message translates to:
  /// **'Forward to other terminals'**
  String get panelForwardHint;

  /// Summary panel terminal filter: no restriction.
  ///
  /// In en, this message translates to:
  /// **'All terminals'**
  String get panelTerminalAll;

  /// Desktop context-menu shortcut column: open.
  ///
  /// In en, this message translates to:
  /// **'Enter'**
  String get contextMenuShortcutOpen;

  /// Desktop context-menu shortcut column: download.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+D'**
  String get contextMenuShortcutDownload;

  /// Desktop context-menu shortcut column: pin/unpin.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+P'**
  String get contextMenuShortcutPin;

  /// Desktop context-menu shortcut column: delete.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+Del'**
  String get contextMenuShortcutDelete;

  /// Desktop context-menu entry on image clips: save-as (issue #202).
  ///
  /// In en, this message translates to:
  /// **'Save image'**
  String get contextMenuSaveImage;

  /// Desktop context-menu entry on picture-bearing clips: write the image to the system clipboard (issue #202).
  ///
  /// In en, this message translates to:
  /// **'Copy image'**
  String get contextMenuCopyImage;

  /// File table column header: name.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get fileColumnName;

  /// File table column header: type.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get fileColumnType;

  /// File table column header: size.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get fileColumnSize;

  /// File table column header: source terminal.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get fileColumnSource;

  /// File table column header: time.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get fileColumnTime;

  /// Preview pane meta row: source terminal.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get filePreviewSource;

  /// Preview pane meta row: time.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get filePreviewTime;

  /// Preview pane meta row: file type.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get filePreviewType;

  /// Preview pane meta row: size.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get filePreviewSize;

  /// Preview pane meta row: local cache path.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get filePreviewPath;

  /// Preview pane meta row: content hash.
  ///
  /// In en, this message translates to:
  /// **'Hash'**
  String get filePreviewHashLabel;

  /// Preview pane hash row value: the dedup hash was integrity-checked against the hub.
  ///
  /// In en, this message translates to:
  /// **'Matches the hub'**
  String get filePreviewHashVerified;

  /// Preview pane meta row: retention policy.
  ///
  /// In en, this message translates to:
  /// **'Retention'**
  String get filePreviewRetention;

  /// Marker shown on items held back from the hub by sensitive-content rules.
  ///
  /// In en, this message translates to:
  /// **'Sensitive · not uploaded'**
  String get sensitiveMarker;

  /// Sidebar category: every clip in the ledger.
  ///
  /// In en, this message translates to:
  /// **'All content'**
  String get fileNavAll;

  /// Sidebar category: image clips and image-shaped files.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get fileNavImage;

  /// Sidebar category: text clips (also the type label of one).
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get fileNavText;

  /// Sidebar category: file_small + file_large clips.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get fileNavFile;

  /// Sidebar category: pinned clips (also the row badge tooltip).
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get fileNavFavorite;

  /// Sidebar device card fallback when no device id is paired yet.
  ///
  /// In en, this message translates to:
  /// **'Unpaired'**
  String get fileNavDeviceUnpaired;

  /// Sidebar device card sync line.
  ///
  /// In en, this message translates to:
  /// **'Sync on · {count} online'**
  String fileNavSyncOnline(int count);

  /// Tooltip of the file page's sort flyout.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get fileSortTooltip;

  /// Sort option: newest first.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get fileSortNewest;

  /// Sort option: oldest first.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get fileSortOldest;

  /// Sort option: largest file first.
  ///
  /// In en, this message translates to:
  /// **'Largest'**
  String get fileSortSize;

  /// Tooltip of the view-toggle button when the grid is showing.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get fileViewList;

  /// Tooltip of the view-toggle button when the list is showing.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get fileViewGrid;

  /// Bottom status bar: rows the surface currently shows.
  ///
  /// In en, this message translates to:
  /// **'{count} items'**
  String fileStatusBarTotal(int count);

  /// Bottom status bar: the selection and its byte total.
  ///
  /// In en, this message translates to:
  /// **'{count} selected ({size})'**
  String fileStatusBarSelected(int count, String size);

  /// Bottom status bar: the keyboard / pointer affordances of the list.
  ///
  /// In en, this message translates to:
  /// **'↑↓←→ move · Enter copies · double-click opens'**
  String get fileStatusBarHint;

  /// Preview pane meta row: pixel size of a picture.
  ///
  /// In en, this message translates to:
  /// **'Dimensions'**
  String get filePreviewDimensions;

  /// Preview pane meta row value: width × height in pixels.
  ///
  /// In en, this message translates to:
  /// **'{width} × {height}'**
  String filePreviewDimensionsValue(int width, int height);

  /// Preview pane meta row: the item's download / sync state.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get filePreviewSyncStatus;

  /// Preview pane primary action: copy the item to the clipboard.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get filePreviewCopy;

  /// Preview pane placeholder title while no row is selected.
  ///
  /// In en, this message translates to:
  /// **'Nothing selected'**
  String get filePreviewEmptyTitle;

  /// Preview pane placeholder body while no row is selected.
  ///
  /// In en, this message translates to:
  /// **'Select an item to see its preview and details here'**
  String get filePreviewEmptyBody;

  /// Snackbar when a copy is asked for a blob that is not cached locally.
  ///
  /// In en, this message translates to:
  /// **'Not on this device yet — download it first'**
  String get fileListCopyUnavailable;

  /// First-launch onboarding: skip button (jumps to the ready page).
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get onboardingSkip;

  /// Onboarding page 1 headline.
  ///
  /// In en, this message translates to:
  /// **'Copy here,\npaste on another device'**
  String get onboardingS1Title;

  /// Onboarding page 1 body.
  ///
  /// In en, this message translates to:
  /// **'Text, images and files bridge in real time between devices on the same LAN. Clipboard history stays on your own hub.'**
  String get onboardingS1Body;

  /// Onboarding page 2 headline.
  ///
  /// In en, this message translates to:
  /// **'The relay is\nyour own NAS'**
  String get onboardingS2Title;

  /// Onboarding page 2 body.
  ///
  /// In en, this message translates to:
  /// **'The hub runs on your fnOS NAS and only speaks on the LAN. No third-party upload, no cross-network — the XChaCha20-encrypted session lives only between your devices and the hub.'**
  String get onboardingS2Body;

  /// Onboarding page 3 headline.
  ///
  /// In en, this message translates to:
  /// **'Connect your hub in three steps'**
  String get onboardingS3Title;

  /// Onboarding page 3 body.
  ///
  /// In en, this message translates to:
  /// **'Can\'t scan? Enter the address by hand: host:9443 + the 8-char pairing code + the 6-digit rotating code. Android needs the \"local network\" permission or discovery finds nothing.'**
  String get onboardingS3Body;

  /// Onboarding page 4 (ready) headline.
  ///
  /// In en, this message translates to:
  /// **'Ready?'**
  String get onboardingS4Title;

  /// Onboarding page 4 (ready) body.
  ///
  /// In en, this message translates to:
  /// **'Next is the pairing guide — step one is scanning the QR code on the hub dashboard.'**
  String get onboardingS4Body;

  /// Onboarding ready-page card title.
  ///
  /// In en, this message translates to:
  /// **'Before you start, two things'**
  String get onboardingReadyCardTitle;

  /// Onboarding ready-page LAN fact.
  ///
  /// In en, this message translates to:
  /// **'This device must be on the same LAN as the hub. Cross-network is not supported — and not needed.'**
  String get onboardingReadyLan;

  /// Onboarding ready-page permission fact.
  ///
  /// In en, this message translates to:
  /// **'Android will ask for the \"nearby devices / local network\" permission; without it you can only enter the address by hand.'**
  String get onboardingReadyPerm;

  /// Onboarding primary CTA on pages 1-3 (hands off to the pairing guide).
  ///
  /// In en, this message translates to:
  /// **'Scan the hub QR code'**
  String get onboardingCtaScan;

  /// Onboarding primary CTA on the ready page.
  ///
  /// In en, this message translates to:
  /// **'Open the pairing guide'**
  String get onboardingCtaStart;

  /// Onboarding secondary CTA (also lands on the guide).
  ///
  /// In en, this message translates to:
  /// **'Enter address manually'**
  String get onboardingCtaManual;

  /// Onboarding footer note on pages 1-3.
  ///
  /// In en, this message translates to:
  /// **'The hub must be running — App.QCopy.Hub from the fnOS app center'**
  String get onboardingFootHub;

  /// Onboarding footer note on the ready page.
  ///
  /// In en, this message translates to:
  /// **'Once paired, the clipboard history and files pages start filling up'**
  String get onboardingFootDone;

  /// Scene label: the other (already paired) device.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get onboardingSceneDesktop;

  /// Scene label: the device being onboarded.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get onboardingSceneThis;

  /// Scene label under the hub box (page 2).
  ///
  /// In en, this message translates to:
  /// **'Hub on your fnOS NAS · gateway 9443'**
  String get onboardingSceneHubTag;

  /// Scene label: landing confirmation (page 1).
  ///
  /// In en, this message translates to:
  /// **'synced 0.2s'**
  String get onboardingSyncDone;

  /// Onboarding page 3, step 1 label.
  ///
  /// In en, this message translates to:
  /// **'Create the invite on the dashboard'**
  String get onboardingStep1;

  /// Onboarding page 3, step 2 label.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the QR'**
  String get onboardingStep2;

  /// Onboarding page 3, step 3 label.
  ///
  /// In en, this message translates to:
  /// **'Verify the fingerprint, confirm'**
  String get onboardingStep3;

  /// Onboarding page 3 fingerprint strip label.
  ///
  /// In en, this message translates to:
  /// **'Hub fingerprint (first 8 bytes)'**
  String get onboardingFpLabel;

  /// Onboarding page 3 fingerprint sample value, explicitly marked as an example.
  ///
  /// In en, this message translates to:
  /// **'17E875C9 · sample'**
  String get onboardingFpSample;

  /// Sample clipboard content used by the page-1 scene (locale-neutral command line).
  ///
  /// In en, this message translates to:
  /// **'git push origin HEAD'**
  String get onboardingSampleClip;

  /// Mobile chat filter menu: show only favorited items (favorites iteration).
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get filterFavorite;

  /// Tooltip + Semantics for the hollow-dot badge: the favorite exists on this device only, the hub has no such record (NOT_FOUND).
  ///
  /// In en, this message translates to:
  /// **'Local-only favorite (not on the hub)'**
  String get favoriteLocalOnlyTooltip;

  /// Shown next to the favorites section header when the favorite load limit is reached (P2-1).
  ///
  /// In en, this message translates to:
  /// **'At the favorite limit — the rest stays stored'**
  String get favoriteCapHint;

  /// Settings section title for pinning the QCopy widgets onto the launcher (widget iteration round 12).
  ///
  /// In en, this message translates to:
  /// **'Home-screen widget'**
  String get settingsWidgetSection;

  /// Tile that pins W1, the 4x2 recent-clips list widget.
  ///
  /// In en, this message translates to:
  /// **'Recent list'**
  String get settingsWidgetListTile;

  /// Tile that pins W2, the 4x3 featured-plus-history widget.
  ///
  /// In en, this message translates to:
  /// **'Hybrid'**
  String get settingsWidgetHybridTile;

  /// SnackBar shown when requestPinAppWidget is unavailable or refused; guides the user to the manual picker.
  ///
  /// In en, this message translates to:
  /// **'Your launcher doesn\'t support one-tap adding: long-press an empty spot on the home screen and add it from Widgets.'**
  String get settingsWidgetManualFallback;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get queueGroupPending;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Transferring'**
  String get queueGroupActive;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get queueGroupFailed;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get queueFilterAll;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get queueActionConfirm;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Ignore'**
  String get queueActionIgnore;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get queueActionRetry;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get queueActionRemove;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Confirm all'**
  String get queueBatchConfirmAll;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Ignore all'**
  String get queueBatchIgnoreAll;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Source file is gone'**
  String get queueMissingSource;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Hashing'**
  String get queuePhaseHashing;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Uploading'**
  String get queuePhaseUploading;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Pushing'**
  String get queuePhasePushing;

  /// Queue page string (2026-12 size-limit iteration, T-5).
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get queuePhaseQueued;

  /// Empty-state hint with the current sync size limit.
  ///
  /// In en, this message translates to:
  /// **'Copies over {mb} MB wait here until you confirm them'**
  String queueEmptyHint(int mb);

  /// Settings sync-limit string (2026-12 size-limit iteration, T-6).
  ///
  /// In en, this message translates to:
  /// **'File sync limit'**
  String get settingsSyncLimitSection;

  /// Settings sync-limit string (2026-12 size-limit iteration, T-6).
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get settingsSyncLimitCustom;

  /// Settings sync-limit string (2026-12 size-limit iteration, T-6).
  ///
  /// In en, this message translates to:
  /// **'Oversized-capture banner'**
  String get settingsSyncLimitBanner;

  /// Three-part rule line under the preset pills ({mb} = current limit).
  ///
  /// In en, this message translates to:
  /// **'Copies up to {mb} MB sync automatically; larger ones wait in the transfer queue for your confirmation; anything over 50 MB is skipped.'**
  String settingsSyncLimitRule(int mb);

  /// Banner switch subtitle (PRD A-8).
  ///
  /// In en, this message translates to:
  /// **'Show a banner in the top-right corner when a copy exceeds the sync limit.'**
  String get settingsSyncLimitBannerSubtitle;

  /// Capture banner action (2026-12 size-limit iteration, T-7).
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get queueBannerGoToConfirm;

  /// Capture banner action (2026-12 size-limit iteration, T-7).
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get queueBannerLater;

  /// Capture banner body (2026-12 size-limit iteration, T-7).
  ///
  /// In en, this message translates to:
  /// **'{name} exceeds the sync limit ({size})'**
  String queueBannerBody(String name, String size);

  /// Label of the glass background preset row (liquid glass T-2).
  ///
  /// In en, this message translates to:
  /// **'Background'**
  String get settingsGlassBackgroundLabel;

  /// Name of the aurora-dawn background preset.
  ///
  /// In en, this message translates to:
  /// **'Aurora dawn'**
  String get glassPresetDawn;

  /// Name of the tundra background preset.
  ///
  /// In en, this message translates to:
  /// **'Tundra'**
  String get glassPresetTundra;

  /// Name of the dusk background preset.
  ///
  /// In en, this message translates to:
  /// **'Dusk'**
  String get glassPresetDusk;

  /// Name of the ink background preset.
  ///
  /// In en, this message translates to:
  /// **'Ink'**
  String get glassPresetInk;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
