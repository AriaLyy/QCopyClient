/// T-35: fixed app-sandbox download cache (A13) — the on-disk half of the
/// lazy-download pipeline.
///
/// Content-addressed layout under one directory of the app sandbox:
/// `pathFor(key)` is the FINAL, verified cache entry; interrupted transfers
/// stage in `<final>.part` so a later attempt can resume from the partial
/// byte offset (AC-T35-5) instead of restarting from zero.
///
/// Lifecycle contract (task interface):
/// * [pathFor] — final path for [storageKey]; ensures the directory exists.
/// * [has] — true only when the FINAL entry exists (a lone `.part` file is
///   an interrupted transfer, never a cache hit).
/// * [record] — promotes `.part` → final; called by the download service
///   AFTER sha256 verification succeeded (AC-T35-3).
/// * [clearCorrupted] — deletes both files (sha256 mismatch cleanup,
///   AC-T35-4); a no-op for unknown keys.
///
/// Pure `dart:io` (no Flutter/plugin dependency) with an injectable base
/// directory resolver, mirroring the established platform-seam pattern.
library;

import 'dart:io';

/// Resolves the fixed sandbox base directory (A13).
///
/// Production binds this at app startup (T-37) to the app's files
/// directory; tests point it at a temp directory.
typedef DownloadCacheDirResolver = Future<Directory> Function();

/// On-disk cache of completed lazy downloads, keyed by storage key.
class DownloadCacheStore {
  /// Creates a store rooted under [resolveBaseDir].
  DownloadCacheStore({
    required DownloadCacheDirResolver resolveBaseDir,
    this.dirName = 'qcopy_downloads',
  }) : _resolveBaseDir = resolveBaseDir;

  final DownloadCacheDirResolver _resolveBaseDir;

  /// Directory name under the sandbox root holding all cached blobs.
  final String dirName;

  /// Suffix of the staging file used while a transfer is in flight.
  static const String partSuffix = '.part';

  /// The final (verified) cache path for [storageKey].
  ///
  /// Ensures the cache directory exists so callers can start writing the
  /// staging file immediately.
  Future<String> pathFor(String storageKey) async {
    final dir = await _ensureDir();
    return '${dir.path}/$storageKey';
  }

  /// Whether a VERIFIED final entry exists for [storageKey].
  ///
  /// A `.part` file alone never counts (interrupted ≠ downloaded).
  Future<bool> has(String storageKey) async {
    final file = File(await pathFor(storageKey));
    if (!await file.exists()) return false;
    return await file.length() > 0;
  }

  /// Promotes the staged `.part` file to the final cache entry.
  ///
  /// Call only after the assembled bytes passed sha256 verification
  /// (AC-T35-3). Throws [StateError] when no staging file exists.
  Future<void> record(String storageKey) async {
    final part = File('${await pathFor(storageKey)}$partSuffix');
    if (!await part.exists()) {
      throw StateError('No staged download to record for $storageKey');
    }
    final target = File(await pathFor(storageKey));
    if (await target.exists()) {
      await target.delete();
    }
    await part.rename(target.path);
  }

  /// Deletes the final entry AND any staged partial for [storageKey].
  ///
  /// The sha256-mismatch cleanup path (AC-T35-4: corrupted → auto remove).
  Future<void> clearCorrupted(String storageKey) async {
    final base = await pathFor(storageKey);
    final part = File('$base$partSuffix');
    final finalFile = File(base);
    if (await part.exists()) await part.delete();
    if (await finalFile.exists()) await finalFile.delete();
  }

  Future<Directory> _ensureDir() async {
    final base = await _resolveBaseDir();
    final dir = Directory('${base.path}/$dirName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
}
