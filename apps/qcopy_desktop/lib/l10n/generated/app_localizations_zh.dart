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
}
