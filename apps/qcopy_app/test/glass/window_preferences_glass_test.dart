// T-2 gate tests: the glass background preset travels through the SAME
// preference store as every other settings item (window_prefs.json, AA-2)
// with zero migration — adding the key must not disturb existing keys.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/services/window_preferences.dart';

Future<Directory> _tempDir() => Directory.systemTemp.createTemp('glass_prefs');

Future<WindowPreferences> _prefs(Directory dir) async => WindowPreferences(
      resolveBaseDir: () async => dir,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WindowPreferences background preset', () {
    test('roundtrips the preset', () async {
      final dir = await _tempDir();
      final prefs = await _prefs(dir);
      expect(await prefs.loadBackgroundPreset(), GlassPreset.auroraDawn);
      await prefs.saveBackgroundPreset(GlassPreset.tundra);
      expect(await prefs.loadBackgroundPreset(), GlassPreset.tundra);
      await prefs.saveBackgroundPreset(GlassPreset.ink);
      expect(await prefs.loadBackgroundPreset(), GlassPreset.ink);
    });

    test('missing store file reads as the default', () async {
      final dir = await _tempDir();
      expect(await (await _prefs(dir)).loadBackgroundPreset(),
          GlassPreset.auroraDawn);
    });

    test('corrupt store file degrades to the default', () async {
      final dir = await _tempDir();
      File('${dir.path}/window_prefs.json').writeAsStringSync('{not json');
      expect(await (await _prefs(dir)).loadBackgroundPreset(),
          GlassPreset.auroraDawn);
    });

    test('unknown preset string degrades to the default', () async {
      final dir = await _tempDir();
      File('${dir.path}/window_prefs.json').writeAsStringSync(
        jsonEncode({'backgroundPreset': 'vaporwave'}),
      );
      expect(await (await _prefs(dir)).loadBackgroundPreset(),
          GlassPreset.auroraDawn);
    });

    test('zero migration: adding the key leaves existing keys intact',
        () async {
      final dir = await _tempDir();
      // A pre-glass store file, exactly what an upgraded install carries.
      File('${dir.path}/window_prefs.json').writeAsStringSync(jsonEncode({
        'minimizeToTray': false,
        'syncSizeLimitMb': 7,
        'captureBannerEnabled': false,
        'popupHotkey': 'ctrl+alt+v',
      }));
      final prefs = await _prefs(dir);
      // New key reads as the default...
      expect(await prefs.loadBackgroundPreset(), GlassPreset.auroraDawn);
      // ...and every existing key still reads back unchanged.
      expect(await prefs.loadMinimizeToTray(), isFalse);
      expect(await prefs.loadSyncSizeLimitMb(), 7);
      expect(await prefs.loadCaptureBannerEnabled(), isFalse);
      // Writing the new key must not touch the old ones either.
      await prefs.saveBackgroundPreset(GlassPreset.dusk);
      expect(await prefs.loadMinimizeToTray(), isFalse);
      expect(await prefs.loadSyncSizeLimitMb(), 7);
      expect(await prefs.loadCaptureBannerEnabled(), isFalse);
      expect(await prefs.loadBackgroundPreset(), GlassPreset.dusk);
    });
  });
}
