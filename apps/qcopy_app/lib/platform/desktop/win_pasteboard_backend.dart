/// Win32 clipboard backend via FFI (T-41 / D-F01, Windows arm).
///
/// Implements [PasteboardBackend] directly against user32/kernel32 — no
/// MethodChannel, no native C++ runner code. Change detection uses
/// `GetClipboardSequenceNumber` (readable without opening the clipboard),
/// which maps 1:1 to the NSPasteboard changeCount contract that
/// [PollingClipboard] polls.
///
/// Read priority is decided by [PollingClipboard] (text > image > file); this
/// class only exposes raw per-format snapshots:
///   - text        → CF_UNICODETEXT
///   - imageBytes  → registered "PNG" format, else CF_DIB re-encoded to PNG
///   - filePath    → CF_HDROP (first path of the DROPFILES list)
///
/// OpenClipboard can transiently fail while another process holds the
/// clipboard; reads retry with a short bounded backoff. All FFI stays inside
/// this class — the rest of the app keeps depending on the abstract backend.
library;

import 'dart:ffi';
import 'dart:io' show sleep;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:image/image.dart' as img;
import 'package:win32/win32.dart';

import 'pasteboard_backend.dart';

/// Production Windows pasteboard backend (Win32 FFI).
class WinPasteboardBackend implements PasteboardBackend {
  /// Creates the backend. All state lives in the OS clipboard.
  const WinPasteboardBackend();

  static const int _maxOpenRetries = 10;
  static const int _openRetryDelayMs = 10;

  /// Registered "PNG" clipboard format (0 = not registered this session).
  static final int _pngFormat = _registerPngFormat();

  static int _registerPngFormat() {
    final name = 'PNG'.toNativeUtf16();
    final format = RegisterClipboardFormat(name);
    calloc.free(name);
    return format;
  }

  @override
  int get changeCount => GetClipboardSequenceNumber();

  @override
  String? get text => _withClipboard(() {
        if (IsClipboardFormatAvailable(CLIPBOARD_FORMAT.CF_UNICODETEXT) == 0) {
          return null;
        }
        final handle = GetClipboardData(CLIPBOARD_FORMAT.CF_UNICODETEXT);
        if (handle == 0) return null;
        final ptr = GlobalLock(Pointer.fromAddress(handle));
        if (ptr == nullptr) return null;
        try {
          final value = ptr.cast<Utf16>().toDartString();
          return value.isEmpty ? null : value;
        } finally {
          GlobalUnlock(ptr);
        }
      });

  @override
  List<int>? get imageBytes => _withClipboard(() {
        // Many apps (browsers, Office) attach a ready-made "PNG" payload;
        // prefer it to avoid DIB re-encoding.
        if (_pngFormat != 0 &&
            IsClipboardFormatAvailable(_pngFormat) != 0) {
          return _readHandleBytes(GetClipboardData(_pngFormat));
        }
        if (IsClipboardFormatAvailable(CLIPBOARD_FORMAT.CF_DIB) == 0) {
          return null;
        }
        final dib = _readHandleBytes(GetClipboardData(CLIPBOARD_FORMAT.CF_DIB));
        if (dib == null) return null;
        return _dibToPng(dib);
      });

  @override
  String? get filePath => _withClipboard(() {
        if (IsClipboardFormatAvailable(CLIPBOARD_FORMAT.CF_HDROP) == 0) {
          return null;
        }
        final handle = GetClipboardData(CLIPBOARD_FORMAT.CF_HDROP);
        if (handle == 0) return null;
        final ptr = GlobalLock(Pointer.fromAddress(handle));
        if (ptr == nullptr) return null;
        try {
          final drop = ptr.cast<DROPFILES>().ref;
          final data = Pointer<Uint8>.fromAddress(ptr.address + drop.pFiles);
          // toDartString stops at the first NUL: exactly the first path.
          final path = drop.fWide != 0
              ? data.cast<Utf16>().toDartString()
              : data.cast<Utf8>().toDartString();
          return path.isEmpty ? null : path;
        } finally {
          GlobalUnlock(ptr);
        }
      });

  @override
  void writeText(String value) {
    if (!_openWithRetry()) return;
    try {
      EmptyClipboard();
      _setHandleBytes(CLIPBOARD_FORMAT.CF_UNICODETEXT, _utf16Bytes(value));
    } finally {
      CloseClipboard();
    }
  }

