/// Riverpod wiring for glass preferences (liquid glass T-2): the repository
/// binding plus the app-wide background-preset mirror. The controller loads
/// the persisted value in `build`; read/write failures degrade to the default
/// preset (error strategy: a broken prefs file must never block the UI).
///
/// Uses [Notifier]/[AsyncNotifier] (Riverpod 2.x) — a hand-rolled
/// StateNotifier desyncs its state from the provider cache (observed 2026-12).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/data/glass/prefs_glass_prefs_repository.dart';

/// The glass preference repository binding (overridable in tests).
final glassPrefsRepositoryProvider = Provider<GlassPrefsRepository>((ref) {
  return PrefsGlassPrefsRepository();
});

/// App-wide background preset mirror: loaded from the store in `build`,
/// updated live by the settings row, read by the shell backdrop.
final glassPrefsProvider =
    AsyncNotifierProvider<GlassPrefsController, GlassPreset>(
  GlassPrefsController.new,
);

/// Loads the persisted preset, then serves in-memory updates with
/// write-through.
class GlassPrefsController extends AsyncNotifier<GlassPreset> {
  @override
  Future<GlassPreset> build() async {
    try {
      return await ref.watch(glassPrefsRepositoryProvider).read();
    } on Object {
      // Degrade to the default; a broken prefs file must not block the UI.
      return GlassPreset.auroraDawn;
    }
  }

  /// Switches the preset: mirror first, then write-through to the store.
  Future<void> updatePreset(GlassPreset preset) async {
    state = AsyncData(preset);
    try {
      await ref.read(glassPrefsRepositoryProvider).write(preset);
    } on Object {
      // Keep the in-memory choice; the store write retries on next change.
    }
  }
}
