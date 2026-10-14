/// Windows opener through the real system API: `ShellExecuteW("open")`.
///
/// `open_filex` handles Windows by spawning `cmd /c start <path>`, which
/// mangles names with spaces or non-ASCII characters (typical for copied
/// screenshots / Chinese filenames) and can report success without launching
/// anything. ShellExecute resolves the user's registered handler directly and
/// returns a truthful result (>32 means launched).
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:qcopy_app/domain/seams/file_opener.dart';
import 'package:win32/win32.dart';

/// SW_SHOWNORMAL (win32 `SHOW_WINDOW_CMD`); inlined to avoid the package's
/// deprecated top-level constant.
const int _swShowNormal = 1;

/// ShellExecute-backed [FileOpener] (Windows arm).
class WindowsShellOpener implements FileOpener {
  /// Creates the opener.
  const WindowsShellOpener();

  @override
  Future<bool> open(String path) async {
    final operation = 'open'.toNativeUtf16();
    final file = path.toNativeUtf16();
    try {
      final code = ShellExecute(
          0, operation, file, nullptr, nullptr, _swShowNormal);
      return code > 32;
    } on Object {
      // Missing shell32 binding / FFI failure: report refusal, never crash.
      return false;
    } finally {
      calloc.free(operation);
      calloc.free(file);
    }
  }
}
