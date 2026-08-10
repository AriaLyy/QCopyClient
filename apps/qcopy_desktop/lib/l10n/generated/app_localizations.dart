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
