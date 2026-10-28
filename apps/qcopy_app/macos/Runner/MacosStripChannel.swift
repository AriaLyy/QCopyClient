/// The ⌘K strip's atomic staging snapshot (2026-10).
///
/// 用户两次报告「快捷键召唤时闪一下主页」：主窗可见时，Dart 侧从
/// `saveFrontmost` → `isVisible` → `hide` 要串三个 await，每一个都是一个
/// platform round trip —— 窗口就以主页形态多晾几帧。这条 channel 把
/// 「记录窗口可见性 + 立刻隐藏」收进一次调用、在主线程同步完成；后续的
/// 改框 / 显示仍在 Dart（窗口已藏，怎么等都不闪）。
///
/// 前台应用的记忆（auto_paste 的 saveFrontmost）在藏后由 Dart 补记：藏掉
/// 自己若令前台易主，那个「新前台」本就是召唤者的注意力去向。
///
/// Channel: `com.qcopy.desktop/strip`, method `hideAndSnapshot` →
/// `{wasVisible: Bool}`.
import Cocoa
import FlutterMacOS

public final class MacosStripChannel: NSObject {
  private static let channelName = "com.qcopy.desktop/strip"

  private var channel: FlutterMethodChannel?
  private weak var window: NSWindow?

  public static func register(
    with messenger: FlutterBinaryMessenger,
    window: NSWindow
  ) {
    let instance = MacosStripChannel()
    instance.window = window
    instance.channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    instance.channel?.setMethodCallHandler(instance.handle)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "hideAndSnapshot":
      DispatchQueue.main.async {
        let wasVisible = self.window?.isVisible ?? false
        if wasVisible {
          // orderOut keeps the frame — restore() puts it back later.
          self.window?.orderOut(nil)
        }
        result(["wasVisible": wasVisible])
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
