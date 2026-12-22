/// AC-2 (FR-3): persists the selected mobile tab so a restart lands back on
/// it. Same tiny-JSON store shape as the glass prefs (new file, new key —
/// zero migration; every failure degrades to tab 0 / chat).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart'
    show getApplicationSupportDirectory;

import 'package:qcopy_app/core/di/debug_log.dart' show logPipelineError;

/// Resolver for the directory the store file lives in (same shape as the
/// glass prefs / window prefs resolvers).
typedef MobileTabDirResolver = Future<Directory> Function();

/// The concrete store.
class MobileTabStore {
  /// Creates the store.
  MobileTabStore({required MobileTabDirResolver resolveBaseDir})
      : _resolveBaseDir = resolveBaseDir;

  static const String _fileName = 'mobile_tab.json';
  static const String _key = 'qcopy.mobile.tab';

  final MobileTabDirResolver _resolveBaseDir;

  Future<File> _file() async {
    final dir = await _resolveBaseDir();
    return File('${dir.path}/$_fileName');
  }

  /// The persisted tab index, or 0 (聊天) when unset / unreadable.
  Future<int> read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return 0;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return 0;
      final value = decoded[_key];
      return value is int ? value.clamp(0, 3) : 0;
    } on Object catch (e, st) {
      logPipelineError('mobile.tab.read', e, st);
      return 0;
    }
  }

  /// Persists the tab index (best-effort; failures never throw).
  Future<void> write(int index) async {
    try {
      final file = await _file();
      await file.writeAsString(
        jsonEncode({_key: index.clamp(0, 3)}),
        flush: true,
      );
    } on Object catch (e, st) {
      logPipelineError('mobile.tab.write', e, st);
    }
  }
}

/// The tab store behind the mobile shell (swappable in tests — the shell
/// never constructs one itself).
final Provider<MobileTabStore> mobileTabStoreProvider =
    Provider<MobileTabStore>(
  (ref) => MobileTabStore(resolveBaseDir: getApplicationSupportDirectory),
);