  /// The clipboard entries for one encoded image: the registered "PNG"
  /// payload + CF_DIB. Null when the bytes cannot be decoded — callers
  /// must then treat false as "nothing on the clipboard". Shared by
  /// [writeImage] / [writeSnapshot]: one assembly, no drift (评审 4900).
  static List<(int, Uint8List)>? _imageEntries(List<int> image) {
    final encoded = Uint8List.fromList(image);
    // Decoded by CONTENT, not by the clip's filename: cache blobs arrive
    // JPEG/WebP/GIF as often as PNG.
    final decoded = img.decodeImage(encoded);
    if (decoded == null) return null;
    final dib = dibFromImage(decoded);
    if (dib == null) return null;
    return [
      (
        _pngFormat,
        _isPng(encoded)
            ? encoded
            : Uint8List.fromList(img.encodePng(decoded)),
      ),
      (CLIPBOARD_FORMAT.CF_DIB, dib),
    ];
  }

  @override
  bool writeImage(List<int> image) {
    final entries = _imageEntries(image);
    if (entries == null) return false;
    if (!_openWithRetry()) return false;
    try {
      EmptyClipboard();
      // One logical image in two formats: the registered "PNG" keeps
      // lossless alpha for apps that prefer it (browsers, Office, QCopy
      // itself — its own reader prefers PNG), CF_DIB is what classic Win32
      // consumers (WeChat, QQ) paste.
      //
      // Partial landing (PNG without CF_DIB) still reports true: after
      // EmptyClipboard the clipboard DOES hold the picture, and false
      // promises 「剪贴板无图」 to callers deciding whether to paste
      // (评审 4892).
      var landed = false;
      for (final (format, bytes) in entries) {
        if (_setHandleBytes(format, bytes)) landed = true;
      }
      return landed;
    } finally {
      CloseClipboard();
    }
  }

  /// Restores a multi-format snapshot in ONE open/empty/set cycle.
  ///
  /// [writeText] and [writeImage] each begin with `EmptyClipboard` — they
  /// replace the WHOLE clipboard, so restoring a clipboard that carried
  /// image AND text by calling both in sequence loses the first write
  /// (issue #203 评审 4885). This variant sets every provided format inside
  /// a single cycle instead. Not part of the DIP contract — the drive E2E's
  /// clipboard-restore teardown is the caller.
  ///
  /// True when at least one format landed. A null/undecodable [png] is
  /// skipped; [text] null or empty still counts as a format (an empty
  /// CF_UNICODETEXT is the closest "cleared clipboard" approximation).
  ///
  /// Test-serving only (the drive E2E's clipboard-restore teardown) — NOT
  /// a DIP capability; production writes go through [writeText] /
  /// [writeImage] (评审 4906).
  @visibleForTesting
  bool writeSnapshot({String? text, List<int>? png}) {
    final entries = [
      ...?(png != null && png.isNotEmpty ? _imageEntries(png) : null),
      if (text != null) (CLIPBOARD_FORMAT.CF_UNICODETEXT, _utf16Bytes(text)),
    ];
    if (entries.isEmpty) return false;
    if (!_openWithRetry()) return false;
    try {
      EmptyClipboard();
      var landed = false;
      for (final (format, bytes) in entries) {
        if (_setHandleBytes(format, bytes)) landed = true;
      }
      return landed;
    } finally {
      CloseClipboard();
    }
  }

  /// UTF-16LE code units + NUL terminator (CF_UNICODETEXT payload).
  static Uint8List _utf16Bytes(String value) {
    final units = Uint16List.fromList([...value.codeUnits, 0]);
    return units.buffer.asUint8List();
  }

  static bool _isPng(Uint8List encoded) =>
      encoded.length >= 4 &&
      encoded[0] == 0x89 &&
      encoded[1] == 0x50 &&
      encoded[2] == 0x4E &&
      encoded[3] == 0x47;

  // -------------------------------------------------------------------------

  /// GlobalAllocs [bytes] and hands it to `SetClipboardData([format])`.
  ///
  /// Ownership transfers to the system on success (do NOT GlobalFree); a
  /// failed SetClipboardData keeps ownership — free the handle or it leaks
  /// forever (评审 4890).
  static bool _setHandleBytes(int format, Uint8List bytes) {
    final hMem = GlobalAlloc(
        GLOBAL_ALLOC_FLAGS.GMEM_MOVEABLE, bytes.lengthInBytes);
    if (hMem == nullptr) return false;
    final dst = GlobalLock(hMem).cast<Uint8>();
    if (dst == nullptr) {
      GlobalFree(hMem);
      return false;
    }
    try {
      dst.asTypedList(bytes.length).setAll(0, bytes);
    } finally {
      GlobalUnlock(hMem);
    }
    if (SetClipboardData(format, hMem.address) == 0) {
      GlobalFree(hMem);
      return false;
    }
    return true;
  }

