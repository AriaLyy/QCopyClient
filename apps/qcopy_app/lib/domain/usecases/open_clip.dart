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
    final file = await _fileFor(filename);
    await file.writeAsBytes(bytes, flush: true);
    return _launch(file.path, filename, bytes.length);
  }

  /// Opens a clip already on disk (a completed download) under its real name.
  Future<bool> openLocalFile(String sourcePath,
      {required String filename}) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      _log?.call('source not on disk: $sourcePath');
      return false;
    }
    final file = await _fileFor(filename);
    await source.copy(file.path);
    return _launch(file.path, filename, await source.length());
  }

  Future<bool> _launch(String path, String filename, int size) async {
    final ok = await _opener.open(path);
    _log?.call('${ok ? 'opened' : 'REFUSED'} $filename ($size B) → $path');
    return ok;
  }

  Future<File> _fileFor(String filename) async {
    final base = await _resolveBaseDir();
    final dir = Directory('${base.path}/$dirName');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/${sanitizeFilename(filename)}');
  }

  /// Strips any path from [raw] (the payload is hub-supplied text) and keeps
  /// a usable name so the OS can resolve a viewer by extension.
  static String sanitizeFilename(String raw) {
    var name = raw.split(RegExp(r'[\\/]')).last.trim();
    name = name.replaceAll(RegExp(r'[:*?"<>|]'), '_');
    if (name.isEmpty) name = 'file';
    return name.length > 120 ? name.substring(name.length - 120) : name;
  }
}
