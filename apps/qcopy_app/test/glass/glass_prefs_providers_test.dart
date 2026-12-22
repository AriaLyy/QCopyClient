// T-2 gate tests: the glass prefs repository implementation and the Riverpod
// controller that exposes the background preset app-wide. Restart survival is
// simulated by rebuilding the container over the same store dir.
//
// NOTE: the prefs store is real file IO — inside `testWidgets` (FakeAsync)
// it never resumes, so these are plain `test()`s over ProviderContainer.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/glass/glass_prefs_providers.dart';
import 'package:qcopy_app/data/glass/prefs_glass_prefs_repository.dart';
import 'package:qcopy_app/services/window_preferences.dart';

void main() {
  group('PrefsGlassPrefsRepository', () {
    test('reads/writes over WindowPreferences', () async {
      final dir = await Directory.systemTemp.createTemp('glass_repo');
      final repo = PrefsGlassPrefsRepository(
        prefs: WindowPreferences(resolveBaseDir: () async => dir),
      );
      expect(await repo.read(), GlassPreset.auroraDawn);
      await repo.write(GlassPreset.dusk);
      expect(await repo.read(), GlassPreset.dusk);
    });
  });

  group('glassPrefsProvider controller', () {
    test('loads the persisted preset and writes through on update',
        () async {
      final dir = await Directory.systemTemp.createTemp('glass_ctrl');
      final repo = PrefsGlassPrefsRepository(
        prefs: WindowPreferences(resolveBaseDir: () async => dir),
      );
      final container = ProviderContainer(overrides: [
        glassPrefsRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(container.dispose);

      expect(
        await container.read(glassPrefsProvider.future),
        GlassPreset.auroraDawn,
      );
      await repo.write(GlassPreset.ink);
      container.invalidate(glassPrefsProvider);
      expect(
        await container.read(glassPrefsProvider.future),
        GlassPreset.ink,
      );

      await container.read(glassPrefsProvider.notifier).updatePreset(
            GlassPreset.dusk,
          );
      expect(
        container.read(glassPrefsProvider).value,
        GlassPreset.dusk,
      );
      // Write-through: the store now holds dusk.
      expect(await repo.read(), GlassPreset.dusk);
    });

    test('restart simulation: a fresh container sees the persisted value',
        () async {
      final dir = await Directory.systemTemp.createTemp('glass_restart');
      Future<WindowPreferences> prefs() async => WindowPreferences(
            resolveBaseDir: () async => dir,
          );
      final first = ProviderContainer(overrides: [
        glassPrefsRepositoryProvider
            .overrideWithValue(PrefsGlassPrefsRepository(prefs: await prefs())),
      ]);
      addTearDown(first.dispose);
      await first.read(glassPrefsProvider.notifier).updatePreset(
            GlassPreset.tundra,
          );

      // "Reboot": brand-new container over the same store.
      final second = ProviderContainer(overrides: [
        glassPrefsRepositoryProvider
            .overrideWithValue(PrefsGlassPrefsRepository(prefs: await prefs())),
      ]);
      addTearDown(second.dispose);
      expect(
        await second.read(glassPrefsProvider.future),
        GlassPreset.tundra,
      );
    });
  });
}
