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
  String get settingsScaffoldBody => '设置项将在后续版本开放';

  @override
  String get pairingTitle => '扫码配对';

  @override
  String get pairingBody => '与 QCopy 中枢完成配对，即可同步剪贴板与文件';

  @override
  String get pairingManualEntry => '手动输入';

  @override
  String get pairingManualTitle => '手动输入';

  @override
  String get pairingManualBody => '输入中枢地址与一次性验证码完成配对';

  @override
  String get revokedTitle => '设备已移除';

  @override
  String get revokedBody => '此设备已被中枢移除，需要重新配对后继续使用';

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
}
