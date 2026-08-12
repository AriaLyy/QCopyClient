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

  /// Application name shown in the window title and tray.
  ///
  /// In en, this message translates to:
  /// **'QCopy'**
  String get appTitle;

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

  /// System toast shown when the server kicks (revokes) this device.
  ///
  /// In en, this message translates to:
  /// **'This device has been revoked'**
  String get trayKickedToast;

  /// Placeholder text for the history popup search field.
  ///
  /// In en, this message translates to:
  /// **'Search clipboard…'**
  String get historySearchHint;

  /// Section header for pinned clip items.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get historyPinnedSection;

  /// Section header for recent clip items.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get historyRecentSection;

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
  /// **'Pin'**
  String get historyPinTooltip;

  /// Tooltip for the unpin button on a pinned clip item.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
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

  /// Window title for the settings window.
  ///
  /// In en, this message translates to:
  /// **'QCopy Settings'**
  String get settingsTitle;

  /// Section header for hub connection settings.
  ///
  /// In en, this message translates to:
  /// **'Hub'**
  String get settingsHubSection;

  /// Label for the hub host:port input field.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get settingsHostLabel;

  /// Placeholder for the hub host:port input.
  ///
  /// In en, this message translates to:
  /// **'192.168.1.10:8443'**
  String get settingsHostHint;

  /// Validation error for an invalid host:port.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid host:port, e.g. 192.168.1.10:8443'**
  String get settingsHostError;

  /// Button to test the hub connection.
  ///
  /// In en, this message translates to:
  /// **'Test connection'**
  String get settingsTestConnection;

  /// Button label shown while testing the connection.
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get settingsTesting;

  /// Toast shown on a successful connection test.
  ///
  /// In en, this message translates to:
  /// **'Connection successful · {ms}ms latency'**
  String settingsTestSuccess(int ms);

  /// Toast shown on a failed connection test.
  ///
  /// In en, this message translates to:
  /// **'Cannot connect: {reason}'**
  String settingsTestFail(String reason);

  /// Section header for fingerprint management.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint & Trust'**
  String get settingsFingerprintSection;

  /// Label above the displayed server fingerprint.
  ///
  /// In en, this message translates to:
  /// **'Current trusted fingerprint (first 8 bytes):'**
  String get settingsFingerprintLabel;

  /// Shown when no fingerprint has been established.
  ///
  /// In en, this message translates to:
  /// **'Not paired yet — no fingerprint to display'**
  String get settingsFingerprintNone;

  /// Button to begin pairing when no fingerprint exists.
  ///
  /// In en, this message translates to:
  /// **'Start pairing'**
  String get settingsStartPairing;

  /// Danger button to trigger re-pairing.
  ///
  /// In en, this message translates to:
  /// **'Re-pair…'**
  String get settingsRePair;

  /// Title of the re-pair confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Re-pair with hub?'**
  String get settingsRePairConfirmTitle;

  /// Body text of the re-pair confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'This will clear the current trust and start a new pairing flow. Use this when the fingerprint changed, the private key is corrupted, or the hub was replaced. Continue?'**
  String get settingsRePairConfirmBody;

  /// Confirm button in the re-pair dialog.
  ///
  /// In en, this message translates to:
  /// **'Re-pair'**
  String get settingsRePairConfirmButton;

  /// Cancel button label.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get settingsCancel;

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

  /// Label for the theme selection.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsThemeLabel;

  /// Theme option: follow system.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsThemeSystem;

  /// Theme option: light mode.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// Theme option: dark mode.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// Warning bar shown when the fingerprint mismatch is detected.
  ///
  /// In en, this message translates to:
  /// **'Hub fingerprint changed — possible migration or hijack. Connection refused for your safety.'**
  String get settingsFingerprintWarning;

  /// Tooltip/button to copy the fingerprint.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get settingsCopyFingerprint;

  /// Toast shown after copying the fingerprint.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint copied'**
  String get settingsFingerprintCopied;

  /// Status bar text when online with a device name.
  ///
  /// In en, this message translates to:
  /// **'Connected · {device}'**
  String settingsStatusOnlineDevice(String device);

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

  /// Step indicator label: TOTP code step.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get pairingGuideStepCode;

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
  /// **'For cross-network or isolated environments, enter the address manually.'**
  String get pairingGuideManualInputHint;

  /// Section header above the discovered hub list.
  ///
  /// In en, this message translates to:
  /// **'Select a QCopy hub'**
  String get pairingGuideSelectHub;

  /// Section header for the host:port input step.
  ///
  /// In en, this message translates to:
  /// **'Enter hub address'**
  String get pairingGuideEnterAddress;

  /// Placeholder for the hub address input.
  ///
  /// In en, this message translates to:
  /// **'192.168.1.10:8443'**
  String get pairingGuideHostHint;

  /// Label for the pairing ID input field.
  ///
  /// In en, this message translates to:
  /// **'Pairing ID'**
  String get pairingGuidePairingIdLabel;

  /// Placeholder for the pairing ID input.
  ///
  /// In en, this message translates to:
  /// **'Copy from the dashboard'**
  String get pairingGuidePairingIdHint;

  /// Helper text reminding the user to generate an invite first.
  ///
  /// In en, this message translates to:
  /// **'Make sure the dashboard has generated a pairing invite.'**
  String get pairingGuideEnsureInvite;

  /// Validation error for an invalid hub address.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid address, e.g. 192.168.1.10:8443'**
  String get pairingGuideHostError;

  /// Validation error for a missing pairing ID.
  ///
  /// In en, this message translates to:
  /// **'Please enter the pairing ID from the dashboard.'**
  String get pairingGuidePairingIdError;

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

  /// Label above the displayed server fingerprint.
  ///
  /// In en, this message translates to:
  /// **'Hub fingerprint (first 8 bytes):'**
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

  /// Section header for the TOTP input step.
  ///
  /// In en, this message translates to:
  /// **'Enter pairing code'**
  String get pairingGuideEnterTotp;

  /// Label above the TOTP input fields.
  ///
  /// In en, this message translates to:
  /// **'6-digit pairing code from dashboard (updates every 30s):'**
  String get pairingGuideTotpLabel;

  /// Countdown text showing when the TOTP code will refresh.
  ///
  /// In en, this message translates to:
  /// **'Code refreshes in {seconds}s'**
  String pairingGuideTotpRefreshIn(int seconds);

  /// Warning text when less than 5 seconds remain.
  ///
  /// In en, this message translates to:
  /// **'Expiring soon…'**
  String get pairingGuideTotpExpiringSoon;

  /// Toast shown when the TOTP window rotates and input is cleared.
  ///
  /// In en, this message translates to:
  /// **'Pairing code refreshed, please re-enter'**
  String get pairingGuideTotpRefreshed;

  /// Button to begin the SPAKE2 handshake.
  ///
  /// In en, this message translates to:
  /// **'Start pairing'**
  String get pairingGuideStartPairing;

  /// Title shown during the handshake step.
  ///
  /// In en, this message translates to:
  /// **'Handshaking with hub…'**
  String get pairingGuideHandshaking;

  /// Status text during the SPAKE2 handshake.
  ///
  /// In en, this message translates to:
  /// **'SPAKE2 handshake · verifying code and signature'**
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

  /// Failure reason for SPAKE2 verification failure.
  ///
  /// In en, this message translates to:
  /// **'TOTP mismatch or payload tampered. Check the code and try again.'**
  String get pairingGuideFailSpake2;

  /// Failure reason for ed25519 signature failure.
  ///
  /// In en, this message translates to:
  /// **'Signature verification error.'**
  String get pairingGuideFailSig;

  /// Failure reason for used/expired pairing ID.
  ///
  /// In en, this message translates to:
  /// **'Pairing invite already used or expired. Please regenerate on the dashboard.'**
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

  /// Button to go back to the TOTP step from failure.
  ///
  /// In en, this message translates to:
  /// **'Back to pairing code'**
  String get pairingGuideRetryTotp;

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
  /// **'Pinned ({count})'**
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
  /// **'Pin'**
  String get fileListButtonPin;

  /// Tooltip: unpin file.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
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
