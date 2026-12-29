/// Darwin clipboard backend via Objective-C runtime FFI (D-F01, macOS arm).
///
/// Implements [PasteboardBackend] directly against AppKit's `NSPasteboard`
/// through `libobjc` — no MethodChannel and no runner-side Swift/ObjC, which
/// is the same shape the Windows arm chose with Win32 FFI
/// ([WinPasteboardBackend]). The [PasteboardBackend] contract is synchronous
/// ([PollingClipboard] reads `changeCount` on every timer tick), and a
/// MethodChannel round-trip is asynchronous, so FFI is the only seam that
/// satisfies it without changing the kernel [ClipboardInterface].
///
/// Read priority is decided by [PollingClipboard] (text > image > file); this
/// class only exposes raw per-type snapshots:
///   - text        → `public.utf8-plain-text`
///   - imageBytes  → `public.png`, else `public.tiff` re-encoded to PNG
///   - filePath    → `public.file-url` (first reference, percent-decoded)
///
/// Every call runs inside an explicit autorelease pool
/// (`objc_autoreleasePoolPush`/`Pop`): Flutter's Dart UI isolate is not the
/// AppKit main thread, so no enclosing `@autoreleasepool` exists to drain the
/// autoreleased `NSString`/`NSData` objects the reads produce. Objects that
/// leave the pool alive (cached classes and selectors) are runtime-owned, not
/// autoreleased, and are safe to keep for the process lifetime.
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;

import 'pasteboard_backend.dart';

// ---------------------------------------------------------------------------
// libobjc / Foundation bindings
//
// Top-level finals are lazily initialized, so a non-Darwin host never resolves
// symbols it does not have: the backend is only constructed behind the macOS
// dispatch arm, and unit tests that inject a double never touch these.
// ---------------------------------------------------------------------------

/// Opens [path], falling back to the process image when the loader refuses.
DynamicLibrary _openLibrary(String path) {
  try {
    return DynamicLibrary.open(path);
  } on Object {
    return DynamicLibrary.process();
  }
}

/// The Objective-C messaging runtime.
///
/// Opened by path rather than through `DynamicLibrary.process()` so the
/// symbols resolve in a `flutter test` host too — `flutter_tester` does not
/// link AppKit, and a process-image lookup there would find nothing.
final DynamicLibrary _objc = _openLibrary('/usr/lib/libobjc.A.dylib');

/// AppKit, loaded on demand for `NSPasteboard`.
///
/// The Flutter macOS runner already links it, so `objc_getClass` resolves on
/// the first try in production; this only matters on a test host.
void _loadAppKit() =>
    _openLibrary('/System/Library/Frameworks/AppKit.framework/AppKit');

/// `void *objc_getClass(const char *name)` — the class object, or null.
final _objcGetClass = _objc
    .lookupFunction<Pointer<Void> Function(Pointer<Utf8>),
        Pointer<Void> Function(Pointer<Utf8>)>('objc_getClass');

/// `SEL sel_registerName(const char *str)` — interned, process-lifetime.
final _selRegisterName = _objc
    .lookupFunction<Pointer<Void> Function(Pointer<Utf8>),
        Pointer<Void> Function(Pointer<Utf8>)>('sel_registerName');

/// `void *objc_autoreleasePoolPush(void)`.
final _poolPush = _objc
    .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'objc_autoreleasePoolPush');

/// `void objc_autoreleasePoolPop(void *)`.
final _poolPop = _objc
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
        'objc_autoreleasePoolPop');

/// The six `objc_msgSend` shapes this file messages, declared as fixed-arity
/// (non-variadic) signatures: every argument and result here is a pointer, a
/// word-sized integer or a byte, which is exactly the case where the variadic
/// and fixed-arity ABI agree on both arm64 and x86_64.
final _sendObject0 = _objc.lookupFunction<
    Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
    Pointer<Void> Function(Pointer<Void>, Pointer<Void>)>('objc_msgSend');

final _sendObject1 = _objc.lookupFunction<
    Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Void>),
    Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)>(
    'objc_msgSend');

final _sendCStringArg = _objc.lookupFunction<
    Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Char>),
    Pointer<Void> Function(
        Pointer<Void>, Pointer<Void>, Pointer<Char>)>('objc_msgSend');

final _sendInt0 = _objc.lookupFunction<
    Long Function(Pointer<Void>, Pointer<Void>),
    int Function(Pointer<Void>, Pointer<Void>)>('objc_msgSend');

