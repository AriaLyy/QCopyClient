/// 登录项静默启动 (2026-12 用户报告「开机启动时弹出窗口，只要后台静默
/// 启动到托盘」)。
///
/// 开机自启项以前只登记可执行文件路径，进程分不清「用户手动打开」与
/// 「登录项拉起」——而两端 runner 都在启动时把主窗口带上屏（Windows:
/// `flutter_window.cpp` 的首帧回调 `Show()`；macOS: storyboard 的
/// Visible At Launch），于是每次开机都弹窗，用户只能再手动关一次
/// （2026-12-04 开机日志：`boot.window.diag visible=false` 之后 160ms 即
/// `window.event show`，其间没有任何 `window.intent`）。
///
/// 现在自启项的启动命令多带一个开关 [kAutostartLaunchSwitch]：
///
/// * runner 见到它就不显示主窗 —— 常驻应用静默启动到托盘；
/// * Dart 见到它进入 [LoginLaunchSession.silent]：应用自己发起的窗口唤起
///   （KICKED → 配对引导，`WindowIntent.automatic`）不再把窗口带上屏，
///   直到用户真正召唤过一次。
///
/// 用户手动打开（无开关）的行为完全不变。旧版本写下的自启项由
/// `ensureCurrentCommand` 在启动时补上开关——但只升级本来就是这个可执行
/// 文件的条目（见 [isLegacyEntryFor]），自启关着则不动。
library;

/// 登录项启动命令携带的开关。三处必须逐字一致：这里（写入 + 识别）、
/// `windows/runner/flutter_window.cpp`（跳过首帧显示）、
/// `macos/Runner/AppDelegate.swift`（收起登录启动的窗口）。
const String kAutostartLaunchSwitch = '--autostart';

/// 进程参数里是否带登录项开关（整参数匹配）。
bool launchedAtLogin(List<String> arguments) =>
    arguments.contains(kAutostartLaunchSwitch);

/// Windows Run 键登记的启动命令。
///
/// 路径一律加引号：Run 值按 `CommandLineToArgvW` 的规则切分，路径里有
/// 空格又不带引号时，Windows 会去启动前半截路径。
String loginRunCommand(String executablePath) =>
    '"$executablePath" $kAutostartLaunchSwitch';

/// 登记的 Run 值是不是「当前这个 exe」的旧写法（只有裸路径、没有开关）。
///
/// 自愈只升级本来就是这个可执行文件的条目。另一个构建（`flutter run` 的
/// 调试产物、便携副本）跑起来时，当前 exe 是它自己——不能把登录项改写成
/// 它，否则下次开机起的就是调试版。
bool isLegacyEntryFor(String registered, String executablePath) {
  var value = registered.trim();
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    value = value.substring(1, value.length - 1);
  }
  // Windows 路径不分大小写。
  return value.toLowerCase() == executablePath.toLowerCase();
}

/// 这次进程是否处于「登录项静默启动」，以及静默是否已经结束。
///
/// 静默只维持到用户第一次召唤窗口（托盘、快捷键、通知点击）为止——之后
/// 应用自动打开窗口的老行为（AC-T19-4：被移除后 toast + 配对页）照旧。
class LoginLaunchSession {
  bool _silent = false;

  /// 自动发起的窗口唤起是否该被按住（不把隐藏的窗口带上屏）。
  bool get silent => _silent;

  /// 登录项拉起的进程在启动时调用一次。
  void beginSilentStart() {
    _silent = true;
  }

  /// 用户召唤过窗口之后调用；没静默过时是无操作。
  void endSilentStart() {
    _silent = false;
  }
}

/// App-wide session（main.dart 开启，窗口壳在用户召唤时结束）。
final LoginLaunchSession loginLaunchSession = LoginLaunchSession();
