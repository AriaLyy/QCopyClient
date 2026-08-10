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
}