final _sendInt1 = _objc.lookupFunction<
    Long Function(Pointer<Void>, Pointer<Void>, Pointer<Void>),
    int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>)>('objc_msgSend');

final _sendBool0 = _objc.lookupFunction<
    UnsignedChar Function(Pointer<Void>, Pointer<Void>),
    int Function(Pointer<Void>, Pointer<Void>)>('objc_msgSend');

Pointer<Void> _lookupClass(String name) {
  final c = name.toNativeUtf8();
  try {
    var result = _objcGetClass(c);
    if (result == nullptr) {
      _loadAppKit();
      result = _objcGetClass(c);
    }
    return result;
  } finally {
    calloc.free(c);
  }
}

Pointer<Void> _lookupSelector(String name) {
  final c = name.toNativeUtf8();
  try {
    return _selRegisterName(c);
  } finally {
    calloc.free(c);
  }
}

/// macOS [PasteboardBackend] production implementation (`NSPasteboard.general`).
class DarwinPasteboardBackend implements PasteboardBackend {
  /// Creates the backend. All state lives in the system pasteboard.
  const DarwinPasteboardBackend();

  // NSPasteboard type identifiers (UTIs; the NSString constants are these).
  static const String _typeString = 'public.utf8-plain-text';
  static const String _typePng = 'public.png';
  static const String _typeTiff = 'public.tiff';
  static const String _typeFileUrl = 'public.file-url';

  // Classes and selectors: runtime-owned, safe to cache for the process life.
  static final Pointer<Void> _pasteboardClass = _lookupClass('NSPasteboard');
  static final Pointer<Void> _stringClass = _lookupClass('NSString');
  static final Pointer<Void> _arrayClass = _lookupClass('NSArray');

  static final Pointer<Void> _selGeneral = _lookupSelector('generalPasteboard');
  static final Pointer<Void> _selChangeCount = _lookupSelector('changeCount');
  static final Pointer<Void> _selStringForType =
      _lookupSelector('stringForType:');
  static final Pointer<Void> _selDataForType = _lookupSelector('dataForType:');
  static final Pointer<Void> _selUTF8String = _lookupSelector('UTF8String');
  static final Pointer<Void> _selLength = _lookupSelector('length');
  static final Pointer<Void> _selBytes = _lookupSelector('bytes');
  static final Pointer<Void> _selClearContents = _lookupSelector('clearContents');
  static final Pointer<Void> _selWriteObjects = _lookupSelector('writeObjects:');
  static final Pointer<Void> _selStringWithUtf8 =
      _lookupSelector('stringWithUTF8String:');
  static final Pointer<Void> _selArrayWithObject =
      _lookupSelector('arrayWithObject:');

  @override
  int get changeCount =>
      _read((pasteboard) => _sendInt0(pasteboard, _selChangeCount)) ?? 0;

  @override
  String? get text => _read((pasteboard) => _stringForType(pasteboard, _typeString));

  @override
  List<int>? get imageBytes => _read((pasteboard) {
        // A ready-made PNG payload avoids the TIFF re-encode entirely; most
        // macOS senders (screenshots included) offer TIFF only.
        final png = _dataForType(pasteboard, _typePng);
        if (png != null) return png;
        final tiff = _dataForType(pasteboard, _typeTiff);
        if (tiff == null) return null;
        return tiffToPng(tiff);
      });

  @override
  String? get filePath => _read((pasteboard) {
        final url = _stringForType(pasteboard, _typeFileUrl);
        if (url == null || url.isEmpty) return null;
        return fileUrlToPath(url);
      });

  @override
  void writeText(String value) {
    final pool = _poolPush();
    try {
      final pasteboard = _sendObject0(_pasteboardClass, _selGeneral);
      if (pasteboard == nullptr) return;
      _sendBool0(pasteboard, _selClearContents);
      final string = _nsString(value);
      if (string == nullptr) return;
      // NSString conforms to NSPasteboardWriting; the array wrapper is what
      // writeObjects: accepts. Its NSInteger result is the item count.
      final objects = _sendObject1(_arrayClass, _selArrayWithObject, string);
      if (objects == nullptr) return;
      _sendInt1(pasteboard, _selWriteObjects, objects);
    } finally {
      _poolPop(pool);
    }
  }

  @override
  bool writeImage(List<int> image) => false; // NSPasteboard image writes ride
  // the AutoPaste channel arm (`writeImage`) on this host — this FFI seam
  // never needs the payload, so it answers the contract's "no arm" default.

