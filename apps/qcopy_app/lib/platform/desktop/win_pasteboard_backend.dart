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
    // UTF-16LE code units + NUL terminator.
    final units = Uint16List.fromList([...value.codeUnits, 0]);
    if (!_openWithRetry()) return;
    try {
      EmptyClipboard();
      final hMem = GlobalAlloc(GLOBAL_ALLOC_FLAGS.GMEM_MOVEABLE,
          units.lengthInBytes);
      if (hMem == nullptr) return;
      final dst = GlobalLock(hMem).cast<Uint16>();
      if (dst == nullptr) {
        GlobalFree(hMem);
        return;
      }
      try {
        dst.asTypedList(units.length).setAll(0, units);
      } finally {
        GlobalUnlock(hMem);
      }
      // Ownership transfers to the system; do NOT GlobalFree on success.
      SetClipboardData(CLIPBOARD_FORMAT.CF_UNICODETEXT, hMem.address);
    } finally {
      CloseClipboard();
    }
  }

  // -------------------------------------------------------------------------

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
