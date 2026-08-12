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

  @override
  String get historySearchHint => 'Search clipboard…';

  @override
  String get historyPinnedSection => 'Pinned';

  @override
  String get historyRecentSection => 'Recent';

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
  String get historyPinTooltip => 'Pin';

  @override
  String get historyUnpinTooltip => 'Unpin';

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
  String get settingsTitle => 'QCopy Settings';

  @override
  String get settingsHubSection => 'Hub';

  @override
  String get settingsHostLabel => 'Host';

  @override
  String get settingsHostHint => '192.168.1.10:8443';

  @override
  String get settingsHostError => 'Please enter a valid host:port, e.g. 192.168.1.10:8443';

  @override
  String get settingsTestConnection => 'Test connection';

  @override
  String get settingsTesting => 'Testing…';

  @override
  String settingsTestSuccess(int ms) {
    return 'Connection successful · ${ms}ms latency';
  }

  @override
  String settingsTestFail(String reason) {
    return 'Cannot connect: $reason';
  }

  @override
  String get settingsFingerprintSection => 'Fingerprint & Trust';

  @override
  String get settingsFingerprintLabel => 'Current trusted fingerprint (first 8 bytes):';

  @override
  String get settingsFingerprintNone => 'Not paired yet — no fingerprint to display';

  @override
  String get settingsStartPairing => 'Start pairing';

  @override
  String get settingsRePair => 'Re-pair…';

  @override
  String get settingsRePairConfirmTitle => 'Re-pair with hub?';

  @override
  String get settingsRePairConfirmBody => 'This will clear the current trust and start a new pairing flow. Use this when the fingerprint changed, the private key is corrupted, or the hub was replaced. Continue?';

  @override
  String get settingsRePairConfirmButton => 'Re-pair';

  @override
  String get settingsCancel => 'Cancel';

  @override
  String get settingsGeneralSection => 'General';

  @override
  String get settingsAutostart => 'Launch QCopy at login';

  @override
  String get settingsThemeLabel => 'Theme';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsFingerprintWarning => 'Hub fingerprint changed — possible migration or hijack. Connection refused for your safety.';

  @override
  String get settingsCopyFingerprint => 'Copy';

  @override
  String get settingsFingerprintCopied => 'Fingerprint copied';

  @override
  String settingsStatusOnlineDevice(String device) {
    return 'Connected · $device';
  }

  @override
  String get pairingGuideTitle => 'Pairing Guide';

  @override
  String get pairingGuideStepDiscovery => 'Discover';

  @override
  String get pairingGuideStepAddress => 'Address';

  @override
  String get pairingGuideStepFingerprint => 'Fingerprint';

  @override
  String get pairingGuideStepCode => 'Code';

  @override
  String get pairingGuideStepHandshake => 'Handshake';

  @override
  String get pairingGuideSearching => 'Searching local network…';

  @override
  String get pairingGuideNoHubFound => 'No QCopy hub found on this network';

  @override
  String get pairingGuideManualInput => 'Enter address manually';

  @override
  String get pairingGuideManualInputHint => 'For cross-network or isolated environments, enter the address manually.';

  @override
  String get pairingGuideSelectHub => 'Select a QCopy hub';

  @override
  String get pairingGuideEnterAddress => 'Enter hub address';

  @override
  String get pairingGuideHostHint => '192.168.1.10:8443';

  @override
  String get pairingGuidePairingIdLabel => 'Pairing ID';

  @override
  String get pairingGuidePairingIdHint => 'Copy from the dashboard';

  @override
  String get pairingGuideEnsureInvite => 'Make sure the dashboard has generated a pairing invite.';

  @override
  String get pairingGuideHostError => 'Please enter a valid address, e.g. 192.168.1.10:8443';

  @override
  String get pairingGuidePairingIdError => 'Please enter the pairing ID from the dashboard.';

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
  String get pairingGuideServerFingerprint => 'Hub fingerprint (first 8 bytes):';

  @override
  String get pairingGuideFingerprintInstruction => 'Go to the dashboard Device Management and check if the first 8 bytes match.';

  @override
  String get pairingGuideFingerprintMatch => 'They match';

  @override
  String get pairingGuideFingerprintMismatch => 'They don\'t match (will abort)';

  @override
  String get pairingGuideConfirmContinue => 'Confirmed, continue';

  @override
  String get pairingGuideFingerprintMismatchTitle => 'Fingerprint mismatch';

  @override
  String get pairingGuideFingerprintMismatchBody => 'Possible man-in-the-middle attack. Pairing has been aborted for your safety.';

  @override
  String get pairingGuideEnterTotp => 'Enter pairing code';

  @override
  String get pairingGuideTotpLabel => '6-digit pairing code from dashboard (updates every 30s):';

  @override
  String pairingGuideTotpRefreshIn(int seconds) {
    return 'Code refreshes in ${seconds}s';
  }

  @override
  String get pairingGuideTotpExpiringSoon => 'Expiring soon…';

  @override
  String get pairingGuideTotpRefreshed => 'Pairing code refreshed, please re-enter';

  @override
  String get pairingGuideStartPairing => 'Start pairing';

  @override
  String get pairingGuideHandshaking => 'Handshaking with hub…';

  @override
  String get pairingGuideSpake2Status => 'SPAKE2 handshake · verifying code and signature';

  @override
  String get pairingGuideDoNotClose => 'This usually takes 2-3 seconds. Please don\'t close the window.';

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
  String get pairingGuideFingerprintSaved => 'Fingerprint saved. Future connections will verify automatically.';

  @override
  String get pairingGuideDone => 'Done, start using';

  @override
  String get pairingGuideFailed => 'Pairing failed';

  @override
  String get pairingGuideFailSpake2 => 'TOTP mismatch or payload tampered. Check the code and try again.';

  @override
  String get pairingGuideFailSig => 'Signature verification error.';

  @override
  String get pairingGuideFailUsed => 'Pairing invite already used or expired. Please regenerate on the dashboard.';

  @override
  String pairingGuideFailBlocked(int minutes) {
    return 'Rate limited. Unblocks in $minutes min.';
  }

  @override
  String get pairingGuideFailNetwork => 'Network error. Please check your connection and retry.';

  @override
  String pairingGuideFailUnknown(String reason) {
    return 'Unknown error: $reason';
  }

  @override
  String get pairingGuideRetryTotp => 'Back to pairing code';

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
    return 'Pinned ($count)';
  }

  @override
  String get fileListRecentSection => 'Recent';

  @override
  String get fileListEmptyTitle => 'No files yet';

  @override
  String get fileListEmptyBody => 'Files sent from other devices will appear here';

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
  String get fileListButtonCancel => 'Cancel';

  @override
  String get fileListButtonOpen => 'Open';

  @override
  String get fileListButtonRetry => 'Retry';

  @override
  String get fileListButtonPin => 'Pin';

  @override
  String get fileListButtonUnpin => 'Unpin';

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
  String get fileListOfflineBar => 'Offline · downloaded files can be opened; new downloads resume when reconnected';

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
}
