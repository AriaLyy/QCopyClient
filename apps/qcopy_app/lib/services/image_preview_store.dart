/// Persistent preview bytes for chat-list image bubbles, keyed by dedup hash.
///
/// The LocalStore schema stores only display text per clip — image content
/// (received thumbnails, inline image payloads, this device's own image
/// sends) lives here instead: an in-memory map backed by one file per hash
/// under a fixed support directory, so previews survive a restart.
///
/// It is also the [OutboundContentCache] the send pipeline writes BEFORE
/// pushing an image to the hub: the picture is on disk here before the
/// network is touched, so a failed or interrupted send still leaves it
/// visible and retryable.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:qcopy_app/domain/seams/outbound_content_cache.dart';

/// In-memory + on-disk preview cache.
class ImagePreviewStore implements OutboundContentCache {
  /// Creates the store. [resolveBaseDir] is injected (tests use a temp dir).
  ImagePreviewStore({required Future<Directory> Function() resolveBaseDir})
    : _resolveBaseDir = resolveBaseDir;

  /// Content at or below this size is persisted to disk (outbound images are
  /// cached whole; anything larger is a video/archive, not a preview).
  static const int kMaxPreviewBytes = 8 * 1024 * 1024;

  /// Only entries at or below this size stay resident in memory — a full
  /// photo is read back from disk on demand instead of pinning RAM.
  static const int kMaxMemoryBytes = 512 * 1024;

  /// In-memory entry cap (LRU via access re-insertion).
  static const int _memCap = 128;

  final Future<Directory> Function() _resolveBaseDir;
  final Map<String, Uint8List> _mem = <String, Uint8List>{};
  Directory? _baseDir;

  /// The preview bytes for [dedupHash], or null when none was cached.
  Future<List<int>?> read(String dedupHash) async {
    final hit = _mem[dedupHash];
    if (hit != null) {
      _mem
        ..remove(dedupHash)
        ..[dedupHash] = hit; // refresh LRU position
      return hit;
    }
    try {
      final file = await _fileFor(dedupHash);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      _remember(dedupHash, bytes);
      return bytes;
    } on Object {
      return null; // unreadable cache degrades to the placeholder bubble
    }
  }

  /// Caches [bytes] under [dedupHash] (disk + memory when small). Oversized
  /// or failing writes are skipped — a missing preview degrades to the
  /// placeholder, never breaks the send/receive path.
  @override
  Future<void> write(String dedupHash, List<int> bytes) async {
    if (bytes.isEmpty || bytes.length > kMaxPreviewBytes) return;
    _remember(dedupHash, Uint8List.fromList(bytes));
    try {
      final file = await _fileFor(dedupHash);
      await file.writeAsBytes(bytes, flush: true);
    } on Object {
      // Memory copy still serves this run.
    }
  }

  void _remember(String dedupHash, Uint8List bytes) {
    // Large payloads live on disk only.
    if (bytes.length > kMaxMemoryBytes) {
      _mem.remove(dedupHash);
      return;
    }
    _mem
      ..remove(dedupHash)
      ..[dedupHash] = bytes;
    while (_mem.length > _memCap) {
      _mem.remove(_mem.keys.first);
    }
  }

  Future<File> _fileFor(String dedupHash) async {
    _baseDir ??= Directory(
      '${(await _resolveBaseDir()).path}${Platform.pathSeparator}qcopy_previews',
    );
    await _baseDir!.create(recursive: true);
    return File('${_baseDir!.path}${Platform.pathSeparator}$dedupHash');
  }
}