  // -------------------------------------------------------------------------
  // Internals
  // -------------------------------------------------------------------------

  /// Runs [body] against `NSPasteboard.general` inside an autorelease pool.
  ///
  /// Returns null when the pasteboard is unavailable. Values produced by
  /// [body] must be copied to Dart (String / Uint8List) before returning —
  /// ObjC pointers handed back here would dangle once the pool drains.
  T? _read<T>(T? Function(Pointer<Void> pasteboard) body) {
    final pool = _poolPush();
    try {
      final pasteboard = _sendObject0(_pasteboardClass, _selGeneral);
      if (pasteboard == nullptr) return null;
      return body(pasteboard);
    } finally {
      _poolPop(pool);
    }
  }

  /// `stringForType:` → Dart String, or null when the type is absent.
  String? _stringForType(Pointer<Void> pasteboard, String type) {
    final typeString = _nsString(type);
    if (typeString == nullptr) return null;
    final value = _sendObject1(pasteboard, _selStringForType, typeString);
    if (value == nullptr) return null;
    return _dartString(value);
  }

  /// `dataForType:` → copied bytes, or null when the type is absent/empty.
  Uint8List? _dataForType(Pointer<Void> pasteboard, String type) {
    final typeString = _nsString(type);
    if (typeString == nullptr) return null;
    final data = _sendObject1(pasteboard, _selDataForType, typeString);
    if (data == nullptr) return null;
    final length = _sendInt0(data, _selLength);
    if (length <= 0) return null;
    final bytes = _sendObject0(data, _selBytes).cast<Uint8>();
    if (bytes == nullptr) return null;
    return Uint8List.fromList(bytes.asTypedList(length));
  }

  /// `+ [NSString stringWithUTF8String:]` — copies the buffer, so the native
  /// UTF-8 allocation is freed immediately.
  Pointer<Void> _nsString(String value) {
    final utf = value.toNativeUtf8();
    try {
      return _sendCStringArg(_stringClass, _selStringWithUtf8, utf.cast());
    } finally {
      calloc.free(utf);
    }
  }

  /// `-(const char *)UTF8String` → Dart String.
  ///
  /// Returns null for strings that are not UTF-8 encodable (unpaired
  /// surrogates), which the caller treats as "no content of this type".
  String? _dartString(Pointer<Void> nsString) {
    final utf8 = _sendObject0(nsString, _selUTF8String).cast<Utf8>();
    if (utf8 == nullptr) return null;
    final value = utf8.toDartString();
    return value.isEmpty ? null : value;
  }

  /// Turns a `file://` pasteboard URL into a filesystem path.
  ///
  /// Percent-decodes the path and keeps a bare path untouched, so a sender
  /// that wrote a plain string instead of a URL still resolves. A URL that
  /// addresses another machine (`file://nas/share.txt`) has no local path —
  /// reported as absent rather than as a broken one. Public for tests;
  /// production callers use [filePath].
  static String? fileUrlToPath(String url) {
    if (url.isEmpty) return null;
    if (!url.startsWith('file://')) return url;
    try {
      final uri = Uri.parse(url);
      final String? path;
      if (uri.host.isEmpty) {
        // POSIX semantics are fixed here: this backend only ever runs on
        // macOS, and Uri.toFilePath() would apply the HOST platform's
        // separators — which corrupts the path when the pure-Dart helper is
        // exercised on a Windows/Linux test machine.
        path = Uri.decodeFull(uri.path);
      } else {
        // Some senders write the localhost form, which toFilePath refuses
        // even though it does address a local path.
        path = uri.host == 'localhost' ? Uri.decodeFull(uri.path) : null;
      }
      return (path == null || path.isEmpty) ? null : path;
    } on Object {
      return null;
    }
  }

  /// Re-encodes an NSPasteboard TIFF payload to PNG.
  ///
  /// Returns null for a TIFF the decoder rejects (e.g. a compression the
  /// `image` package does not implement) — the caller reports "no image"
  /// rather than failing the read, matching the Windows DIB behaviour.
  /// Public for tests; production callers use [imageBytes].
  static Uint8List? tiffToPng(Uint8List tiff) {
    try {
      final decoded = img.decodeTiff(tiff);
      if (decoded == null) return null;
      return Uint8List.fromList(img.encodePng(decoded));
    } on Object {
      return null;
    }
  }
}
