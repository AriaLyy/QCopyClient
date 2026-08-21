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
  /// **'Nothing synced yet — pair with your hub to get started'**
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

  /// Settings scaffold placeholder body (real sections land in T-35).
  ///
  /// In en, this message translates to:
  /// **'Settings sections arrive in an upcoming release'**
  String get settingsScaffoldBody;

  /// Pairing guide page AppBar title (mobile scan path).
  ///
  /// In en, this message translates to:
  /// **'Scan to pair'**
  String get pairingTitle;

  /// Pairing guide scaffold placeholder body (full 5-step flow lands in T-32).
  ///
  /// In en, this message translates to:
  /// **'Pair with the QCopy hub to sync your clipboard and files'**
  String get pairingBody;

  /// Button on the pairing page that opens the manual host:port fallback.
  ///
  /// In en, this message translates to:
  /// **'Manual setup'**
  String get pairingManualEntry;

  /// Manual pairing fallback page AppBar title.
  ///
  /// In en, this message translates to:
  /// **'Manual setup'**
  String get pairingManualTitle;

  /// Manual pairing fallback scaffold placeholder body (form lands in T-32).
  ///
  /// In en, this message translates to:
  /// **'Enter the hub address and a one-time code to pair'**
  String get pairingManualBody;

  /// Revoked-device page AppBar title.
  ///
  /// In en, this message translates to:
  /// **'Device removed'**
  String get revokedTitle;

  /// Revoked-device explanation shown before routing back to pairing.
  ///
  /// In en, this message translates to:
  /// **'This device was removed from the hub. Pair again to continue.'**
  String get revokedBody;

  /// Button on the revoked page that restarts the pairing flow.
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
