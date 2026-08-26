import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'QCopy';

  @override
  String get bootChecking => '正在准备 QCopy…';

  @override
  String get assistantTitle => 'QCopy';

  @override
  String get assistantEmptyBody => '暂无同步内容，配对完成后即可开始';

  @override
  String get assistantSettingsTooltip => '设置';

  @override
  String get settingsTitle => '设置';

  @override
  String get settingsHubSection => '中枢';

  @override
  String get settingsHostLabel => '中枢地址';

  @override
  String get settingsHostHint => '192.168.1.10:8443';

  @override
  String get settingsHostError => '请输入合法的 host:port，如 192.168.1.10:8443';

  @override
  String get settingsTestConnection => '测试连接';

  @override
  String get settingsTesting => '测试中…';

  @override
  String settingsTestSuccess(int ms) {
    return '连接成功 · 延迟 ${ms}ms';
  }

  @override
  String settingsTestFail(String reason) {
    return '无法连接：$reason';
  }

  @override
  String get settingsTestFailTimeout => '无法连接：连接超时';

  @override
  String get settingsTestFailRefused => '无法连接：连接被拒绝（中枢未监听该端口）';

  @override
  String get settingsTestFailUnreachable => '无法连接：网络不可达';

  @override
  String get settingsTestFailInvalid => '无法连接：地址无效';

  @override
  String get settingsFingerprintSection => '指纹与信任';

  @override
  String get settingsFingerprintLabel => '当前信任指纹（前 8 字节）';

  @override
  String get settingsFingerprintNone => '尚未配对';

  @override
  String get settingsStartPairing => '开始配对';

  @override
  String get settingsRePair => '重新配对';

  @override
  String get settingsRePairConfirmTitle => '与中枢重新配对？';

  @override
  String get settingsRePairConfirmBody => '此操作将清除当前信任并启动新的配对流程。用于指纹变化、私钥损坏或更换中枢时。';

  @override
  String get settingsRePairConfirmButton => '重新配对';

  @override
  String get settingsCancel => '取消';

  @override
  String get settingsCopyFingerprint => '复制';

  @override
  String get settingsFingerprintCopied => '指纹已复制';

  @override
  String get settingsNotificationsSection => '通知';

  @override
  String get settingsNotificationsLabel => '通知权限';

  @override
  String get settingsNotificationsEnabled => '已开启';

  @override
  String get settingsNotificationsDisabled => '未开启';

  @override
  String get settingsNotificationsEnableAction => '去开启';

  @override
  String get settingsAppearanceSection => '外观主题';

  @override
  String get settingsThemeLabel => '主题';

  @override
  String get settingsThemeSystem => '随系统';

  @override
  String get settingsThemeLight => '浅色';

  @override
  String get settingsThemeDark => '深色';

  @override
  String get settingsLanguageSection => '语言';

  @override
  String get settingsLanguageSystem => '随系统';

  @override
  String get settingsLanguageChinese => '简体中文';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsAboutSection => '关于';

  @override
  String settingsAboutVersion(String version) {
    return '版本 $version';
  }

  @override
  String get settingsFingerprintWarning => '检测到中枢指纹变化，可能是迁移或劫持，连接已被拒绝。';

  @override
  String get pairingTitle => '扫码配对';

  @override
  String get pairingStepScan => '扫码';

  @override
  String get pairingStepFingerprint => '指纹';

  @override
  String get pairingStepHandshake => '握手';

  @override
  String get pairingStepAddress => '地址';

  @override
  String get pairingStepCode => '配对码';

  @override
  String get pairingScanHint => '将中枢仪表板二维码对准框内';

  @override
  String get pairingTorchTooltip => '手电筒';

  @override
  String get pairingCloseTooltip => '关闭';

  @override
  String get pairingManualEntry => '手动输入地址';

  @override
  String get pairingInvalidQr => '不是 QCopy 配对二维码';

  @override
  String get pairingCameraDeniedTitle => '需要相机权限才能扫码';

  @override
  String get pairingCameraDeniedBody => '你可以在系统设置中开启相机权限，或改用手动输入地址连接';

  @override
  String get pairingCameraDeniedAction => '手动输入地址连接';

  @override
  String get pairingFingerprintTitle => '确认中枢指纹';

  @override
  String get pairingFingerprintOob => '来自二维码的安全信道 (OOB)：';

  @override
  String get pairingFingerprintAddressLabel => '中枢地址';

  @override
  String get pairingFingerprintLabel => '指纹(前 8 字节)：';

  @override
  String get pairingFingerprintHint => '请与中枢仪表板「设备管理」显示的指纹前 8 字节核对';

  @override
  String get pairingFingerprintConfirm => '确认，开始配对';

  @override
  String get pairingFingerprintMismatchLink => '指纹不一致？';

  @override
  String get pairingFingerprintCopied => '已复制';

  @override
  String get pairingMismatchDialogTitle => '指纹不一致？';

  @override
  String get pairingMismatchDialogBody => '连接可能被篡改。即将停止配对并记录安全事件。';

  @override
  String get pairingMismatchDialogStop => '停止配对';

  @override
  String get actionCancel => '取消';

  @override
  String get pairingHandshakeTitle => '正在与中枢握手…';

  @override
  String get pairingHandshakeBody => 'SPAKE2 验证 · 配对码已由二维码自动提供';

  @override
  String get pairingHandshakeHint => '通常 2–3 秒，请勿离开此页';

  @override
  String get pairingSuccessTitle => '配对成功';

  @override
  String get pairingSuccessDeviceIdLabel => '设备 ID';

  @override
  String get pairingSuccessBody => '指纹已保存，后续连接将自动校验';

  @override
  String get pairingSuccessDone => '完成，开始使用';

  @override
  String get pairingFailureTitle => '配对失败';

  @override
  String get pairingFailureReasonLabel => '原因';

  @override
  String get pairingFailureAdviceLabel => '建议';

  @override
  String get pairingFailSpake2Reason => '配对码校验失败';

  @override
  String get pairingFailSpake2Advice => '二维码可能已被刷新，请在仪表板重新生成';

  @override
  String get pairingFailSigReason => '签名校验失败';

  @override
  String get pairingFailSigAdvice => '连接可能被篡改，请确认网络环境';

  @override
  String get pairingFailUsedReason => '邀请已被使用';

  @override
  String get pairingFailUsedAdvice => '每个邀请只能配对一台设备 · 仪表板重新生成';

  @override
  String get pairingFailExpiredReason => '邀请已过期';

  @override
  String get pairingFailExpiredAdvice => '二维码有效期已过 · 仪表板重新生成';

  @override
  String get pairingFailBlockedReason => '尝试过于频繁，已被限流';

  @override
  String pairingBlockedCountdown(int minutes) {
    return '$minutes 分钟后解封';
  }

  @override
  String get pairingFailNetworkReason => '网络错误或超时';

  @override
  String get pairingFailNetworkAdvice => '检查 Wi-Fi 与中枢地址';

  @override
  String get pairingFailMismatchReason => '指纹不一致';

  @override
  String get pairingFailMismatchAdvice => '建议在仪表板核对指纹后重新扫码';

  @override
  String get pairingRetryScan => '重新扫码';

  @override
  String get pairingUseManual => '改用手动输入';

  @override
  String get pairingRetry => '重试';

  @override
  String get pairingBackBlockedToast => '完成配对后才能使用';

  @override
  String get pairingExitDialogTitle => '握手中断需重新开始';

  @override
  String get pairingExitDialogBody => '现在退出将中断握手，已输入的信息不会提交。确定退出吗？';

  @override
  String get pairingExitDialogExit => '退出';

  @override
  String get pairingManualTitle => '手动输入';

  @override
  String get pairingManualHostLabel => '中枢地址';

  @override
  String get pairingManualHostInvalid => '请输入合法的 host:port，如 192.168.1.10:8443';

  @override
  String get pairingManualTotpLabel => '仪表板显示的 6 位配对码（每 30s 更新）：';

  @override
  String pairingManualCountdown(int seconds) {
    return '配对码 ${seconds}s 后刷新';
  }

  @override
  String get pairingManualExpiredToast => '配对码已刷新，请重新输入';

  @override
  String get pairingManualSubmit => '开始配对';

  @override
  String get pairingManualPasteTooltip => '粘贴配对码';

  @override
  String get pairingManualDiscoveredTitle => '本网络发现的中枢';

  @override
  String get pairingManualDiscoveredSearching => '正在搜索本网络的中枢…';

  @override
  String get revokedTitle => '设备已移除';

  @override
  String get revokedBody => '管理员已在中枢吊销此设备。如需继续使用，请重新配对。';

  @override
  String get revokedHint => '若为换机/重装导致，请在仪表板吊销旧设备后再配对。';

  @override
  String get revokedRepairAction => '重新配对';

  @override
  String get shareSending => '正在发送…';

  @override
  String get shareSent => '已发送';

  @override
  String get shareDuplicate => '已同步（重复内容）';

  @override
  String get shareQueued => '已进入离线队列，联网后自动发送';

  @override
  String get shareDeduped => '内容未变化，已跳过';

  @override
  String get shareFailed => '发送失败';

  @override
  String shareSyncedItems(int count) {
    return '已同步 $count 项';
  }

  @override
  String get shareRetryAction => '重试';

  @override
  String get toastReceivedText => '已接收 文本';

  @override
  String get toastReceivedImage => '已接收 图片';

  @override
  String get toastDismissTooltip => '关闭';

  @override
  String bannerMissedFilesTitle(int count) {
    return '通知未开启，已在此为你保留了 $count 个新文件';
  }

  @override
  String get bannerMissedFilesView => '查看';

  @override
  String get bannerMissedFilesEnable => '去开启';

  @override
  String get notificationFileTitle => 'QCopy 收到文件';

  @override
  String notificationFileBody(String name, String size, String device) {
    return '$name · $size · 来自 $device';
  }

  @override
  String notificationSummaryTitle(int count) {
    return '收到 $count 个新文件';
  }

  @override
  String notificationSummaryBody(String files) {
    return '$files';
  }

  @override
  String stripOnline(String peer) {
    return '已连接 · $peer';
  }

  @override
  String stripReconnecting(int attempt, int seconds) {
    return '正在重连… 第 $attempt 次 · ${seconds}s 后重试';
  }

  @override
  String get stripOffline => '未连接 · 离线更改将在恢复后同步';

  @override
  String get stripTooltip => '连接详情';

  @override
  String get drawerTitle => '连接详情';

  @override
  String get drawerHubAddress => '中枢地址';

  @override
  String get drawerDeviceId => '本机设备 ID';

  @override
  String drawerOfflineQueue(int count) {
    return '$count 条待发';
  }

  @override
  String get drawerRetry => '立即重试';

  @override
  String get drawerRepair => '重新配对';

  @override
  String get drawerClose => '关闭';

  @override
  String get searchHint => '搜索剪贴板…';

  @override
  String get searchClear => '清空搜索';

  @override
  String get filterAll => '全部';

  @override
  String filterPinned(int count) {
    return '已置顶 $count';
  }

  @override
  String get filterText => '文本';

  @override
  String get filterImage => '图片';

  @override
  String get filterFile => '文件';

  @override
  String sectionPinned(int count) {
    return '已置顶 ($count)';
  }

  @override
  String get sectionRecent => '近期';

  @override
  String get sectionSending => '发送中';

  @override
  String get itemImageLabel => '图片';

  @override
  String get itemFileDownload => '下载';

  @override
  String get itemFileQueued => '排队中';

  @override
  String itemFileDownloading(int percent) {
    return '下载中 $percent%';
  }

  @override
  String get itemFileDone => '已下载';

  @override
  String get itemFileFailed => '下载失败';

  @override
  String get itemFileRetry => '重试下载';

  @override
  String get itemFileCancel => '取消下载';

  @override
  String get itemFileCorruptedNotice => '文件已损坏，已自动清理';

  @override
  String get itemFileFailedNotFound => '文件不存在，无法下载';

  @override
  String get itemFileFailedQuota => '中枢存储配额已满，无法下载';

  @override
  String get itemPinAction => '置顶';

  @override
  String get itemUnpinAction => '取消置顶';

  @override
  String get itemCopyAction => '复制到剪贴板';

  @override
  String get itemDeleteAction => '删除';

  @override
  String get menuCancel => '取消';

  @override
  String get copiedSnackbar => '已复制';

  @override
  String get syncedSnackbar => '已同步';

  @override
  String get deletedSnackbar => '已删除';

  @override
  String get undoAction => '撤销';

  @override
  String get sendQueuedSnackbar => '已加入队列 · 恢复连接后自动发出';

  @override
  String get sendRetryAction => '重试';

  @override
  String get emptyTitle => '还没有剪贴板历史';

  @override
  String get emptyBody => '在其他设备复制，或用下方输入栏发送第一条';

  @override
  String get noResultsTitle => '未找到匹配内容';

  @override
  String get noResultsClear => '清除筛选';

  @override
  String get emptyPinnedTitle => '还没有置顶内容';

  @override
  String get emptyPinnedBody => '长按任意条目可选择置顶';

  @override
  String get emptyFilterText => '没有文本类内容';

  @override
  String get emptyFilterImage => '没有图片类内容';

  @override
  String get emptyFilterFile => '没有文件类内容';

  @override
  String get errorTitle => '本地数据读取失败';

  @override
  String get errorRetry => '重试加载';

  @override
  String get inputHint => '输入要发送的文本…';

  @override
  String get inputSend => '发送';

  @override
  String get inputSendQueued => '加入队列';

  @override
  String get inputAttachTooltip => '选择附件文件';

  @override
  String offlineQueueBanner(int count) {
    return '离线 · 发送将进入队列（$count），恢复后自动发出';
  }
}
