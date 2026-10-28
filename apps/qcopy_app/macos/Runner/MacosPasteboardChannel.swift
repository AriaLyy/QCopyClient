// COMPILES-ON-MACOS: authored on a Windows host; the two compile errors that
// surfaced on the first real macOS build (FlutterViewController binaryMessenger
// access, NSPasteboard option-key type) are fixed and `flutter build macos`
// passes. The runtime manual checklist in apps/qcopy_app/README.md still
// applies before trusting any behaviour below.
//
// T-17 / D-F01: native NSPasteboard bridge for the macOS clipboard arm.
//
// Implements the SAME MethodChannel contract the Dart side expects — see
// lib/platform/desktop/macos_pasteboard_backend.dart. Channel
// `com.qcopy.desktop/pasteboard` (StandardMethodCodec):
//
//   sequenceNumber  -> Int              NSPasteboard.general.changeCount
//   readText        -> String?          string(forType: .string)
//   writeText       : String  -> Bool   clearContents + setString(.string)
//   readImage       -> Data?            PNG bytes (native .png, else TIFF re-encoded)
//   writeImage      : Data    -> Bool   PNG bytes via setData(.png)
//   readFilePaths   -> [String]?        file-URL references as POSIX paths
//   writeFilePaths  : [String] -> Bool  file-URL references for the paths
//
// Registration (MainFlutterWindow.swift, awakeFromNib):
//   MacosPasteboardChannel.register(with: flutterViewController.engine.binaryMessenger)

import AppKit
import ApplicationServices
import FlutterMacOS

final class MacosPasteboardChannel: NSObject {
  /// Channel name — must equal `kPasteboardChannelName` on the Dart side.
  static let name = "com.qcopy.desktop/pasteboard"

  private let pasteboard: NSPasteboard

  /// Injectable pasteboard (defaults to the general pasteboard); kept for
  /// possible RunnerTests, mirroring the Dart-side channel seam.
  init(pasteboard: NSPasteboard = .general) {
    self.pasteboard = pasteboard
    super.init()
  }

  /// Registers the method-call handler on [messenger]. Called once from
  /// MainFlutterWindow.awakeFromNib after the FlutterViewController exists.
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    let instance = MacosPasteboardChannel()
    channel.setMethodCallHandler { call, result in
      instance.handle(call, result: result)
    }
  }

  // MARK: - Dispatch

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "sequenceNumber":
      result(pasteboard.changeCount)
    case "readText":
      // nil on the Swift side maps to null on the Dart side (String?).
      result(pasteboard.string(forType: .string))
    case "writeText":
      guard let text = call.arguments as? String else {
        result(FlutterError(
          code: "badArguments",
          message: "writeText expects a String argument",
          details: nil
        ))
        return
      }
      pasteboard.clearContents()
      result(pasteboard.setString(text, forType: .string))
    case "readImage":
      result(readImagePng())
    case "writeImage":
      guard let data = (call.arguments as? FlutterStandardTypedData)?.data else {
        result(FlutterError(
          code: "badArguments",
          message: "writeImage expects PNG bytes (FlutterStandardTypedData)",
          details: nil
        ))
        return
      }
      pasteboard.clearContents()
      result(pasteboard.setData(data, forType: .png))
    case "readFilePaths":
      // NSPasteboard.readObjects yields NSURL instances; NSPasteboard owns the
      // option-key type (not NSURL — the struct overlay has no such member).
      // Bridging per element (`as URL`) because [NSURL] → [URL] cannot be a
      // single conditional cast (URL is a struct).
      let urls = pasteboard.readObjects(
        forClasses: [NSURL.self],
        options: [NSPasteboard.ReadingOptionKey.urlReadingFileURLsOnly: true]
      ) as? [NSURL]
      result(urls?.map { ($0 as URL).path })
    case "writeFilePaths":
      guard let paths = call.arguments as? [String] else {
        result(FlutterError(
          code: "badArguments",
          message: "writeFilePaths expects a List<String>",
          details: nil
        ))
        return
      }
      pasteboard.clearContents()
      pasteboard.writeObjects(paths.map { NSURL(fileURLWithPath: $0) })
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Image reading

  /// PNG payload of the pasteboard image: prefers a native `public.png`
  /// representation (browsers, screenshots) and falls back to re-encoding
  /// the ubiquitous TIFF representation that most macOS apps put on the
  /// pasteboard. Returns nil when the pasteboard holds no image.
  private func readImagePng() -> Data? {
    if let png = pasteboard.data(forType: .png) {
      return png
    }
    guard let tiff = pasteboard.data(forType: .tiff),
          let image = NSImage(data: tiff),
          let tiffData = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiffData) else {
      return nil
    }
    return rep.representation(using: .png, properties: [:])
  }
}

// MARK: - Global hotkey fallback (Paste 版式, 2026-10)

/// NSEvent GLOBAL keyDown monitor backing the summary strip's summon
/// shortcut (`com.qcopy.desktop/global_hotkey`).
///
/// The PRIMARY path is hotkey_manager's Carbon registration
/// (`RegisterEventHotKey` — permission-free, fires even while QCopy is
/// frontmost). On some systems that path goes silent — usually another
/// process's event tap swallowing the keystroke first — which is exactly the
/// 「⌘K 只在应用内有效」 report. This global monitor is the fallback layer for
/// those cases: it fires whenever ANOTHER app is frontmost (QCopy's own
/// keystrokes stay on the Carbon path), and it needs the macOS 「输入监控」
/// permission — the system prompts on first start().
///
/// Lives in this file on purpose: a new .swift would need a manual
/// Runner.xcodeproj registration, and this channel is registered the same
/// way (see MainFlutterWindow.awakeFromNib).
public final class MacosGlobalHotkeyChannel: NSObject {
  private static let channelName = "com.qcopy.desktop/global_hotkey"
  private static let summonKeyCode: UInt16 = 40 // kVK_ANSI_K

