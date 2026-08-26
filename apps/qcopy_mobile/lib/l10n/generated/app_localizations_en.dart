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
  String get assistantEmptyBody => 'Nothing synced yet — pair a hub to get started';

  @override
  String get assistantSettingsTooltip => 'Settings';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsHubSection => 'Hub';

  @override
  String get settingsHostLabel => 'Hub address';

  @override
  String get settingsHostHint => '192.168.1.10:8443';

  @override
  String get settingsHostError => 'Enter a valid host:port such as 192.168.1.10:8443';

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
  String get settingsTestFailRefused => 'Cannot connect: connection refused (hub not listening)';

  @override
  String get settingsTestFailUnreachable => 'Cannot connect: network unreachable';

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
  String get settingsRePairConfirmBody => 'This clears the current trust and starts a new pairing flow. Use it after a fingerprint change, a damaged key, or when switching hubs.';

  @override
  String get settingsRePairConfirmButton => 'Re-pair';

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
  String get settingsFingerprintWarning => 'The hub fingerprint changed — possibly a migration or an interception. The connection was refused.';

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
  String get pairingScanHint => 'Align the hub dashboard QR code inside the frame';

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
  String get pairingCameraDeniedBody => 'Enable the camera in system settings, or connect by entering the address manually';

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
  String get pairingFingerprintHint => 'Compare with the first 8 fingerprint bytes shown in the hub dashboard device list';

  @override
  String get pairingFingerprintConfirm => 'Confirm and start pairing';

  @override
  String get pairingFingerprintMismatchLink => 'Fingerprint mismatch?';

  @override
  String get pairingFingerprintCopied => 'Copied';

  @override
  String get pairingMismatchDialogTitle => 'Fingerprint mismatch?';

  @override
  String get pairingMismatchDialogBody => 'The connection may be tampered with. Pairing will stop and a security event will be recorded.';

  @override
  String get pairingMismatchDialogStop => 'Stop pairing';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get pairingHandshakeTitle => 'Handshaking with the hub…';

  @override
  String get pairingHandshakeBody => 'SPAKE2 verification · the pairing code was provided automatically by the QR code';

  @override
  String get pairingHandshakeHint => 'Usually 2–3 seconds; please stay on this page';

  @override
  String get pairingSuccessTitle => 'Paired successfully';

  @override
  String get pairingSuccessDeviceIdLabel => 'Device ID';

  @override
  String get pairingSuccessBody => 'Fingerprint saved; later connections verify it automatically';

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
  String get pairingFailSpake2Advice => 'The QR code may have been refreshed — regenerate it on the dashboard';

  @override
  String get pairingFailSigReason => 'Signature verification failed';

  @override
  String get pairingFailSigAdvice => 'The connection may be tampered with — check the network environment';

  @override
  String get pairingFailUsedReason => 'Invitation already used';

  @override
  String get pairingFailUsedAdvice => 'Each invitation pairs exactly one device — regenerate it on the dashboard';

  @override
  String get pairingFailExpiredReason => 'Invitation expired';

  @override
  String get pairingFailExpiredAdvice => 'The QR code validity has passed — regenerate it on the dashboard';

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
  String get pairingFailMismatchAdvice => 'Please verify the fingerprint on the dashboard and scan again';

  @override
  String get pairingRetryScan => 'Scan again';

  @override
  String get pairingUseManual => 'Use manual entry';

  @override
  String get pairingRetry => 'Retry';

  @override
  String get pairingBackBlockedToast => 'Pairing must be completed before use';

  @override
  String get pairingExitDialogTitle => 'Interrupting the handshake restarts pairing';

  @override
  String get pairingExitDialogBody => 'Leaving now interrupts the handshake and nothing typed will be submitted. Exit anyway?';

  @override
  String get pairingExitDialogExit => 'Exit';

  @override
  String get pairingManualTitle => 'Manual entry';

  @override
  String get pairingManualHostLabel => 'Hub address';

  @override
  String get pairingManualHostInvalid => 'Enter a valid host:port, e.g. 192.168.1.10:8443';

  @override
  String get pairingManualTotpLabel => '6-digit pairing code from the dashboard (rotates every 30s):';

  @override
  String pairingManualCountdown(int seconds) {
    return 'Code refreshes in ${seconds}s';
  }

  @override
  String get pairingManualExpiredToast => 'The pairing code has refreshed — please re-enter it';

  @override
  String get pairingManualSubmit => 'Start pairing';

  @override
  String get pairingManualPasteTooltip => 'Paste pairing code';

  @override
  String get pairingManualDiscoveredTitle => 'Hubs found on this network';

  @override
  String get pairingManualDiscoveredSearching => 'Searching this network for hubs…';

  @override
  String get revokedTitle => 'Device removed';

  @override
  String get revokedBody => 'The administrator revoked this device on the hub. To continue using QCopy, pair again.';

  @override
  String get revokedHint => 'If this comes from switching devices or reinstalling, revoke the old device on the dashboard before pairing again.';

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
  String get filterAll => 'All';

  @override
  String filterPinned(int count) {
    return 'Pinned $count';
  }

  @override
  String get filterText => 'Text';

  @override
  String get filterImage => 'Images';

  @override
  String get filterFile => 'Files';

  @override
  String sectionPinned(int count) {
    return 'Pinned ($count)';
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
  String get itemFileCorruptedNotice => 'The file was corrupted and has been removed';

  @override
  String get itemFileFailedNotFound => 'The file no longer exists on the hub';

  @override
  String get itemFileFailedQuota => 'Hub storage quota exceeded';

  @override
  String get itemPinAction => 'Pin';

  @override
  String get itemUnpinAction => 'Unpin';

  @override
  String get itemCopyAction => 'Copy to clipboard';

  @override
  String get itemDeleteAction => 'Delete';

  @override
  String get menuCancel => 'Cancel';

  @override
  String get copiedSnackbar => 'Copied';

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
  String get emptyBody => 'Copy on another device, or send your first item below';

  @override
  String get noResultsTitle => 'No matches found';

  @override
  String get noResultsClear => 'Clear filters';

  @override
  String get emptyPinnedTitle => 'Nothing pinned yet';

  @override
  String get emptyPinnedBody => 'Long-press any item to pin it';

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
  String get inputHint => 'Type to send…';

  @override
  String get inputSend => 'Send';

  @override
  String get inputSendQueued => 'Add to queue';

  @override
  String get inputAttachTooltip => 'Attach files';

  @override
  String offlineQueueBanner(int count) {
    return 'Offline · sends will queue ($count) and go out when back';
  }
}
