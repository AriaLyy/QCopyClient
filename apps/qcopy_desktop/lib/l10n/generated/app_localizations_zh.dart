import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'QCopy';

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
  String get trayMenuRepairPairing => '重新配对…';

  @override
  String get trayMenuQuit => '退出 QCopy';

  @override
  String get trayKickedToast => '此设备已被吊销';

  @override
  String get historySearchHint => '搜索剪贴板…';

  @override
  String get historyPinnedSection => '已置顶';

  @override
  String get historyRecentSection => '近期';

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
  String get historyPinTooltip => '置顶';

  @override
  String get historyUnpinTooltip => '取消置顶';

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
  String get settingsTitle => 'QCopy 设置';

  @override
  String get settingsHubSection => '中枢';

  @override
  String get settingsHostLabel => '主机地址';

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
  String get settingsFingerprintSection => '指纹与信任';

  @override
  String get settingsFingerprintLabel => '当前信任指纹(前 8 字节):';

  @override
  String get settingsFingerprintNone => '尚未配对，无法显示指纹';

  @override
  String get settingsStartPairing => '开始配对';

  @override
  String get settingsRePair => '重新配对…';

  @override
  String get settingsRePairConfirmTitle => '与中枢重新配对？';

  @override
  String get settingsRePairConfirmBody => '此操作将清除当前信任并启动新的配对流程。用于指纹变化、私钥损坏或更换中枢时。是否继续？';

  @override
  String get settingsRePairConfirmButton => '重新配对';

  @override
  String get settingsCancel => '取消';

  @override
  String get settingsGeneralSection => '通用';

  @override
  String get settingsAutostart => '登录时自动启动 QCopy';

  @override
  String get settingsThemeLabel => '主题';

  @override
  String get settingsThemeSystem => '随系统';

  @override
  String get settingsThemeLight => '浅色';

  @override
  String get settingsThemeDark => '深色';

  @override
  String get settingsFingerprintWarning => '检测到中枢指纹变化，可能是迁移或劫持，已拒绝连接。';

  @override
  String get settingsCopyFingerprint => '复制';

  @override
  String get settingsFingerprintCopied => '指纹已复制';

  @override
  String settingsStatusOnlineDevice(String device) {
    return '已连接 · $device';
  }

  @override
  String get pairingGuideTitle => '配对引导';

  @override
  String get pairingGuideStepDiscovery => '发现';

  @override
  String get pairingGuideStepAddress => '地址';

  @override
  String get pairingGuideStepFingerprint => '指纹';

  @override
  String get pairingGuideStepCode => '配对码';

  @override
  String get pairingGuideStepHandshake => '握手';

  @override
  String get pairingGuideSearching => '正在搜索局域网…';

  @override
  String get pairingGuideNoHubFound => '未在同一局域网发现中枢';

  @override
  String get pairingGuideManualInput => '手动输入地址';

  @override
  String get pairingGuideManualInputHint => '跨网或隔离环境请手动输入地址';

  @override
  String get pairingGuideSelectHub => '选择 QCopy 中枢';

  @override
  String get pairingGuideEnterAddress => '输入中枢地址';

  @override
  String get pairingGuideHostHint => '192.168.1.10:8443';

  @override
  String get pairingGuidePairingIdLabel => '配对 ID';

  @override
  String get pairingGuidePairingIdHint => '从仪表板复制';

  @override
  String get pairingGuideEnsureInvite => '请确保仪表板已生成配对邀请';

  @override
  String get pairingGuideHostError => '请输入合法的地址，如 192.168.1.10:8443';

  @override
  String get pairingGuidePairingIdError => '请输入仪表板上的配对 ID';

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
  String get pairingGuideServerFingerprint => '中枢指纹(前 8 字节):';

  @override
  String get pairingGuideFingerprintInstruction => '请前往仪表板「设备管理」核对显示的指纹前 8 字节是否一致';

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
  String get pairingGuideEnterTotp => '输入配对码';

  @override
  String get pairingGuideTotpLabel => '仪表板显示的 6 位配对码(每 30s 更新):';

  @override
  String pairingGuideTotpRefreshIn(int seconds) {
    return '配对码 ${seconds}s 后刷新';
  }

  @override
  String get pairingGuideTotpExpiringSoon => '即将刷新…';

  @override
  String get pairingGuideTotpRefreshed => '配对码已刷新，请重新输入';

  @override
  String get pairingGuideStartPairing => '开始配对';

  @override
  String get pairingGuideHandshaking => '正在与中枢握手…';

  @override
  String get pairingGuideSpake2Status => 'SPAKE2 握手 · 验证配对码与签名';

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
  String get pairingGuideFailUsed => '邀请已用或过期, 请在仪表板重新生成';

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
  String get pairingGuideRetryTotp => '返回配对码';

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
    return '已置顶 ($count)';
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
  String get fileListButtonCancel => '取消';

  @override
  String get fileListButtonOpen => '打开';

  @override
  String get fileListButtonRetry => '重试';

  @override
  String get fileListButtonPin => '置顶';

  @override
  String get fileListButtonUnpin => '取消置顶';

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
}
