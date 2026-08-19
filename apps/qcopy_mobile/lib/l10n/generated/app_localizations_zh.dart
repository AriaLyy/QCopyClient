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
}
