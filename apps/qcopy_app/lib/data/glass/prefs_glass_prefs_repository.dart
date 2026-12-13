/// Glass preference persistence over the app's existing preference store
/// (liquid glass T-2, AA-2: same path as every other settings item).
library;

import 'package:path_provider/path_provider.dart';

import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/services/window_preferences.dart';

/// [GlassPrefsRepository] backed by [WindowPreferences]
/// (`window_prefs.json`, key `backgroundPreset`).
class PrefsGlassPrefsRepository implements GlassPrefsRepository {
  /// Creates the repository; [prefs] is injectable for tests (temp dir).
  PrefsGlassPrefsRepository({WindowPreferences? prefs}) : _prefs = prefs;

  final WindowPreferences? _prefs;

  WindowPreferences get _store => _prefs ??
      WindowPreferences(resolveBaseDir: getApplicationSupportDirectory);

  @override
  Future<GlassPreset> read() => _store.loadBackgroundPreset();

  @override
  Future<void> write(GlassPreset preset) =>
      _store.saveBackgroundPreset(preset);
}
