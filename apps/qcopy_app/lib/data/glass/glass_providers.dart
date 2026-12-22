/// Riverpod providers for the aurora background preset (T-2).
///
/// `glassPrefsProvider` loads the stored preset once; writes persist through
/// [PrefsGlassPrefsRepository] and update the notifier in memory — the UI
/// switches instantly (AC-4) while the file lands in the background.
///
/// The initial load deliberately rides a POST-FRAME callback, not a
/// `Future(...)`/`Timer`: under `flutter test` a zero-period Timer created
/// during build stays "pending" when the test ends after a single pump, and
/// the binding's timer invariant fails the whole suite. Frame callbacks have
/// no such invariant, and the default preset paints the first frame either
/// way.
library;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart'
    show getApplicationSupportDirectory;

import 'package:qcopy_app/core/glass/glass_preset.dart';
import 'package:qcopy_app/core/glass/glass_prefs_repository.dart';
import 'package:qcopy_app/data/glass/prefs_glass_prefs_repository.dart';

/// The repository (swappable in tests).
final Provider<GlassPrefsRepository> glassPrefsRepositoryProvider =
    Provider<GlassPrefsRepository>(
  (ref) => PrefsGlassPrefsRepository(
    resolveBaseDir: getApplicationSupportDirectory,
  ),
);

/// The live background preset.
final NotifierProvider<GlassPrefsNotifier, GlassPreset> glassPrefsProvider =
    NotifierProvider<GlassPrefsNotifier, GlassPreset>(GlassPrefsNotifier.new);

/// Loads the stored preset once, then serves in-memory updates.
class GlassPrefsNotifier extends Notifier<GlassPreset> {
  @override
  GlassPreset build() {
    final container = ref;
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      final stored = await container.read(glassPrefsRepositoryProvider).read();
      if (container.exists(glassPrefsProvider)) state = stored;
    });
    return GlassPreset.solid;
  }

  /// Updates the preset in memory and persists it.
  Future<void> updatePreset(GlassPreset preset) async {
    if (state == preset) return;
    state = preset;
    await ref.read(glassPrefsRepositoryProvider).write(preset);
  }
}
