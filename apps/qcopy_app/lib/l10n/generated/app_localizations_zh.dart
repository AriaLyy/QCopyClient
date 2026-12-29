// ignore: unused_import
import 'package:intl/intl.dart' as intl;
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
  String get settingsHostHint => '支持粘贴 URL 自动抽取 host:port，回车保存';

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
  String get settingsRePairConfirmBody =>
      '此操作将清除当前信任并启动新的配对流程。用于指纹变化、私钥损坏或更换中枢时。';

  @override
  String get settingsRePairConfirmButton => '清除信任并重新配对';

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
  String get settingsLanguageLabel => '界面语言';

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
  String get settingsAboutHubTitle => '中枢版本';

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
  String get revokedBody =>
      '中枢拒绝了本机的连接：设备已被加入黑名单或已被移除。若管理员已将本机移出黑名单，可直接重试连接；否则需要重新配对。';

  @override
  String get revokedHint => '若为换机/重装导致，请先在仪表板将旧设备加入黑名单或删除，再配对新设备。';

  @override
  String get revokedRetry => '重试连接';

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
  String get imageViewerClose => '关闭';

  @override
  String get imageViewerPrevious => '上一张';

  @override
  String get imageViewerNext => '下一张';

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
  String searchResultCount(int count) {
    return '$count 条结果';
  }

  @override
  String get searchGroupRecent => '近期';

  @override
  String get filterAll => '全部';

  @override
  String get filterText => '文本';

  @override
  String get filterImage => '图片';

  @override
  String get filterFile => '文件';

  @override
  String sectionPinned(int count) {
    return '已收藏 ($count)';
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
  String get itemPinAction => '收藏';

  @override
  String get itemUnpinAction => '取消收藏';

  @override
  String get itemCopyAction => '复制到剪贴板';

  @override
  String get itemDeleteAction => '删除';

  @override
  String get itemShareAction => '隔空分享';

  @override
  String get menuCancel => '取消';

  @override
  String get clipTextViewerTitle => '文本全文';

  @override
  String get copiedSnackbar => '已复制';

  @override
  String get openFailedSnackbar => '无法打开该文件，可能还没下载完成';

  @override
  String get shareFailedSnackbar => '无法拉起系统分享面板，文件仍在本机缓存中';

  @override
  String get shareNotLocalSnackbar => '没能把文件取到本机，请确认与中枢的连接后再分享';

  @override
  String get copyImageFailedSnackbar => '复制失败——此设备不支持写入图片剪贴板';

  @override
  String fileSavedTo(Object name) {
    return '已保存到「$name」';
  }

  @override
  String get fileSaveFailedSnackbar => '保存失败，文件仍在缓存中可重试';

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
  String get emptyPinnedTitle => '还没有收藏内容';

  @override
  String get emptyPinnedBody => '长按或右键任意条目即可收藏';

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
  String get unpairedMessage => '尚未与中枢配对，本机剪贴板同步未开启';

  @override
  String get unpairedAction => '去配对';

  @override
  String get inputHint => '输入要发送的文本…';

  @override
  String get inputSend => '发送';

  @override
  String get inputSendQueued => '加入队列';

  @override
  String get assistantSearchTooltip => '搜索历史';

  @override
  String get assistantFilterTooltip => '筛选';

  @override
  String get assistantClipboardDraftHint => '剪贴板内容已填入输入框 · 点按发送后才会同步';

  @override
  String get inputAttachMenuTooltip => '更多发送方式';

  @override
  String get sheetSendFile => '发送文件';

  @override
  String get sheetSendImage => '发送图片';

  @override
  String get inputRemoveAttachment => '移除附件';

  @override
  String bubbleA11yOtherText(String device) {
    return '来自 $device 的文本 · 点按复制';
  }

  @override
  String bubbleA11yOtherImage(String device) {
    return '来自 $device 的图片';
  }

  @override
  String bubbleA11yOtherFile(String device) {
    return '来自 $device 的文件';
  }

  @override
  String get bubbleA11yMineText => '你发送的文本 · 点按复制';

  @override
  String get bubbleA11yMineImage => '你发送的图片';

  @override
  String get bubbleA11yMineFile => '你发送的文件';

  @override
  String get statusOnline => '已连接';

  @override
  String get statusReconnecting => '正在重连…';

  @override
  String get statusOffline => '未连接';

  @override
  String get statusPairing => '配对中';

  @override
  String get statusPaused => '同步已暂停';

  @override
  String get bootPlaceholder => 'QCopy 桌面端 — 启动中';

  @override
  String get trayTooltipOnline => 'QCopy — 已连接';

  @override
  String trayTooltipReconnecting(int attempt, int seconds) {
    return 'QCopy — 正在重连… 第 $attempt 次 · ${seconds}s 后重试';
  }

  @override
  String trayTooltipReconnectingNoCountdown(int attempt) {
    return 'QCopy — 正在重连… 第 $attempt 次';
  }

  @override
  String get trayTooltipOffline => 'QCopy — 未连接 · 离线更改将在恢复后同步';

  @override
  String get trayTooltipPairing => 'QCopy — 配对中';

  @override
  String get trayTooltipPaused => 'QCopy — 同步已暂停';

  @override
  String get trayMenuOpenPopup => '打开历史浮窗';

  @override
  String get trayMenuStatusConnected => '● 已连接';

  @override
  String get trayMenuStatusReconnecting => '● 重连中';

  @override
  String get trayMenuStatusDisconnected => '● 未连接';

  @override
  String get trayMenuStatusPairing => '● 配对中';

  @override
  String get trayMenuStatusPaused => '● 已暂停';

  @override
  String get trayMenuPause => '暂停同步';

  @override
  String get trayMenuResume => '恢复同步';

  @override
  String get trayMenuSettings => '设置…';

  @override
  String get trayMenuAssistant => '文件助手';

  @override
  String get trayMenuFiles => '文件';

  @override
  String get trayMenuRepairPairing => '重新配对…';

  @override
  String get trayMenuQuit => '退出 QCopy';

  @override
  String get trayKickedToast => '此设备已被加入黑名单或移除';

  @override
  String get panelAutoFillNeedPermissionTitle => '自动填充需要辅助功能权限';

  @override
  String get panelAutoFillNeedPermissionBody =>
      'macOS 要求授权辅助功能后，才能把选中的内容粘贴到其它应用。点击「去设置」，在列表中勾选 QCopy，再回来重试。';

  @override
  String get panelAutoFillOpenSettings => '去设置';

  @override
  String get panelAutoFillLater => '稍后';

  @override
  String get panelAutoFillUnsupportedToast => '当前系统不支持图片自动填充，已复制到剪贴板';

  @override
  String get historySearchHint => '搜索剪贴板…';

  @override
  String get historyEmptyTitle => '还没有剪贴板历史';

  @override
  String get historyEmptyDesc => '复制内容后会出现在这里';

  @override
  String historyNoResults(String query) {
    return '未找到 \"$query\"';
  }

  @override
  String get historyClearSearch => '清除搜索';

  @override
  String get historyCopiedToast => '已复制';

  @override
  String get historyDeletedToast => '已删除';

  @override
  String get historyUndo => '撤销';

  @override
  String get historyOfflineBar => '离线模式 · 仅显示本地缓存';

  @override
  String get historyRetryButton => '重试加载';

  @override
  String get historyLoadError => '本地数据读取失败';

  @override
  String get historyPinTooltip => '收藏';

  @override
  String get historyUnpinTooltip => '取消收藏';

  @override
  String get historyDeleteTooltip => '删除';

  @override
  String get historyDownloadTooltip => '下载';

  @override
  String historyImageLabel(int width, int height) {
    return '图片 ${width}x$height';
  }

  @override
  String get historyImageGeneric => '图片';

  @override
  String get historyFileNotDownloaded => '未下载';

  @override
  String get historySyncing => '正在同步…';

  @override
  String get settingsGeneralSection => '通用';

  @override
  String get settingsAutostart => '登录时自动启动 QCopy';

  @override
  String get settingsAutostartHint => '登录后自动驻留托盘，无需手动启动 QCopy。';

  @override
  String get settingsWindowSection => '窗口';

  @override
  String get settingsMinimizeToTray => '关闭时最小化到托盘';

  @override
  String get settingsMinimizeToTrayHintOn => '点 × 收进托盘，从托盘图标找回';

  @override
  String get settingsMinimizeToTrayHintOff => '点 × 直接退出应用';

  @override
  String get settingsShortcutSection => '快捷键';

  @override
  String get settingsPopupHotkey => '唤起历史浮窗';

  @override
  String get settingsPopupHotkeyHint => '全局生效，在任何应用前按都可以打开';

  @override
  String get settingsSearchHotkey => '搜索剪贴板';

  @override
  String get settingsSearchHotkeyHint => '仅在本应用窗口内生效';

  @override
  String get settingsHotkeyReserved => '该组合键已被另一条快捷键占用，请换一个';

  @override
  String get settingsHotkeyRecordTitle => '修改快捷键';

  @override
  String get settingsHotkeyRecordBody =>
      '按下新的组合键：至少一个 ⌘/Ctrl/Alt，加一个字母、数字、`,` `.` 或空格。Esc 取消，⌫ 清除。';

  @override
  String get settingsHotkeyRecordWaiting => '等待按键…';

  @override
  String get settingsHotkeyInvalid =>
      '需要至少一个 ⌘/Ctrl/Alt 修饰键，键为字母 / 数字 / 逗号 / 句号 / 空格';

  @override
  String get settingsHotkeyConflict => '注册失败：组合可能被其它应用占用，已保留原快捷键';

  @override
  String get settingsHotkeyReset => '恢复默认';

  @override
  String get settingsHotkeyApply => '应用';

  @override
  String settingsStatusOnlineDevice(String device) {
    return '已连接 · $device';
  }

  @override
  String get pairingGuideTotpFieldLabel => '动态码';

  @override
  String get pairingGuideTotpFieldHint => '仪表板 6 位码 · 邀请配对必填';

  @override
  String get pairingGuideTotpFieldError => '请输入 6 位数字';

  @override
  String get pairingGuideTitle => '配对引导';

  @override
  String get pairingGuideStepDiscovery => '发现';

  @override
  String get pairingGuideStepAddress => '地址';

  @override
  String get pairingGuideStepFingerprint => '指纹';

  @override
  String get pairingGuideStepHandshake => '握手';

  @override
  String get pairingGuideSearching => '正在搜索局域网…';

  @override
  String get pairingGuideNoHubFound => '未在同一局域网发现中枢';

  @override
  String get pairingGuideManualInput => '手动输入地址';

  @override
  String get pairingGuideManualInputHint => '搜索不到中枢时，可手动输入同一局域网内的中枢地址';

  @override
  String get pairingGuideSelectHub => '选择 QCopy 中枢';

  @override
  String get pairingGuideEnterAddress => '输入中枢地址与配对码';

  @override
  String get pairingGuideHostHint => '192.168.1.10:9443';

  @override
  String get pairingGuidePairingCodeLabel => '配对码';

  @override
  String get pairingGuidePairingCodeHint => '中枢日志中的 8 位一次性配对码';

  @override
  String get pairingGuideEnsureInvite => '配对码在启动中枢时生成，可在中枢日志中查看，5 分钟内有效';

  @override
  String get pairingGuideHostError => '请输入合法的地址，如 192.168.1.10:9443';

  @override
  String get pairingGuidePairingCodeError => '请输入 8 位配对码（数字与大写字母，不含 I L O U）';

  @override
  String get pairingGuideNext => '下一步';

  @override
  String get pairingGuideBack => '上一步';

  @override
  String pairingGuideHelloError(String reason) {
    return '无法连接中枢：$reason';
  }

  @override
  String get pairingGuideVerifyFingerprint => '核对你看到的指纹';

  @override
  String get pairingGuideServerFingerprint => '中枢指纹（前 8 字节）';

  @override
  String get pairingGuideFingerprintInstruction =>
      '请前往仪表板「设备管理」核对显示的指纹前 8 字节是否一致';

  @override
  String get pairingGuideFingerprintMatch => '完全一致';

  @override
  String get pairingGuideFingerprintMismatch => '不一致(将中止)';

  @override
  String get pairingGuideConfirmContinue => '确认一致, 继续';

  @override
  String get pairingGuideFingerprintMismatchTitle => '指纹不符';

  @override
  String get pairingGuideFingerprintMismatchBody => '可能存在中间人攻击，已中止配对';

  @override
  String get pairingGuideHandshaking => '正在与中枢握手…';

  @override
  String get pairingGuideSpake2Status => '验证设备签名与会话密钥';

  @override
  String get pairingGuideDoNotClose => '此过程通常 2-3 秒, 请勿关闭窗口';

  @override
  String get pairingGuideSuccess => '配对成功!';

  @override
  String pairingGuideDeviceLabel(String name) {
    return '设备: $name';
  }

  @override
  String pairingGuideDeviceIdLabel(String id) {
    return '设备 ID: $id';
  }

  @override
  String get pairingGuideFingerprintSaved => '指纹已保存, 后续连接将自动校验';

  @override
  String get pairingGuideDone => '完成, 开始使用';

  @override
  String get pairingGuideFailed => '配对失败';

  @override
  String get pairingGuideFailSpake2 => '配对码不符或载荷被篡改, 请检查后重试';

  @override
  String get pairingGuideFailSig => '签名验证错误';

  @override
  String get pairingGuideFailUsed => '配对码已用或过期, 请在日志重新生成后重试';

  @override
  String pairingGuideFailBlocked(int minutes) {
    return '已被限流, $minutes 分钟后解封';
  }

  @override
  String get pairingGuideFailNetwork => '网络错误, 请检查网络后重试';

  @override
  String pairingGuideFailUnknown(String reason) {
    return '未知错误: $reason';
  }

  @override
  String get pairingGuideFailRevoked =>
      '中枢已登记配对, 但此设备在中枢上已被移除, 同一身份无法重新配对。重置本机身份后将以新设备重新配对。';

  @override
  String get pairingGuideResetIdentity => '重置本机身份并重新配对';

  @override
  String get pairingGuideRetryInput => '返回重填';

  @override
  String get pairingGuideRediscover => '重新发现';

  @override
  String get pairingGuideClose => '关闭';

  @override
  String get fileListTitle => '文件';

  @override
  String fileListDownloadingTitle(int count) {
    return '文件 · 正在下载 $count 个';
  }

  @override
  String get fileListSearchHint => '搜索文件…';

  @override
  String get fileListFilterAll => '全部';

  @override
  String get fileListFilterDocument => '文档';

  @override
  String get fileListFilterImage => '图片';

  @override
  String get fileListFilterArchive => '压缩包';

  @override
  String get fileListFilterOther => '其他';

  @override
  String fileListPinnedSection(int count) {
    return '已收藏 ($count)';
  }

  @override
  String get fileListRecentSection => '近期';

  @override
  String get fileListEmptyTitle => '还没有收到文件';

  @override
  String get fileListEmptyBody => '其他设备发送的文件会出现在这里';

  @override
  String get fileListNoResults => '没有匹配的文件';

  @override
  String get fileListClearFilters => '清除筛选';

  @override
  String get fileListStatusNotDownloaded => '未下载';

  @override
  String fileListStatusDownloading(int percent) {
    return '下载中 $percent%';
  }

  @override
  String get fileListStatusQueued => '排队中';

  @override
  String get fileListStatusDownloaded => '已下载';

  @override
  String get fileListStatusFailed => '下载失败';

  @override
  String get fileListButtonDownload => '下载';

  @override
  String get fileListButtonClose => '关闭';

  @override
  String get fileListButtonCancel => '取消';

  @override
  String get fileListButtonOpen => '打开';

  @override
  String get fileListButtonRetry => '重试';

  @override
  String get fileListButtonPin => '收藏';

  @override
  String get fileListButtonUnpin => '取消收藏';

  @override
  String get fileListButtonDelete => '删除';

  @override
  String get fileListErrorNotFound => '文件在中枢已不存在';

  @override
  String get fileListErrorQuota => '存储配额已满';

  @override
  String get fileListErrorIntegrity => '文件损坏，已自动清理';

  @override
  String get fileListErrorNetwork => '网络中断，可重试';

  @override
  String get fileListErrorTimeout => '下载超时，可重试';

  @override
  String get fileListLoadError => '本地数据读取失败';

  @override
  String get fileListRetryLoad => '重试加载';

  @override
  String get fileListDeletedToast => '已删除';

  @override
  String get fileListUndo => '撤销';

  @override
  String get fileListOfflineBar => '离线模式 · 已下载文件可打开，新下载待恢复连接';

  @override
  String get fileListTimeJustNow => '刚刚';

  @override
  String fileListTimeMinutesAgo(int count) {
    return '$count 分钟前';
  }

  @override
  String fileListTimeHoursAgo(int count) {
    return '$count 小时前';
  }

  @override
  String fileListTimeDaysAgo(int count) {
    return '$count 天前';
  }

  @override
  String get fileListButtonSaveAs => '另存为…';

  @override
  String get fileListMoreActions => '更多操作';

  @override
  String fileListFromDevice(String device) {
    return '来自 $device';
  }

  @override
  String fileListDownloadingCount(int count) {
    return '下载中 $count';
  }

  @override
  String fileListQueuedCount(int count) {
    return '排队 $count';
  }

  @override
  String get pairingGuideRefresh => '重新搜索';

  @override
  String get a11yItemPinnedState => '已收藏';

  @override
  String get fileListStatusFailedRetryable => '下载失败，可重试';

  @override
  String pairingGuideStepAnnouncement(int current, int total, String name) {
    return '第 $current 步，共 $total 步：$name';
  }

  @override
  String get pairingGuideLeadDiscovery => '选择附近发现的中枢，或手动输入它的地址。';

  @override
  String get pairingGuideLeadAddress => '填写中枢地址，以及仪表板上显示的配对码。';

  @override
  String get pairingGuideLeadFingerprint => '继续之前，请先与仪表板上的指纹核对一致。';

  @override
  String get pairingGuideLeadCode => '输入仪表板当前显示的 6 位配对码。';

  @override
  String pairingGuideHubCountFound(int count) {
    return '发现 $count 个中枢';
  }

  @override
  String get pairingGuideHubFromLan => '局域网发现';

  @override
  String get pairingGuideEmptyCheckHub => '中枢端 QCopy 已启动';

  @override
  String get pairingGuideEmptyCheckNetwork => '两台机器处于同一局域网或 Wi-Fi';

  @override
  String get pairingGuideEmptyCheckFirewall => '防火墙已放行 mDNS（UDP 5353）';

  @override
  String get pairingGuideEmptyActions => '仍然没找到？改用地址直接连接。';

  @override
  String get pairingGuideLanAccessTitle => 'QCopy 无法访问本地网络';

  @override
  String get pairingGuideLanAccessBody => '未授权前，Android 会拦掉发现所用的 mDNS 流量。';

  @override
  String get pairingGuideLanAccessAction => '允许本地网络访问';

  @override
  String get pairingGuideLanAccessSettingsHint =>
      '系统不会再弹窗，请到 设置 > 应用 > QCopy > 权限 中允许「本地网络」。';

  @override
  String get pairingGuideScanQr => '扫描二维码';

  @override
  String get qrScanTitle => '扫描配对二维码';

  @override
  String get qrScanHint => '对准中枢仪表板上的配对二维码。';

  @override
  String get qrScanCameraDenied => '相机权限未授权';

  @override
  String get qrScanCameraDeniedHint => '请到 设置 > 应用 > QCopy > 权限 中开启相机后重试。';

  @override
  String get qrScanRetry => '重试';

  @override
  String get qrScanUseManual => '改用手动输入';

  @override
  String get qrScanInvalidHint => '刚扫到的不是 QCopy 配对二维码，请对准仪表板上的配对码。';

  @override
  String get pairingGuideFingerprintQrMismatch => '与二维码中的核对码不一致，请核实中枢后再确认。';

  @override
  String get pairingGuideCopyAddress => '复制地址';

  @override
  String get pairingGuideCopyFingerprint => '复制指纹';

  @override
  String get pairingGuideCopiedToast => '已复制到剪贴板';

  @override
  String get pairingGuidePaste => '粘贴';

  @override
  String get pairingGuideHubAddressLabel => '中枢地址';

  @override
  String get pairingGuideHubAddressHelper => 'IP 或主机名 + 端口';

  @override
  String get pairingGuidePairingIdHelper => '来自配对邀请弹窗';

  @override
  String get pairingGuideFingerprintLabel => '指纹';

  @override
  String get pairingGuideInviteDetail => '在仪表板「设备管理 → 配对设备」中生成邀请，邀请会很快过期。';

  @override
  String get pairingGuideFingerprintWhy => '指纹只在你的两台设备上可见，一致才说明你连的是自己的中枢。';

  @override
  String get pairingGuidePairedHubTitle => '已配对的中枢';

  @override
  String get pairingGuideDeviceIdFieldLabel => '设备 ID';

  @override
  String get pairingGuideErrorCodeLabel => '错误码';

  @override
  String get settingsStatusSection => '连接状态';

  @override
  String get settingsStatusUnknown => '暂无法获取连接状态';

  @override
  String get settingsStatusNeedsPairing => '本机需要重新配对';

  @override
  String get settingsStatusRetry => '重试连接';

  @override
  String get settingsDeviceIdLabel => '设备 ID';

  @override
  String get settingsQueuedLabel => '离线待同步';

  @override
  String get settingsInstantApply => '改动即时生效，没有保存按钮。';

  @override
  String get settingsSectionConnection => '连接';

  @override
  String get settingsConnectionSubtitle => '状态 · 中枢 · 信任';

  @override
  String get settingsSectionPreferences => '偏好';

  @override
  String get settingsPreferencesSubtitle => '通知 · 外观 · 语言';

  @override
  String get settingsSectionDesktop => '桌面';

  @override
  String get settingsDesktopSubtitle => '仅桌面端显示';

  @override
  String get settingsSectionAbout => '关于';

  @override
  String get settingsBandOnline => '已连接';

  @override
  String get settingsBandReconnecting => '重连中';

  @override
  String get settingsBandOffline => '未连接';

  @override
  String get settingsBandNeedsPairing => '本机需要重新配对';

  @override
  String get settingsFingerprintHint => '请与中枢仪表板显示的指纹核对；不一致说明连到的不是你自己的中枢。';

  @override
  String get settingsNotificationsHint => '用于接收中枢推送的剪贴板与文件更新。';

  @override
  String get settingsStartupSection => '启动';

  @override
  String settingsLastProbe(String result) {
    return '上次探测：$result';
  }

  @override
  String get shellTabChat => '聊天';

  @override
  String get shellTabFiles => '文件';

  @override
  String get shellTabFavorites => '已收藏';

  @override
  String get shellTabSettings => '设置';

  @override
  String get shellTabQueue => '传输队列';

  @override
  String queueBadgeActive(int n) {
    return '$n 传';
  }

  @override
  String get queueEmptyTitle => '队列已全部处理完毕';

  @override
  String get shellSearchPlaceholder => '搜索剪贴板…';

  @override
  String syncStatusLine(int online, int offline) {
    return '同步已开启 · $online 在线 $offline 离线';
  }

  @override
  String get shellPairingHub => '中枢';

  @override
  String get shellPairingVerified => '已校验';

  @override
  String get shellPairingUnverified => '未校验';

  @override
  String get shellPairingFingerprintLabel => '信任指纹';

  @override
  String get shellPairingVersionLabel => '版本';

  @override
  String get shellPairingTerminalsLabel => '终端';

  @override
  String shellPairingTerminalCount(String count) {
    return '$count 台';
  }

  @override
  String get uploadBarHint => '输入或粘贴，Enter 上传到中枢';

  @override
  String get uploadBarAction => '上传';

  @override
  String get uploadBarFile => '文件';

  @override
  String get panelTabFavorite => '收藏';

  @override
  String get panelTabNewSnippet => '新建片段';

  @override
  String get panelSnippetEmptyTitle => '还没有片段';

  @override
  String get panelHintMove => '选择';

  @override
  String get panelPasteHint => '粘贴到前台应用';

  @override
  String get panelForwardHint => '转发到其他终端';

  @override
  String get panelTerminalAll => '全部终端';

  @override
  String get contextMenuShortcutOpen => 'Enter';

  @override
  String get contextMenuShortcutDownload => 'Ctrl+D';

  @override
  String get contextMenuShortcutPin => 'Ctrl+P';

  @override
  String get contextMenuShortcutDelete => 'Ctrl+Del';

  @override
  String get contextMenuSaveImage => '保存图片';

  @override
  String get contextMenuCopyImage => '复制图片';

  @override
  String get fileColumnName => '名称';

  @override
  String get fileColumnType => '类型';

  @override
  String get fileColumnSize => '大小';

  @override
  String get fileColumnSource => '来源';

  @override
  String get fileColumnTime => '时间';

  @override
  String get filePreviewSource => '来源';

  @override
  String get filePreviewTime => '时间';

  @override
  String get filePreviewType => '类型';

  @override
  String get filePreviewSize => '大小';

  @override
  String get filePreviewPath => '路径';

  @override
  String get filePreviewHashLabel => '哈希';

  @override
  String get filePreviewHashVerified => '与中枢一致';

  @override
  String get filePreviewRetention => '保留策略';

  @override
  String get sensitiveMarker => '敏感 · 不上传';

  @override
  String get fileNavAll => '全部内容';

  @override
  String get fileNavImage => '图片';

  @override
  String get fileNavText => '文本';

  @override
  String get fileNavFile => '文件';

  @override
  String get fileNavFavorite => '已收藏';

  @override
  String get fileNavDeviceUnpaired => '未配对';

  @override
  String fileNavSyncOnline(int count) {
    return '同步已开启 · $count 台在线';
  }

  @override
  String get fileSortTooltip => '排序';

  @override
  String get fileSortNewest => '最新优先';

  @override
  String get fileSortOldest => '最旧优先';

  @override
  String get fileSortSize => '按大小';

  @override
  String get fileViewList => '列表视图';

  @override
  String get fileViewGrid => '网格视图';

  @override
  String fileStatusBarTotal(int count) {
    return '$count 项';
  }

  @override
  String fileStatusBarSelected(int count, String size) {
    return '已选 $count 项（$size）';
  }

  @override
  String get fileStatusBarHint => '↑↓←→ 移动选择 · Enter 复制 · 双击打开';

  @override
  String get filePreviewDimensions => '尺寸';

  @override
  String filePreviewDimensionsValue(int width, int height) {
    return '$width × $height';
  }

  @override
  String get filePreviewSyncStatus => '同步状态';

  @override
  String get filePreviewCopy => '复制';

  @override
  String get filePreviewEmptyTitle => '未选择条目';

  @override
  String get filePreviewEmptyBody => '选择左侧列表中的一项，即可在此查看预览与详情';

  @override
  String get fileListCopyUnavailable => '文件尚未下载到本地，请先下载';

  @override
  String get onboardingSkip => '跳过';

  @override
  String get onboardingS1Title => '复制，\n在另一台设备上粘贴';

  @override
  String get onboardingS1Body => '文本、图片、文件在同一局域网的设备之间实时桥接。剪贴板历史留在你自己的中枢里。';

  @override
  String get onboardingS2Title => '中转站是\n你自己的 NAS';

  @override
  String get onboardingS2Body =>
      '中枢装在飞牛 NAS 上，只在局域网里说话。不上传第三方，不做跨网，XChaCha20 加密的会话只在设备与中枢之间。';

  @override
  String get onboardingS3Title => '三步接上中枢';

  @override
  String get onboardingS3Body =>
      '扫不了码也能手动输入地址：host:9443 + 8 位配对码 + 6 位动态码。Android 需要放行「本地网络」权限，否则搜不到中枢。';

  @override
  String get onboardingS4Title => '准备好了吗';

  @override
  String get onboardingS4Body => '下面直接进配对引导，第一步就是扫描中枢仪表板上的二维码。';

  @override
  String get onboardingReadyCardTitle => '开始之前，两件事';

  @override
  String get onboardingReadyLan => '这台设备要和中枢在同一个局域网。跨网不支持，也不用配。';

  @override
  String get onboardingReadyPerm => 'Android 会申请「本地网络 / 附近设备」权限，拒绝后只能手输地址。';

  @override
  String get onboardingCtaScan => '扫描中枢二维码';

  @override
  String get onboardingCtaStart => '进入配对引导';

  @override
  String get onboardingCtaManual => '手动输入地址';

  @override
  String get onboardingFootHub => '中枢要在跑着 —— 飞牛应用中心里的 App.QCopy.Hub';

  @override
  String get onboardingFootDone => '配对成功后，剪贴板历史与文件页就开始有内容';

  @override
  String get onboardingSceneDesktop => '台式机';

  @override
  String get onboardingSceneThis => '这台设备';

  @override
  String get onboardingSceneHubTag => '中枢在你的飞牛 NAS 上 · 网关 9443';

  @override
  String get onboardingSyncDone => '已同步 0.2s';

  @override
  String get onboardingStep1 => '仪表板「快速创建邀请」出码';

  @override
  String get onboardingStep2 => '对准摄像头扫一下';

  @override
  String get onboardingStep3 => '核对指纹再确认';

  @override
  String get onboardingFpLabel => '中枢指纹（前 8 字节）';

  @override
  String get onboardingFpSample => '17E875C9 · 示例';

  @override
  String get onboardingSampleClip => 'git push origin HEAD';

  @override
  String get filterFavorite => '收藏';

  @override
  String get favoriteLocalOnlyTooltip => '仅本机收藏（中枢上没有这条记录）';

  @override
  String get favoriteCapHint => '已到收藏上限——其余仍保留在本地库';

  @override
  String get settingsWidgetSection => '桌面小组件';

  @override
  String get settingsWidgetListTile => '最近列表';

  @override
  String get settingsWidgetHybridTile => '混合';

  @override
  String get settingsWidgetManualFallback => '当前桌面不支持一键添加：请长按桌面空白处，在「小组件」里手动添加';

  @override
  String get queueGroupPending => '待确认';

  @override
  String get queueGroupActive => '上传中与排队';

  @override
  String get queueGroupFailed => '失败';

  @override
  String get queueFilterAll => '全部';

  @override
  String get queueActionConfirm => '确认上传';

  @override
  String get queueActionIgnore => '忽略';

  @override
  String get queueActionRetry => '重试';

  @override
  String get queueActionRemove => '移除';

  @override
  String get queueBatchConfirmAll => '全部确认';

  @override
  String get queueBatchIgnoreAll => '全部忽略';

  @override
  String get queueMissingSource => '源文件已不存在';

  @override
  String get queuePhaseHashing => '哈希中';

  @override
  String get queuePhaseUploading => '上传中';

  @override
  String get queuePhasePushing => '推送中';

  @override
  String get queuePhaseQueued => '排队等待';

  @override
  String queueEmptyHint(int mb) {
    return '复制超过 $mb MB 的文件会先放进这里，确认后才开始同步';
  }

  @override
  String get settingsSyncLimitSection => '文件同步限制';

  @override
  String get settingsSyncLimitCustom => '自定义';

  @override
  String get settingsSyncLimitBanner => '超限提醒横幅';

  @override
  String settingsSyncLimitRule(int mb) {
    return '不超过 $mb MB 的文件复制后自动同步；超过的先放入传输队列待你确认；超过 50 MB 的跳过不同步。';
  }

  @override
  String get settingsSyncLimitBannerSubtitle => '复制超过同步上限时，在窗口右上角提醒。';

  @override
  String get queueBannerGoToConfirm => '前往确认';

  @override
  String get queueBannerLater => '稍后';

  @override
  String queueBannerBody(String name, String size) {
    return '$name 超过同步上限（$size）';
  }

  @override
  String get settingsGlassBackgroundLabel => '背景';

  @override
  String get glassPresetDawn => '晨光';

  @override
  String get glassPresetTundra => '苔原';

  @override
  String get glassPresetDusk => '暮色';

  @override
  String get glassPresetInk => '墨色';
}
