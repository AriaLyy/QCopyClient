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

import Cocoa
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