  /// Encodes a decoded image as a CF_DIB payload: BITMAPINFOHEADER
  /// (BI_RGB, 32 bpp) + bottom-up BGRA rows. Public for tests ([dibToPng]
  /// is the decoder half of this roundtrip) — production goes through
  /// [writeImage] (评审 4906).
  @visibleForTesting
  static Uint8List? dibFromImage(img.Image image) => _dibFromImage(image);

  static Uint8List? _dibFromImage(img.Image image) {
    final width = image.width;
    final height = image.height;
    if (width <= 0 || height <= 0) return null;
    final bd = ByteData(40 + width * height * 4);
    bd.setUint32(0, 40, Endian.little); // biSize
    bd.setInt32(4, width, Endian.little); // biWidth
    bd.setInt32(8, height, Endian.little); // biHeight (positive → bottom-up)
    bd.setUint16(12, 1, Endian.little); // biPlanes
    bd.setUint16(14, 32, Endian.little); // biBitCount
    bd.setUint32(16, 0, Endian.little); // biCompression = BI_RGB
    bd.setUint32(20, width * height * 4, Endian.little); // biSizeImage
    // biXPelsPerMeter / biYPelsPerMeter / biClrUsed / biClrImportant stay 0.
    final pixels = bd.buffer.asUint8List(40);
    var o = 0;
    for (var y = height - 1; y >= 0; y--) {
      for (var x = 0; x < width; x++) {
        final c = image.getPixel(x, y);
        pixels[o++] = c.b.toInt();
        pixels[o++] = c.g.toInt();
        pixels[o++] = c.r.toInt();
        pixels[o++] = c.a.toInt();
      }
    }
    return bd.buffer.asUint8List();
  }

  /// Reads the full byte payload of a clipboard memory handle.
  static Uint8List? _readHandleBytes(int handle) {
    if (handle == 0) return null;
    final ptr = GlobalLock(Pointer.fromAddress(handle));
    if (ptr == nullptr) return null;
    try {
      final size = GlobalSize(Pointer.fromAddress(handle));
      if (size <= 0) return null;
      return Uint8List.fromList(ptr.cast<Uint8>().asTypedList(size));
    } finally {
      GlobalUnlock(ptr);
    }
  }

  /// Opens the clipboard, retrying while another process holds it.
  static bool _openWithRetry() {
    for (var attempt = 0; attempt < _maxOpenRetries; attempt++) {
      if (OpenClipboard(0) != 0) return true;
      sleep(const Duration(milliseconds: _openRetryDelayMs));
    }
    return false;
  }

  /// Runs a clipboard read inside an open/close pair; null on open failure.
  static T? _withClipboard<T>(T? Function() read) {
    if (!_openWithRetry()) return null;
    try {
      return read();
    } finally {
      CloseClipboard();
    }
  }

  /// Re-encodes a CF_DIB payload (BI_RGB / BI_BITFIELDS, 24/32 bpp) to PNG.
  ///
  /// Returns null for compressed or unsupported DIBs — the caller treats it
  /// as "no image" rather than an error (matches the macOS read priority).
  /// Public for tests; production callers use [imageBytes].
  static Uint8List? dibToPng(Uint8List dib) => _dibToPng(dib);

  static Uint8List? _dibToPng(Uint8List dib) {
    if (dib.lengthInBytes < 40) return null;
    final bd = ByteData.sublistView(dib);
    final headerSize = bd.getUint32(0, Endian.little);
    final width = bd.getInt32(4, Endian.little);
    final heightRaw = bd.getInt32(8, Endian.little);
    final bitCount = bd.getUint16(14, Endian.little);
    final compression = bd.getUint32(16, Endian.little);
    // BI_RGB (0) or BI_BITFIELDS (3) only; everything else is unsupported.
    if (compression != 0 && compression != 3) return null;
    if (width <= 0 || heightRaw == 0 || headerSize < 12) return null;
    if (bitCount != 24 && bitCount != 32) return null;
    final topDown = heightRaw < 0;
    final height = heightRaw.abs();
    final bpp = bitCount ~/ 8;
    final rowSize = (width * bitCount + 31) ~/ 32 * 4;

    final image = img.Image(width: width, height: height);
    for (var y = 0; y < height; y++) {
      final srcY = topDown ? y : height - 1 - y;
      final rowOff = headerSize + srcY * rowSize;
      for (var x = 0; x < width; x++) {
        final p = rowOff + x * bpp;
        if (p + bpp > dib.lengthInBytes) return null;
        final b = dib[p], g = dib[p + 1], r = dib[p + 2];
        final a = bitCount == 32 ? dib[p + 3] : 255;
        image.setPixelRgba(x, y, r, g, b, a);
      }
    }
    return Uint8List.fromList(img.encodePng(image));
  }
}
