/// Dock-icon visibility for the resident app (2026-10).
///
/// 常驻语义：窗口全部隐藏时（⌘K 条收起、✕ 收进托盘），App 不该继续占着
/// Dock —— `NSApplication.setActivationPolicy(.accessory)` 让它从 Dock 和
/// cmd-tab 里消失，菜单栏托盘成为唯一的常驻入口；任何一次真正的窗口唤起
/// （托盘打开 聊天/文件/设置）都先切回 `.regular` 再 show，激活行为与普通
/// App 一致。AppDelegate 的 reopen/activate 路径也会自行恢复 `.regular`，
/// 那条路不经过 Dart。
///
/// Channel: `com.qcopy.desktop/dock`, method `setVisible {visible: Bool}`.
import Cocoa
import FlutterMacOS

public final class MacosDockChannel: NSObject {
  private static let channelName = "com.qcopy.desktop/dock"

  private var channel: FlutterMethodChannel?

  public static func register(with messenger: FlutterBinaryMessenger) {
    let instance = MacosDockChannel()
    instance.channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    instance.channel?.setMethodCallHandler(instance.handle)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "setVisible":
      let visible = (call.arguments as? [String: Any])?["visible"] as? Bool ?? true
      // .accessory: no Dock icon, no cmd-tab; the app keeps running and its
      // windows keep working — exactly the tray-resident state.
      NSApp.setActivationPolicy(visible ? .regular : .accessory)
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