  private var channel: FlutterMethodChannel?
  private var monitor: Any?

  public static func register(with messenger: FlutterBinaryMessenger) {
    let instance = MacosGlobalHotkeyChannel()
    let methodChannel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    instance.channel = methodChannel
    methodChannel.setMethodCallHandler(instance.handle)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      start()
      result(true)
    case "stop":
      stop()
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start() {
    guard monitor == nil else { return }
    monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self = self,
            event.keyCode == Self.summonKeyCode,
            event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
      else { return }
      self.channel?.invokeMethod("onTrigger", arguments: nil)
    }
  }

  private func stop() {
    if let monitor = monitor {
      NSEvent.removeMonitor(monitor)
    }
    monitor = nil
  }
}

// MARK: - Auto paste to the previous frontmost app (Paste 版式, 2026-10)

/// 「选中即自动填充」：the strip remembers the app that was frontmost when it
/// was summoned, and when the user picks a text/image clip the content is
/// pasted straight back into that app — no manual ⌘V
/// (`com.qcopy.desktop/auto_paste`).
///
/// Mechanism: re-activate the saved app, wait for it to take focus, then post
/// a synthetic ⌘V. Posting keyboard events requires the macOS 「辅助功能」
/// permission — from an untrusted process the events are silently dropped, so
/// a no-op here means the user has not granted it yet (the clipboard copy
/// itself still happened; only the automatic paste is missing).
public final class MacosAutoPasteChannel: NSObject {  private static let channelName = "com.qcopy.desktop/auto_paste"
  private static let pasteKeyCode: CGKeyCode = 9 // kVK_ANSI_V

  private var channel: FlutterMethodChannel?
  private var savedApp: NSRunningApplication?

  public static func register(with messenger: FlutterBinaryMessenger) {
    let instance = MacosAutoPasteChannel()
    instance.channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    instance.channel?.setMethodCallHandler(instance.handle)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "saveFrontmost":
      savedApp = NSWorkspace.shared.frontmostApplication
      result(savedApp?.bundleIdentifier ?? NSNull())
    case "isAccessibilityTrusted":
      // Posting synthetic keystrokes needs the Accessibility (辅助功能)
      // trust; without it the paste events are dropped silently.
      result(AXIsProcessTrusted())
    case "requestAccessibility":
      // The system prompt pre-adds this app to the Accessibility list and
      // offers to open System Settings.
      let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true]
            as CFDictionary
      result(AXIsProcessTrustedWithOptions(options))
    case "openAccessibilitySettings":
      // Deep link straight to 隐私与安全性 → 辅助功能.
      if let url = URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
        NSWorkspace.shared.open(url)
      }
      result(true)
    case "writeImage":
      // 「图片填充不来」(2026-10): the Dart clipboard seam only speaks text, so
      // an image clip's payload has to reach the pasteboard here before ⌘V.
      // ONE NSPasteboardItem carrying TIFF (+ the original PNG when the source
      // already is PNG): every AppKit / Chromium paste target decodes TIFF, and
      // a single item means no app ever pastes the same picture twice.
      guard let typed = call.arguments as? FlutterStandardTypedData else {
        result(FlutterError(code: "badArguments",
                           message: "writeImage expects image bytes",
                           details: nil))
        return
      }
      let data = typed.data
      let item = NSPasteboardItem()
      var filled = 0
      if let image = NSImage(data: data), let tiff = image.tiffRepresentation {
        item.setData(Data(tiff), forType: .tiff)
        filled += 1
      }
      if data.count > 4, Array(data.prefix(4)) == [0x89, 0x50, 0x4E, 0x47] {
        item.setData(data, forType: .png)
        filled += 1
      }
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      // `writeObjects:` answers whether the item took (the SDK imports it as
      // Bool); a picture with no representation would answer false.
      let written = filled > 0 && pasteboard.writeObjects([item])
      NSLog("[qcopy][auto_paste] writeImage bytes=\(data.count) " +
            "types=\(filled) ok=\(written)")
      result(written)
    case "activateSavedAndPaste":
      // Called after the strip window has hidden itself; re-activate the
      // saved app, wait for it to take focus, then hand over ⌘V.
      let target = savedApp
      savedApp = nil
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        guard let target = target else { return }
        // From a background context a plain activate() can be refused by the
        // system — ignoring other apps is the whole point here.
        target.activate(options: .activateIgnoringOtherApps)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
          if NSWorkspace.shared.frontmostApplication != target {
            NSLog("[qcopy][auto_paste] saved app did NOT reach the front — " +
                  "synthetic ⌘V would land elsewhere")
          }
          let down = CGEvent(
            keyboardEventSource: nil,
            virtualKey: Self.pasteKeyCode,
            keyDown: true
          )
          down?.flags = .maskCommand
          down?.post(tap: .cghidEventTap)
          let up = CGEvent(
            keyboardEventSource: nil,
            virtualKey: Self.pasteKeyCode,
            keyDown: false
          )
          up?.flags = .maskCommand
          up?.post(tap: .cghidEventTap)
          NSLog("[qcopy][auto_paste] posted ⌘V (needs 辅助功能 trust to land)")
        }
      }
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
