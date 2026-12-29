// ignore: unused_import
import 'package:intl/intl.dart' as intl;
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
  String get assistantEmptyBody =>
      'Nothing synced yet — pair a hub to get started';

  @override
  String get assistantSettingsTooltip => 'Settings';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsHubSection => 'Hub';

  @override
  String get settingsHostLabel => 'Hub address';

  @override
  String get settingsHostHint =>
      'Paste a URL to auto-extract host:port — Enter saves';

  @override
  String get settingsHostError =>
      'Enter a valid host:port such as 192.168.1.10:8443';

  @override
  String get settingsTestConnection => 'Test connection';

  @override
  String get settingsTesting => 'Testing…';

  @override
  String settingsTestSuccess(int ms) {
    return 'Connected · ${ms}ms latency';
  }

  @override
  String settingsTestFail(String reason) {
    return 'Cannot connect: $reason';
  }

  @override
  String get settingsTestFailTimeout => 'Cannot connect: timed out';

  @override
  String get settingsTestFailRefused =>
      'Cannot connect: connection refused (hub not listening)';

  @override
  String get settingsTestFailUnreachable =>
      'Cannot connect: network unreachable';

  @override
  String get settingsTestFailInvalid => 'Cannot connect: invalid address';

  @override
  String get settingsFingerprintSection => 'Fingerprint & trust';

  @override
  String get settingsFingerprintLabel => 'Trusted fingerprint (first 8 bytes)';

  @override
  String get settingsFingerprintNone => 'Not paired yet';

  @override
  String get settingsStartPairing => 'Start pairing';

  @override
  String get settingsRePair => 'Re-pair';

  @override
  String get settingsRePairConfirmTitle => 'Re-pair with the hub?';

  @override
  String get settingsRePairConfirmBody =>
      'This clears the current trust and starts a new pairing flow. Use it after a fingerprint change, a damaged key, or when switching hubs.';

  @override
  String get settingsRePairConfirmButton => 'Clear trust & re-pair';

  @override
  String get settingsCancel => 'Cancel';

  @override
  String get settingsCopyFingerprint => 'Copy';

  @override
  String get settingsFingerprintCopied => 'Fingerprint copied';

  @override
  String get settingsNotificationsSection => 'Notifications';

  @override
  String get settingsNotificationsLabel => 'Notification permission';

  @override
  String get settingsNotificationsEnabled => 'Enabled';

  @override
  String get settingsNotificationsDisabled => 'Off';

  @override
  String get settingsNotificationsEnableAction => 'Turn on';

  @override
  String get settingsAppearanceSection => 'Appearance';

  @override
  String get settingsThemeLabel => 'Theme';

  @override
  String get settingsThemeSystem => 'Follow system';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsLanguageSection => 'Language';

  @override
  String get settingsLanguageLabel => 'Display language';

  @override
  String get settingsLanguageSystem => 'Follow system';

  @override
  String get settingsLanguageChinese => '简体中文';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsAboutSection => 'About';

  @override
  String settingsAboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String get settingsAboutHubTitle => 'Hub version';

  @override
  String get settingsFingerprintWarning =>
      'The hub fingerprint changed — possibly a migration or an interception. The connection was refused.';

  @override
  String get pairingTitle => 'Scan to pair';

  @override
  String get pairingStepScan => 'Scan';

  @override
  String get pairingStepFingerprint => 'Fingerprint';

  @override
  String get pairingStepHandshake => 'Handshake';

  @override
  String get pairingStepAddress => 'Address';

  @override
  String get pairingStepCode => 'Code';

  @override
  String get pairingScanHint =>
      'Align the hub dashboard QR code inside the frame';

  @override
  String get pairingTorchTooltip => 'Torch';

  @override
  String get pairingCloseTooltip => 'Close';

  @override
  String get pairingManualEntry => 'Enter address manually';

  @override
  String get pairingInvalidQr => 'Not a QCopy pairing QR code';

  @override
  String get pairingCameraDeniedTitle => 'Camera permission needed to scan';

  @override
  String get pairingCameraDeniedBody =>
      'Enable the camera in system settings, or connect by entering the address manually';

  @override
  String get pairingCameraDeniedAction => 'Enter address manually';

  @override
  String get pairingFingerprintTitle => 'Confirm hub fingerprint';

  @override
  String get pairingFingerprintOob => 'Secure channel from the QR code (OOB):';

  @override
  String get pairingFingerprintAddressLabel => 'Hub address';

  @override
  String get pairingFingerprintLabel => 'Fingerprint (first 8 bytes):';

  @override
  String get pairingFingerprintHint =>
      'Compare with the first 8 fingerprint bytes shown in the hub dashboard device list';

  @override
  String get pairingFingerprintConfirm => 'Confirm and start pairing';

  @override
  String get pairingFingerprintMismatchLink => 'Fingerprint mismatch?';

  @override
  String get pairingFingerprintCopied => 'Copied';

  @override
  String get pairingMismatchDialogTitle => 'Fingerprint mismatch?';

  @override
  String get pairingMismatchDialogBody =>
      'The connection may be tampered with. Pairing will stop and a security event will be recorded.';

  @override
  String get pairingMismatchDialogStop => 'Stop pairing';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get pairingHandshakeTitle => 'Handshaking with the hub…';

  @override
  String get pairingHandshakeBody =>
      'SPAKE2 verification · the pairing code was provided automatically by the QR code';

  @override
  String get pairingHandshakeHint =>
      'Usually 2–3 seconds; please stay on this page';

  @override
  String get pairingSuccessTitle => 'Paired successfully';

  @override
  String get pairingSuccessDeviceIdLabel => 'Device ID';

  @override
  String get pairingSuccessBody =>
      'Fingerprint saved; later connections verify it automatically';

  @override
  String get pairingSuccessDone => 'Done, start using';

  @override
  String get pairingFailureTitle => 'Pairing failed';

  @override
  String get pairingFailureReasonLabel => 'Reason';

  @override
  String get pairingFailureAdviceLabel => 'Suggestion';

  @override
  String get pairingFailSpake2Reason => 'Pairing code verification failed';

  @override
  String get pairingFailSpake2Advice =>
      'The QR code may have been refreshed — regenerate it on the dashboard';

  @override
  String get pairingFailSigReason => 'Signature verification failed';

  @override
  String get pairingFailSigAdvice =>
      'The connection may be tampered with — check the network environment';

  @override
  String get pairingFailUsedReason => 'Invitation already used';

  @override
  String get pairingFailUsedAdvice =>
      'Each invitation pairs exactly one device — regenerate it on the dashboard';

  @override
  String get pairingFailExpiredReason => 'Invitation expired';

  @override
  String get pairingFailExpiredAdvice =>
      'The QR code validity has passed — regenerate it on the dashboard';

  @override
  String get pairingFailBlockedReason => 'Too many attempts — rate limited';

  @override
  String pairingBlockedCountdown(int minutes) {
    return 'Unblocked in $minutes min';
  }

  @override
  String get pairingFailNetworkReason => 'Network error or timeout';

  @override
  String get pairingFailNetworkAdvice => 'Check Wi-Fi and the hub address';

  @override
  String get pairingFailMismatchReason => 'Fingerprint mismatch';

  @override
  String get pairingFailMismatchAdvice =>
      'Please verify the fingerprint on the dashboard and scan again';

  @override
  String get pairingRetryScan => 'Scan again';

  @override
  String get pairingUseManual => 'Use manual entry';

  @override
  String get pairingRetry => 'Retry';

  @override
  String get pairingBackBlockedToast => 'Pairing must be completed before use';

  @override
  String get pairingExitDialogTitle =>
      'Interrupting the handshake restarts pairing';

  @override
  String get pairingExitDialogBody =>
      'Leaving now interrupts the handshake and nothing typed will be submitted. Exit anyway?';

  @override
  String get pairingExitDialogExit => 'Exit';

  @override
  String get pairingManualTitle => 'Manual entry';

  @override
  String get pairingManualHostLabel => 'Hub address';

  @override
  String get pairingManualHostInvalid =>
      'Enter a valid host:port, e.g. 192.168.1.10:8443';

  @override
  String get pairingManualTotpLabel =>
      '6-digit pairing code from the dashboard (rotates every 30s):';

  @override
  String pairingManualCountdown(int seconds) {
    return 'Code refreshes in ${seconds}s';
  }

  @override
  String get pairingManualExpiredToast =>
      'The pairing code has refreshed — please re-enter it';

  @override
  String get pairingManualSubmit => 'Start pairing';

  @override
  String get pairingManualPasteTooltip => 'Paste pairing code';

  @override
  String get pairingManualDiscoveredTitle => 'Hubs found on this network';

  @override
  String get pairingManualDiscoveredSearching =>
      'Searching this network for hubs…';

  @override
  String get revokedTitle => 'Device removed';

  @override
  String get revokedBody =>
      'The hub refused this device: it was blacklisted or removed. If the administrator has taken it off the blacklist, retry the connection; otherwise pair again.';

  @override
  String get revokedHint =>
      'If this comes from switching devices or reinstalling, blacklist or delete the old device on the dashboard before pairing the new one.';

  @override
  String get revokedRetry => 'Retry connection';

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
  String get imageViewerClose => 'Close';

  @override
  String get imageViewerPrevious => 'Previous picture';

  @override
  String get imageViewerNext => 'Next picture';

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

  @override
  String stripOnline(String peer) {
    return 'Connected · $peer';
  }

  @override
  String stripReconnecting(int attempt, int seconds) {
    return 'Reconnecting… attempt $attempt · retry in ${seconds}s';
  }

  @override
  String get stripOffline => 'Offline · changes will sync when back';

  @override
  String get stripTooltip => 'Connection details';

  @override
  String get drawerTitle => 'Connection details';

  @override
  String get drawerHubAddress => 'Hub address';

  @override
  String get drawerDeviceId => 'This device ID';

  @override
  String drawerOfflineQueue(int count) {
    return '$count items queued';
  }

  @override
  String get drawerRetry => 'Retry now';

  @override
  String get drawerRepair => 'Re-pair';

  @override
  String get drawerClose => 'Close';

  @override
  String get searchHint => 'Search clipboard…';

  @override
  String get searchClear => 'Clear search';

  @override
  String searchResultCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count results',
      one: '$count result',
    );
    return '$_temp0';
  }

  @override
  String get searchGroupRecent => 'Recent';

  @override
  String get filterAll => 'All';

  @override
  String get filterText => 'Text';

  @override
  String get filterImage => 'Images';

  @override
  String get filterFile => 'Files';

  @override
  String sectionPinned(int count) {
    return 'Favorites ($count)';
  }

  @override
  String get sectionRecent => 'Recent';

  @override
  String get sectionSending => 'Sending';

  @override
  String get itemImageLabel => 'Image';

  @override
  String get itemFileDownload => 'Download';

  @override
  String get itemFileQueued => 'Queued';

  @override
  String itemFileDownloading(int percent) {
    return 'Downloading $percent%';
  }

  @override
  String get itemFileDone => 'Downloaded';

  @override
  String get itemFileFailed => 'Download failed';

  @override
  String get itemFileRetry => 'Retry download';

  @override
  String get itemFileCancel => 'Cancel download';

  @override
  String get itemFileCorruptedNotice =>
      'The file was corrupted and has been removed';

  @override
  String get itemFileFailedNotFound => 'The file no longer exists on the hub';

  @override
  String get itemFileFailedQuota => 'Hub storage quota exceeded';

  @override
  String get itemPinAction => 'Favorite';

  @override
  String get itemUnpinAction => 'Unfavorite';

  @override
  String get itemCopyAction => 'Copy to clipboard';

  @override
  String get itemDeleteAction => 'Delete';

  @override
  String get itemShareAction => 'Share nearby';

  @override
  String get menuCancel => 'Cancel';

  @override
  String get clipTextViewerTitle => 'Full text';

  @override
  String get copiedSnackbar => 'Copied';

  @override
  String get openFailedSnackbar =>
      'Couldn\'t open this file — the download may not be finished yet';

  @override
  String get shareFailedSnackbar =>
      'Couldn\'t open the system share sheet — the file is still in this device\'s cache';

  @override
  String get shareNotLocalSnackbar =>
      'Couldn\'t bring this file down to the device — check the hub connection, then share again';

  @override
  String get copyImageFailedSnackbar =>
      'Couldn\'t copy — this device can\'t write images to the clipboard';

  @override
  String fileSavedTo(Object name) {
    return 'Saved to \"$name\"';
  }

  @override
  String get fileSaveFailedSnackbar =>
      'Save failed — the file stays cached for a retry';

  @override
  String get syncedSnackbar => 'Synced';

  @override
  String get deletedSnackbar => 'Deleted';

  @override
  String get undoAction => 'Undo';

  @override
  String get sendQueuedSnackbar => 'Queued — will send when back online';

  @override
  String get sendRetryAction => 'Retry';

  @override
  String get emptyTitle => 'No clipboard history yet';

  @override
  String get emptyBody =>
      'Copy on another device, or send your first item below';

  @override
  String get noResultsTitle => 'No matches found';

  @override
  String get noResultsClear => 'Clear filters';

  @override
  String get emptyPinnedTitle => 'No favorites yet';

  @override
  String get emptyPinnedBody =>
      'Long-press or right-click any item to favorite it';

  @override
  String get emptyFilterText => 'No text items';

  @override
  String get emptyFilterImage => 'No image items';

  @override
  String get emptyFilterFile => 'No file items';

  @override
  String get errorTitle => 'Failed to read local data';

  @override
  String get errorRetry => 'Retry loading';

  @override
  String get unpairedMessage =>
      'Not paired with the hub yet — clipboard sync is off on this device';

  @override
  String get unpairedAction => 'Pair now';

  @override
  String get inputHint => 'Type to send…';

  @override
  String get inputSend => 'Send';

  @override
  String get inputSendQueued => 'Add to queue';

  @override
  String get assistantSearchTooltip => 'Search history';

  @override
  String get assistantFilterTooltip => 'Filter';

  @override
  String get assistantClipboardDraftHint =>
      'Clipboard text filled below — it sends only when you tap send';

  @override
  String get inputAttachMenuTooltip => 'More ways to send';

  @override
  String get sheetSendFile => 'Send files';

  @override
  String get sheetSendImage => 'Send images';

  @override
  String get inputRemoveAttachment => 'Remove attachment';

  @override
  String bubbleA11yOtherText(String device) {
    return 'Text from $device, tap to copy';
  }

  @override
  String bubbleA11yOtherImage(String device) {
    return 'Image from $device';
  }

  @override
  String bubbleA11yOtherFile(String device) {
    return 'File from $device';
  }

  @override
  String get bubbleA11yMineText => 'Text you sent, tap to copy';

  @override
  String get bubbleA11yMineImage => 'Image you sent';

  @override
  String get bubbleA11yMineFile => 'File you sent';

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
  String get trayTooltipOffline =>
      'QCopy — Disconnected · offline changes will sync after reconnect';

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
  String get trayMenuAssistant => 'Assistant';

  @override
  String get trayMenuFiles => 'Files';

  @override
  String get trayMenuRepairPairing => 'Repair pairing…';

  @override
  String get trayMenuQuit => 'Quit QCopy';

  @override
  String get trayKickedToast => 'This device was blacklisted or removed';

  @override
  String get panelAutoFillNeedPermissionTitle =>
      'Auto-fill needs Accessibility access';

  @override
  String get panelAutoFillNeedPermissionBody =>
      'macOS requires Accessibility access to paste the picked content into other apps. Open System Settings, enable QCopy in the list, then try again.';

  @override
  String get panelAutoFillOpenSettings => 'Open Settings';

  @override
  String get panelAutoFillLater => 'Later';

  @override
  String get panelAutoFillUnsupportedToast =>
      'This system can\'t auto-fill pictures — copied to the clipboard instead';

  @override
  String get historySearchHint => 'Search clipboard…';

  @override
  String get historyEmptyTitle => 'No clipboard history yet';

  @override
  String get historyEmptyDesc => 'Copied content will appear here';

  @override
  String historyNoResults(String query) {
    return 'No results for \"$query\"';
  }

  @override
  String get historyClearSearch => 'Clear search';

  @override
  String get historyCopiedToast => 'Copied';

  @override
  String get historyDeletedToast => 'Deleted';

  @override
  String get historyUndo => 'Undo';

  @override
  String get historyOfflineBar => 'Offline · showing local cache only';

  @override
  String get historyRetryButton => 'Retry';

  @override
  String get historyLoadError => 'Failed to load local data';

  @override
  String get historyPinTooltip => 'Favorite';

  @override
  String get historyUnpinTooltip => 'Unfavorite';

  @override
  String get historyDeleteTooltip => 'Delete';

  @override
  String get historyDownloadTooltip => 'Download';

  @override
  String historyImageLabel(int width, int height) {
    return 'Image ${width}x$height';
  }

  @override
  String get historyImageGeneric => 'Image';

  @override
  String get historyFileNotDownloaded => 'Not downloaded';

  @override
  String get historySyncing => 'Syncing…';

  @override
  String get settingsGeneralSection => 'General';

  @override
  String get settingsAutostart => 'Launch QCopy at login';

  @override
  String get settingsAutostartHint =>
      'Keeps QCopy in the tray after you sign in, so nothing has to be started by hand.';

  @override
  String get settingsWindowSection => 'Window';

  @override
  String get settingsMinimizeToTray => 'Minimize to tray on close';

  @override
  String get settingsMinimizeToTrayHintOn =>
      '✕ hides to the tray; restore it from the tray icon';

  @override
  String get settingsMinimizeToTrayHintOff => '✕ quits the app';

  @override
  String get settingsShortcutSection => 'Shortcuts';

  @override
  String get settingsPopupHotkey => 'Show the history strip';

  @override
  String get settingsPopupHotkeyHint => 'Global — works from any application';

  @override
  String get settingsSearchHotkey => 'Search clips';

  @override
  String get settingsSearchHotkeyHint =>
      'In-app — works only while this app is focused';

  @override
  String get settingsHotkeyReserved =>
      'This combination is taken by the other shortcut — pick a different one';

  @override
  String get settingsHotkeyRecordTitle => 'Change shortcut';

  @override
  String get settingsHotkeyRecordBody =>
      'Press a new combination: at least one of ⌘/Ctrl/Alt plus a letter, digit, `,` `.` or Space. Esc cancels, ⌫ clears.';

  @override
  String get settingsHotkeyRecordWaiting => 'Waiting for keys…';

  @override
  String get settingsHotkeyInvalid =>
      'Needs at least one ⌘/Ctrl/Alt modifier and a key that is a letter, digit, comma, period or space';

  @override
  String get settingsHotkeyConflict =>
      'Registration failed — another app may own this combination; the previous shortcut is kept';

  @override
  String get settingsHotkeyReset => 'Reset to default';

  @override
  String get settingsHotkeyApply => 'Apply';

  @override
  String settingsStatusOnlineDevice(String device) {
    return 'Connected · $device';
  }

  @override
  String get pairingGuideTotpFieldLabel => 'Dynamic code';

  @override
  String get pairingGuideTotpFieldHint =>
      '6-digit code from the dashboard; required for invites.';

  @override
  String get pairingGuideTotpFieldError => 'Enter the 6-digit code';

  @override
  String get pairingGuideTitle => 'Pairing Guide';

  @override
  String get pairingGuideStepDiscovery => 'Discover';

  @override
  String get pairingGuideStepAddress => 'Address';

  @override
  String get pairingGuideStepFingerprint => 'Fingerprint';

  @override
  String get pairingGuideStepHandshake => 'Handshake';

  @override
  String get pairingGuideSearching => 'Searching local network…';

  @override
  String get pairingGuideNoHubFound => 'No QCopy hub found on this network';

  @override
  String get pairingGuideManualInput => 'Enter address manually';

  @override
  String get pairingGuideManualInputHint =>
      'If discovery fails, enter the hub address on the same local network manually.';

  @override
  String get pairingGuideSelectHub => 'Select a QCopy hub';

  @override
  String get pairingGuideEnterAddress => 'Enter hub address and pairing code';

  @override
  String get pairingGuideHostHint => '192.168.1.10:9443';

  @override
  String get pairingGuidePairingCodeLabel => 'Pairing code';

  @override
  String get pairingGuidePairingCodeHint =>
      '8-char one-time code from the hub log';

  @override
  String get pairingGuideEnsureInvite =>
      'The pairing code is generated when the hub starts — check the hub log. Valid for 5 minutes.';

  @override
  String get pairingGuideHostError =>
      'Please enter a valid address, e.g. 192.168.1.10:9443';

  @override
  String get pairingGuidePairingCodeError =>
      'Please enter the 8-char pairing code (digits and uppercase letters, no I/L/O/U).';

  @override
  String get pairingGuideNext => 'Next';

  @override
  String get pairingGuideBack => 'Back';

  @override
  String pairingGuideHelloError(String reason) {
    return 'Cannot connect to hub: $reason';
  }

  @override
  String get pairingGuideVerifyFingerprint => 'Verify the fingerprint';

  @override
  String get pairingGuideServerFingerprint => 'Hub fingerprint (first 8 bytes)';

  @override
  String get pairingGuideFingerprintInstruction =>
      'Go to the dashboard Device Management and check if the first 8 bytes match.';

  @override
  String get pairingGuideFingerprintMatch => 'They match';

  @override
  String get pairingGuideFingerprintMismatch =>
      'They don\'t match (will abort)';

  @override
  String get pairingGuideConfirmContinue => 'Confirmed, continue';

  @override
  String get pairingGuideFingerprintMismatchTitle => 'Fingerprint mismatch';

  @override
  String get pairingGuideFingerprintMismatchBody =>
      'Possible man-in-the-middle attack. Pairing has been aborted for your safety.';

  @override
  String get pairingGuideHandshaking => 'Handshaking with hub…';

  @override
  String get pairingGuideSpake2Status =>
      'Verifying device signature and session keys';

  @override
  String get pairingGuideDoNotClose =>
      'This usually takes 2-3 seconds. Please don\'t close the window.';

  @override
  String get pairingGuideSuccess => 'Pairing successful!';

  @override
  String pairingGuideDeviceLabel(String name) {
    return 'Device: $name';
  }

  @override
  String pairingGuideDeviceIdLabel(String id) {
    return 'Device ID: $id';
  }

  @override
  String get pairingGuideFingerprintSaved =>
      'Fingerprint saved. Future connections will verify automatically.';

  @override
  String get pairingGuideDone => 'Done, start using';

  @override
  String get pairingGuideFailed => 'Pairing failed';

  @override
  String get pairingGuideFailSpake2 =>
      'Pairing code mismatch or payload tampered. Check the code and try again.';

  @override
  String get pairingGuideFailSig => 'Signature verification error.';

  @override
  String get pairingGuideFailUsed =>
      'Pairing code already used or expired. Generate a fresh one (hub log) and retry.';

  @override
  String pairingGuideFailBlocked(int minutes) {
    return 'Rate limited. Unblocks in $minutes min.';
  }

  @override
  String get pairingGuideFailNetwork =>
      'Network error. Please check your connection and retry.';

  @override
  String pairingGuideFailUnknown(String reason) {
    return 'Unknown error: $reason';
  }

  @override
  String get pairingGuideFailRevoked =>
      'The hub registered the pairing, but this device has been removed on the hub; the same identity cannot re-pair. Resetting this device\'s identity will pair it as a new device.';

  @override
  String get pairingGuideResetIdentity => 'Reset identity and re-pair';

  @override
  String get pairingGuideRetryInput => 'Back to input';

  @override
  String get pairingGuideRediscover => 'Rediscover';

  @override
  String get pairingGuideClose => 'Close';

  @override
  String get fileListTitle => 'Files';

  @override
  String fileListDownloadingTitle(int count) {
    return 'Files · Downloading $count';
  }

  @override
  String get fileListSearchHint => 'Search files…';

  @override
  String get fileListFilterAll => 'All';

  @override
  String get fileListFilterDocument => 'Documents';

  @override
  String get fileListFilterImage => 'Images';

  @override
  String get fileListFilterArchive => 'Archives';

  @override
  String get fileListFilterOther => 'Other';

  @override
  String fileListPinnedSection(int count) {
    return 'Favorites ($count)';
  }

  @override
  String get fileListRecentSection => 'Recent';

  @override
  String get fileListEmptyTitle => 'No files yet';

  @override
  String get fileListEmptyBody =>
      'Files sent from other devices will appear here';

  @override
  String get fileListNoResults => 'No matching files';

  @override
  String get fileListClearFilters => 'Clear filters';

  @override
  String get fileListStatusNotDownloaded => 'Not downloaded';

  @override
  String fileListStatusDownloading(int percent) {
    return 'Downloading $percent%';
  }

  @override
  String get fileListStatusQueued => 'Queued';

  @override
  String get fileListStatusDownloaded => 'Downloaded';

  @override
  String get fileListStatusFailed => 'Download failed';

  @override
  String get fileListButtonDownload => 'Download';

  @override
  String get fileListButtonClose => 'Close';

  @override
  String get fileListButtonCancel => 'Cancel';

  @override
  String get fileListButtonOpen => 'Open';

  @override
  String get fileListButtonRetry => 'Retry';

  @override
  String get fileListButtonPin => 'Favorite';

  @override
  String get fileListButtonUnpin => 'Unfavorite';

  @override
  String get fileListButtonDelete => 'Delete';

  @override
  String get fileListErrorNotFound => 'File no longer exists on hub';

  @override
  String get fileListErrorQuota => 'Storage quota exceeded';

  @override
  String get fileListErrorIntegrity => 'File corrupted, automatically cleaned';

  @override
  String get fileListErrorNetwork => 'Network interrupted, tap retry';

  @override
  String get fileListErrorTimeout => 'Download timed out, tap retry';

  @override
  String get fileListLoadError => 'Failed to load file data';

  @override
  String get fileListRetryLoad => 'Retry loading';

  @override
  String get fileListDeletedToast => 'Deleted';

  @override
  String get fileListUndo => 'Undo';

  @override
  String get fileListOfflineBar =>
      'Offline · downloaded files can be opened; new downloads resume when reconnected';

  @override
  String get fileListTimeJustNow => 'just now';

  @override
  String fileListTimeMinutesAgo(int count) {
    return '$count min ago';
  }

  @override
  String fileListTimeHoursAgo(int count) {
    return '$count hr ago';
  }

  @override
  String fileListTimeDaysAgo(int count) {
    return '$count d ago';
  }

  @override
  String get fileListButtonSaveAs => 'Save as…';

  @override
  String get fileListMoreActions => 'More actions';

  @override
  String fileListFromDevice(String device) {
    return 'from $device';
  }

  @override
  String fileListDownloadingCount(int count) {
    return 'Downloading $count';
  }

  @override
  String fileListQueuedCount(int count) {
    return 'Queued $count';
  }

  @override
  String get pairingGuideRefresh => 'Search again';

  @override
  String get a11yItemPinnedState => 'Favorited';

  @override
  String get fileListStatusFailedRetryable =>
      'Download failed, retry available';

  @override
  String pairingGuideStepAnnouncement(int current, int total, String name) {
    return 'Step $current of $total: $name';
  }

  @override
  String get pairingGuideLeadDiscovery =>
      'Pick the hub QCopy found nearby, or enter its address yourself.';

  @override
  String get pairingGuideLeadAddress =>
      'Type the hub address and the pairing code shown on its dashboard.';

  @override
  String get pairingGuideLeadFingerprint =>
      'Compare this value with the dashboard before continuing.';

  @override
  String get pairingGuideLeadCode =>
      'Enter the 6-digit code the dashboard shows right now.';

  @override
  String pairingGuideHubCountFound(int count) {
    return '$count hub(s) found';
  }

  @override
  String get pairingGuideHubFromLan => 'Discovered locally';

  @override
  String get pairingGuideEmptyCheckHub => 'QCopy is running on the hub machine';

  @override
  String get pairingGuideEmptyCheckNetwork =>
      'Both machines are on the same LAN or Wi-Fi';

  @override
  String get pairingGuideEmptyCheckFirewall =>
      'The firewall allows mDNS (UDP 5353)';

  @override
  String get pairingGuideEmptyActions =>
      'Still nothing? Connect by address instead.';

  @override
  String get pairingGuideLanAccessTitle =>
      'QCopy cannot reach your local network';

  @override
  String get pairingGuideLanAccessBody =>
      'Android blocks the mDNS traffic that hub discovery relies on until local network access is allowed.';

  @override
  String get pairingGuideLanAccessAction => 'Allow local network access';

  @override
  String get pairingGuideLanAccessSettingsHint =>
      'The prompt will not appear again — grant it under System settings > Apps > QCopy > Permissions.';

  @override
  String get pairingGuideScanQr => 'Scan QR code';

  @override
  String get qrScanTitle => 'Scan the pairing QR code';

  @override
  String get qrScanHint =>
      'Point the camera at the pairing QR code on the hub dashboard.';

  @override
  String get qrScanCameraDenied => 'Camera permission not granted';

  @override
  String get qrScanCameraDeniedHint =>
      'Enable the camera under System settings > Apps > QCopy > Permissions, then try again.';

  @override
  String get qrScanRetry => 'Try again';

  @override
  String get qrScanUseManual => 'Enter manually instead';

  @override
  String get qrScanInvalidHint =>
      'That was not a QCopy pairing QR — aim at the code on the hub dashboard.';

  @override
  String get pairingGuideFingerprintQrMismatch =>
      'Does not match the QR reference code — verify the hub before confirming.';

  @override
  String get pairingGuideCopyAddress => 'Copy address';

  @override
  String get pairingGuideCopyFingerprint => 'Copy fingerprint';

  @override
  String get pairingGuideCopiedToast => 'Copied to clipboard';

  @override
  String get pairingGuidePaste => 'Paste';

  @override
  String get pairingGuideHubAddressLabel => 'Hub address';

  @override
  String get pairingGuideHubAddressHelper => 'IP or hostname plus port';

  @override
  String get pairingGuidePairingIdHelper => 'From the pairing invite dialog';

  @override
  String get pairingGuideFingerprintLabel => 'Fingerprint';

  @override
  String get pairingGuideInviteDetail =>
      'Dashboard → Device management → Pair a new device. Invites expire quickly.';

  @override
  String get pairingGuideFingerprintWhy =>
      'The fingerprint is only visible on your two devices, so a match proves you are talking to your own hub.';

  @override
  String get pairingGuidePairedHubTitle => 'Paired hub';

  @override
  String get pairingGuideDeviceIdFieldLabel => 'Device ID';

  @override
  String get pairingGuideErrorCodeLabel => 'Error code';

  @override
  String get settingsStatusSection => 'Connection';

  @override
  String get settingsStatusUnknown => 'Status unavailable';

  @override
  String get settingsStatusNeedsPairing => 'This device must be paired again';

  @override
  String get settingsStatusRetry => 'Retry now';

  @override
  String get settingsDeviceIdLabel => 'Device ID';

  @override
  String get settingsQueuedLabel => 'Queued offline changes';

  @override
  String get settingsInstantApply =>
      'Changes apply as you edit; there is no save button.';

  @override
  String get settingsSectionConnection => 'Connection';

  @override
  String get settingsConnectionSubtitle => 'Status · Hub · Trust';

  @override
  String get settingsSectionPreferences => 'Preferences';

  @override
  String get settingsPreferencesSubtitle =>
      'Notifications · Appearance · Language';

  @override
  String get settingsSectionDesktop => 'Desktop';

  @override
  String get settingsDesktopSubtitle => 'Desktop only';

  @override
  String get settingsSectionAbout => 'About';

  @override
  String get settingsBandOnline => 'Connected';

  @override
  String get settingsBandReconnecting => 'Reconnecting';

  @override
  String get settingsBandOffline => 'Not connected';

  @override
  String get settingsBandNeedsPairing => 'This device needs re-pairing';

  @override
  String get settingsFingerprintHint =>
      'Compare this with the dashboard fingerprint. A mismatch means the connection was not to your own hub.';

  @override
  String get settingsNotificationsHint =>
      'Needed for clipboard and file updates pushed by the hub.';

  @override
  String get settingsStartupSection => 'Startup';

  @override
  String settingsLastProbe(String result) {
    return 'Last probe: $result';
  }

  @override
  String get shellTabChat => 'Chat';

  @override
  String get shellTabFiles => 'Files';

  @override
  String get shellTabFavorites => 'Favorites';

  @override
  String get shellTabSettings => 'Settings';

  @override
  String get shellTabQueue => 'Queue';

  @override
  String queueBadgeActive(int n) {
    return '$n active';
  }

  @override
  String get queueEmptyTitle => 'Queue is all caught up';

  @override
  String get shellSearchPlaceholder => 'Search clips…';

  @override
  String syncStatusLine(int online, int offline) {
    return 'Sync on · $online online, $offline offline';
  }

  @override
  String get shellPairingHub => 'Hub';

  @override
  String get shellPairingVerified => 'Verified';

  @override
  String get shellPairingUnverified => 'Not verified';

  @override
  String get shellPairingFingerprintLabel => 'Fingerprint';

  @override
  String get shellPairingVersionLabel => 'Version';

  @override
  String get shellPairingTerminalsLabel => 'Terminals';

  @override
  String shellPairingTerminalCount(String count) {
    return '$count';
  }

  @override
  String get uploadBarHint => 'Type or paste — Enter uploads to the hub';

  @override
  String get uploadBarAction => 'Upload';

  @override
  String get uploadBarFile => 'Files';

  @override
  String get panelTabFavorite => 'Favorites';

  @override
  String get panelTabNewSnippet => 'New snippet';

  @override
  String get panelSnippetEmptyTitle => 'No snippets yet';

  @override
  String get panelHintMove => 'Select';

  @override
  String get panelPasteHint => 'Paste to the front app';

  @override
  String get panelForwardHint => 'Forward to other terminals';

  @override
  String get panelTerminalAll => 'All terminals';

  @override
  String get contextMenuShortcutOpen => 'Enter';

  @override
  String get contextMenuShortcutDownload => 'Ctrl+D';

  @override
  String get contextMenuShortcutPin => 'Ctrl+P';

  @override
  String get contextMenuShortcutDelete => 'Ctrl+Del';

  @override
  String get contextMenuSaveImage => 'Save image';

  @override
  String get contextMenuCopyImage => 'Copy image';

  @override
  String get fileColumnName => 'Name';

  @override
  String get fileColumnType => 'Type';

  @override
  String get fileColumnSize => 'Size';

  @override
  String get fileColumnSource => 'Source';

  @override
  String get fileColumnTime => 'Time';

  @override
  String get filePreviewSource => 'Source';

  @override
  String get filePreviewTime => 'Time';

  @override
  String get filePreviewType => 'Type';

  @override
  String get filePreviewSize => 'Size';

  @override
  String get filePreviewPath => 'Path';

  @override
  String get filePreviewHashLabel => 'Hash';

  @override
  String get filePreviewHashVerified => 'Matches the hub';

  @override
  String get filePreviewRetention => 'Retention';

  @override
  String get sensitiveMarker => 'Sensitive · not uploaded';

  @override
  String get fileNavAll => 'All content';

  @override
  String get fileNavImage => 'Images';

  @override
  String get fileNavText => 'Text';

  @override
  String get fileNavFile => 'Files';

  @override
  String get fileNavFavorite => 'Favorites';

  @override
  String get fileNavDeviceUnpaired => 'Unpaired';

  @override
  String fileNavSyncOnline(int count) {
    return 'Sync on · $count online';
  }

  @override
  String get fileSortTooltip => 'Sort';

  @override
  String get fileSortNewest => 'Newest';

  @override
  String get fileSortOldest => 'Oldest';

  @override
  String get fileSortSize => 'Largest';

  @override
  String get fileViewList => 'List view';

  @override
  String get fileViewGrid => 'Grid view';

  @override
  String fileStatusBarTotal(int count) {
    return '$count items';
  }

  @override
  String fileStatusBarSelected(int count, String size) {
    return '$count selected ($size)';
  }

  @override
  String get fileStatusBarHint =>
      '↑↓←→ move · Enter copies · double-click opens';

  @override
  String get filePreviewDimensions => 'Dimensions';

  @override
  String filePreviewDimensionsValue(int width, int height) {
    return '$width × $height';
  }

  @override
  String get filePreviewSyncStatus => 'Sync';

  @override
  String get filePreviewCopy => 'Copy';

  @override
  String get filePreviewEmptyTitle => 'Nothing selected';

  @override
  String get filePreviewEmptyBody =>
      'Select an item to see its preview and details here';

  @override
  String get fileListCopyUnavailable =>
      'Not on this device yet — download it first';

  @override
  String get onboardingSkip => 'Skip';

  @override
  String get onboardingS1Title => 'Copy here,\npaste on another device';

  @override
  String get onboardingS1Body =>
      'Text, images and files bridge in real time between devices on the same LAN. Clipboard history stays on your own hub.';

  @override
  String get onboardingS2Title => 'The relay is\nyour own NAS';

  @override
  String get onboardingS2Body =>
      'The hub runs on your fnOS NAS and only speaks on the LAN. No third-party upload, no cross-network — the XChaCha20-encrypted session lives only between your devices and the hub.';

  @override
  String get onboardingS3Title => 'Connect your hub in three steps';

  @override
  String get onboardingS3Body =>
      'Can\'t scan? Enter the address by hand: host:9443 + the 8-char pairing code + the 6-digit rotating code. Android needs the \"local network\" permission or discovery finds nothing.';

  @override
  String get onboardingS4Title => 'Ready?';

  @override
  String get onboardingS4Body =>
      'Next is the pairing guide — step one is scanning the QR code on the hub dashboard.';

  @override
  String get onboardingReadyCardTitle => 'Before you start, two things';

  @override
  String get onboardingReadyLan =>
      'This device must be on the same LAN as the hub. Cross-network is not supported — and not needed.';

  @override
  String get onboardingReadyPerm =>
      'Android will ask for the \"nearby devices / local network\" permission; without it you can only enter the address by hand.';

  @override
  String get onboardingCtaScan => 'Scan the hub QR code';

  @override
  String get onboardingCtaStart => 'Open the pairing guide';

  @override
  String get onboardingCtaManual => 'Enter address manually';

  @override
  String get onboardingFootHub =>
      'The hub must be running — App.QCopy.Hub from the fnOS app center';

  @override
  String get onboardingFootDone =>
      'Once paired, the clipboard history and files pages start filling up';

  @override
  String get onboardingSceneDesktop => 'Desktop';

  @override
  String get onboardingSceneThis => 'This device';

  @override
  String get onboardingSceneHubTag => 'Hub on your fnOS NAS · gateway 9443';

  @override
  String get onboardingSyncDone => 'synced 0.2s';

  @override
  String get onboardingStep1 => 'Create the invite on the dashboard';

  @override
  String get onboardingStep2 => 'Point the camera at the QR';

  @override
  String get onboardingStep3 => 'Verify the fingerprint, confirm';

  @override
  String get onboardingFpLabel => 'Hub fingerprint (first 8 bytes)';

  @override
  String get onboardingFpSample => '17E875C9 · sample';

  @override
  String get onboardingSampleClip => 'git push origin HEAD';

  @override
  String get filterFavorite => 'Favorites';

  @override
  String get favoriteLocalOnlyTooltip => 'Local-only favorite (not on the hub)';

  @override
  String get favoriteCapHint => 'At the favorite limit — the rest stays stored';

  @override
  String get settingsWidgetSection => 'Home-screen widget';

  @override
  String get settingsWidgetListTile => 'Recent list';

  @override
  String get settingsWidgetHybridTile => 'Hybrid';

  @override
  String get settingsWidgetManualFallback =>
      'Your launcher doesn\'t support one-tap adding: long-press an empty spot on the home screen and add it from Widgets.';

  @override
  String get queueGroupPending => 'Pending';

  @override
  String get queueGroupActive => 'Transferring';

  @override
  String get queueGroupFailed => 'Failed';

  @override
  String get queueFilterAll => 'All';

  @override
  String get queueActionConfirm => 'Sync now';

  @override
  String get queueActionIgnore => 'Ignore';

  @override
  String get queueActionRetry => 'Retry';

  @override
  String get queueActionRemove => 'Remove';

  @override
  String get queueBatchConfirmAll => 'Confirm all';

  @override
  String get queueBatchIgnoreAll => 'Ignore all';

  @override
  String get queueMissingSource => 'Source file is gone';

  @override
  String get queuePhaseHashing => 'Hashing';

  @override
  String get queuePhaseUploading => 'Uploading';

  @override
  String get queuePhasePushing => 'Pushing';

  @override
  String get queuePhaseQueued => 'Queued';

  @override
  String queueEmptyHint(int mb) {
    return 'Copies over $mb MB wait here until you confirm them';
  }

  @override
  String get settingsSyncLimitSection => 'File sync limit';

  @override
  String get settingsSyncLimitCustom => 'Custom';

  @override
  String get settingsSyncLimitBanner => 'Oversized-capture banner';

  @override
  String settingsSyncLimitRule(int mb) {
    return 'Copies up to $mb MB sync automatically; larger ones wait in the transfer queue for your confirmation; anything over 50 MB is skipped.';
  }

  @override
  String get settingsSyncLimitBannerSubtitle =>
      'Show a banner in the top-right corner when a copy exceeds the sync limit.';

  @override
  String get queueBannerGoToConfirm => 'Review';

  @override
  String get queueBannerLater => 'Later';

  @override
  String queueBannerBody(String name, String size) {
    return '$name exceeds the sync limit ($size)';
  }

  @override
  String get settingsGlassBackgroundLabel => 'Background';

  @override
  String get glassPresetDawn => 'Aurora dawn';

  @override
  String get glassPresetTundra => 'Tundra';

  @override
  String get glassPresetDusk => 'Dusk';

  @override
  String get glassPresetInk => 'Ink';
}
