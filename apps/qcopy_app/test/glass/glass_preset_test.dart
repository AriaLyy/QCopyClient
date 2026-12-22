/// Gating tests for the glass preset model + prefs repository (T-2).
///
/// AC-T2-1: read/write round-trip. AC-T2-2: zero-migration — the store is a
/// NEW file + NEW key; corrupt data falls back to the solid default without throwing.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_preset.dart';
import 'package:qcopy_app/data/glass/prefs_glass_prefs_repository.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('glass_prefs_test');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  PrefsGlassPrefsRepository repo() => PrefsGlassPrefsRepository(
        resolveBaseDir: () async => dir,
      );

  group('GlassPresetX', () {
    test('stored names are the spec enum values', () {
      expect(GlassPreset.auroraDawn.storedName, 'aurora-dawn');
      expect(GlassPreset.tundra.storedName, 'tundra');
      expect(GlassPreset.dusk.storedName, 'dusk');
      expect(GlassPreset.ink.storedName, 'ink');
    });

    test('fromStoredName falls back to the solid default on unknown values', () {
      expect(GlassPresetX.fromStoredName(null), GlassPreset.solid);
      expect(GlassPresetX.fromStoredName('nonsense'), GlassPreset.solid);
      expect(GlassPresetX.fromStoredName('dusk'), GlassPreset.dusk);
    });
  });

  group('PrefsGlassPrefsRepository', () {
    test('missing file reads the default preset', () async {
      expect(await repo().read(), GlassPreset.solid);
    });

    test('write + read round-trip', () async {
      final repository = repo();
      await repository.write(GlassPreset.dusk);
      expect(await repository.read(), GlassPreset.dusk);
      expect(
        jsonDecode(
          await File(
            '${dir.path}${Platform.pathSeparator}glass_prefs.json',
          ).readAsString(),
        ),
        containsPair('qcopy.glass.backgroundPreset', 'dusk'),
      );
    });

    test('corrupt file reads the default and never throws', () async {
      await File(
        '${dir.path}${Platform.pathSeparator}glass_prefs.json',
      ).writeAsString('{not json');
      expect(await repo().read(), GlassPreset.solid);
    });
  });
}
