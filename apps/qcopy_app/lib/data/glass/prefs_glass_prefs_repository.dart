/// Prefs-backed [GlassPrefsRepository] (T-2, AA-2).
///
/// Same store mechanism as `WindowPreferences` — a small JSON file under the
/// app-support directory, injectable base-dir resolver, every failure
/// degrades to the default (晨光) without throwing (05 §4). New file + new
/// key (`qcopy.glass.backgroundPreset`) — zero migration, no existing key
/// is touched (AC-8).
library;

import 'dart:convert';
import 'dart:io';

import 'package:qcopy_app/core/di/debug_log.dart' show logPipelineError;
import 'package:qcopy_app/core/glass/glass_preset.dart';
import 'package:qcopy_app/core/glass/glass_prefs_repository.dart';

/// Resolver for the directory the prefs file lives in (same shape as
/// [WindowPreferences]'s).
typedef GlassPrefsDirResolver = Future<Directory> Function();

/// The concrete repository.
class PrefsGlassPrefsRepository implements GlassPrefsRepository {
  /// Creates the repository.
  PrefsGlassPrefsRepository({required GlassPrefsDirResolver resolveBaseDir})
      : _resolveBaseDir = resolveBaseDir;

  static const String _fileName = 'glass_prefs.json';

  /// Spec key name (AA-2).
  static const String _keyBackgroundPreset = 'qcopy.glass.backgroundPreset';

  final GlassPrefsDirResolver _resolveBaseDir;

  @override
  Future<GlassPreset> read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return GlassPreset.solid;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return GlassPreset.solid;
      final value = decoded[_keyBackgroundPreset];
      return value is String ? GlassPresetX.fromStoredName(value) : GlassPreset.solid;
    } on Object catch (e, st) {
      logPipelineError('glass.prefs.read', e, st);
      return GlassPreset.solid;
    }
  }

  @override
  Future<void> write(GlassPreset preset) async {
    try {
      final file = await _file();
      final existing = await (() async {
        try {
          if (await file.exists()) {
            final decoded = jsonDecode(await file.readAsString());
            if (decoded is Map<String, dynamic>) return decoded;
          }
        } on Object {
          // Corrupt file — start a fresh map.
        }
        return <String, dynamic>{};
      })();
      existing[_keyBackgroundPreset] = preset.storedName;
      await file.writeAsString(jsonEncode(existing), flush: true);
    } on Object catch (e, st) {
      // The in-run provider still carries the choice; log and move on.
      logPipelineError('glass.prefs.write', e, st);
    }
  }

  Future<File> _file() async {
    final dir = await _resolveBaseDir();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }
}
