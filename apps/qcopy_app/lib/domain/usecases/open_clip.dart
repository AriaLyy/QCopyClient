/// Opens a chat clip with the system's default application.
///
/// Every local cache here is content-addressed (`qcopy_previews/<hash>`,
/// `qcopy_downloads/<storageKey>`), but the OS picks its viewer by FILE
/// EXTENSION — so opening means materialising a copy under the clip's
/// original filename first, then handing that path to [FileOpener].
///
/// Pure Dart: the base directory is injected (tests use a temp dir).
library;

import 'dart:io';

import 'package:qcopy_app/domain/seams/file_opener.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';

/// Resolves the directory the open-copies live under.
typedef OpenDirResolver = Future<Directory> Function();

/// Materialise-then-open use case.
class OpenClip {
  /// Creates the use case.
  OpenClip({
    required FileOpener opener,
    required OpenDirResolver resolveBaseDir,
    void Function(String message)? onLog,
  })  : _opener = opener,
        _resolveBaseDir = resolveBaseDir,
        _log = onLog;

  /// Subdirectory of the app support dir holding openable copies.
  static const String dirName = 'qcopy_open';

  final FileOpener _opener;
  final OpenDirResolver _resolveBaseDir;
  final void Function(String message)? _log;

  /// Opens a clip from in-memory bytes (image previews, inline payloads).
  Future<bool> openBytes(List<int> bytes, {required String filename}) async {
    if (bytes.isEmpty) return false;
    final path = await materialiseBytes(bytes, filename: filename);
    return _launch(path, filename, bytes.length);
  }

  /// Writes [bytes] under [filename] and returns the on-disk path.
  ///
  /// The standalone step the save-as flow needs: a clip whose content lives in
  /// its payload (a text clip — no blob was ever downloaded) still has to
  /// become a real file before the system save dialog can copy it.
  Future<String> materialiseBytes(List<int> bytes, {
    required String filename,
    String? folder,
  }) async {
    final effective = ensureFilenameExtension(filename, headerBytes: bytes);
    final file = await _fileFor(effective, folder: folder);
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  /// Opens a clip already on disk (a completed download) under its real name.
  Future<bool> openLocalFile(String sourcePath,
      {required String filename}) async {
    final path = await materialise(sourcePath, filename: filename);
    if (path == null) return false;
    return _launch(path, filename, await File(path).length());
  }

  /// Copies the cache entry at [sourcePath] under the clip's original
  /// [filename] and returns the copy's path (null when the source is gone).
  ///
  /// The open flow needs this to give the OS an extension to resolve a viewer
  /// by; the near-field share flow needs it for the same reason — the
  /// receiving device shows and types the file by its name, and a
  /// content-addressed cache blob has none.
  ///
  /// [folder] parks the copy in its own subdirectory. Two clips can legitimately
  /// carry the same filename (the same-named file from two devices), and a
  /// share that lands while another is in flight must not hand over the OTHER
  /// clip's bytes under this one's name. Only the basename reaches the
  /// receiving device, so the subdirectory costs the receiver nothing.
  Future<String?> materialise(String sourcePath,
      {required String filename, String? folder}) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      _log?.call('source not on disk: $sourcePath');
      return null;
    }
    final header = readFileHeaderBytesSync(sourcePath);
    final effective = ensureFilenameExtension(filename, headerBytes: header);
    final file = await _fileFor(effective, folder: folder);
    await source.copy(file.path);
    return file.path;
  }

  Future<bool> _launch(String path, String filename, int size) async {
    final ok = await _opener.open(path);
    _log?.call('${ok ? 'opened' : 'REFUSED'} $filename ($size B) → $path');
    return ok;
  }

  Future<File> _fileFor(String filename, {String? folder}) async {
    final base = await _resolveBaseDir();
    final sub = folder == null ? '' : '/${sanitizeFilename(folder)}';
    final dir = Directory('${base.path}/$dirName$sub');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/${sanitizeFilename(filename)}');
  }

  /// Strips any path from [raw] (the payload is hub-supplied text) and keeps
  /// a usable name so the OS can resolve a viewer by extension.
  static String sanitizeFilename(String raw) {
    var name = raw.split(RegExp(r'[\\/]')).last.trim();
    name = name.replaceAll(RegExp(r'[:*?"<>|\x00-\x1f]'), '_');
    // "." / ".." survive the split and would resolve to a DIRECTORY, which the
    // copy then fails on.
    if (name.isEmpty || name == '.' || name == '..') name = 'file';
    return name.length > 120 ? name.substring(name.length - 120) : name;
  }
}
