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
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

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
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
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
  /// **'192.168.1.10:8443'**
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
  /// **'Re-pair'**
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
  /// **'The administrator revoked this device on the hub. To continue using QCopy, pair again.'**
  String get revokedBody;

  /// Secondary hint on the revoked page about switching devices / reinstalls.
  ///
  /// In en, this message translates to:
  /// **'If this comes from switching devices or reinstalling, revoke the old device on the dashboard before pairing again.'**
  String get revokedHint;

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

  /// Filter chip: no type/pin restriction (UI §4.1).
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// Filter chip: pinned items only, with the live pin count.
  ///
  /// In en, this message translates to:
  /// **'Pinned {count}'**
  String filterPinned(int count);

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
  /// **'Pinned ({count})'**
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
  /// **'Pin'**
  String get itemPinAction;

  /// Context-menu / tooltip action to unpin an item.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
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

  /// Context-menu dismissal action.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get menuCancel;

  /// SnackBar confirmation after a copy (US-T05 AC3).
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copiedSnackbar;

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
  /// **'Nothing pinned yet'**
  String get emptyPinnedTitle;

  /// Pinned-filter empty state body (UI §4.3).
  ///
  /// In en, this message translates to:
  /// **'Long-press any item to pin it'**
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

  /// Semantic label for the attachment (paper-clip) button.
  ///
  /// In en, this message translates to:
  /// **'Attach files'**
  String get inputAttachTooltip;

  /// Banner above the input bar while offline, with the queue depth (UI §3.2).
  ///
  /// In en, this message translates to:
  /// **'Offline · sends will queue ({count}) and go out when back'**
  String offlineQueueBanner(int count);
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {


  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en': return AppLocalizationsEn();
    case 'zh': return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.'
  );
}
