// T-3 gate tests: the mobile tab store over the real preference file —
// roundtrip, degrade-to-default, and zero migration for existing keys
// (AC-T3-2's persistence half). Plain `test()`s: real file IO never resumes
// inside `testWidgets` (MemPrefs lesson).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/glass/glass_prefs.dart';
import 'package:qcopy_app/core/shell/mobile_tab.dart';
import 'package:qcopy_app/services/window_preferences.dart';

Future<WindowPreferences> _prefs(Directory dir) async => WindowPreferences(
      resolveBaseDir: () async => dir,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('roundtrips the selected tab', () async {
    final dir = await Directory.systemTemp.createTemp('tab_store');
    final prefs = await _prefs(dir);
    expect(await MobileTabStore(prefs: prefs).read(), MobileTab.chat);
    await MobileTabStore(prefs: prefs).write(MobileTab.favorites);
    expect(await MobileTabStore(prefs: prefs).read(), MobileTab.favorites);
  });

  test('unknown tab name degrades to chat', () async {
    final dir = await Directory.systemTemp.createTemp('tab_store_bad');
    File('${dir.path}/window_prefs.json')
        .writeAsStringSync(jsonEncode({'mobileTab': 'discover'}));
    expect(await MobileTabStore(prefs: await _prefs(dir)).read(),
        MobileTab.chat);
  });

  test('zero migration: the new key leaves existing keys intact', () async {
    final dir = await Directory.systemTemp.createTemp('tab_store_migrate');
    File('${dir.path}/window_prefs.json').writeAsStringSync(jsonEncode({
      'minimizeToTray': false,
      'syncSizeLimitMb': 7,
      'backgroundPreset': 'dusk',
    }));
    final prefs = await _prefs(dir);
    expect(await MobileTabStore(prefs: prefs).read(), MobileTab.chat);
    await MobileTabStore(prefs: prefs).write(MobileTab.queue);
    expect(await prefs.loadMinimizeToTray(), isFalse);
    expect(await prefs.loadSyncSizeLimitMb(), 7);
    expect(await prefs.loadBackgroundPreset(), GlassPreset.dusk);
  });
}
