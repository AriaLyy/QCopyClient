// WindowPreferences — persisted desktop window behaviour (minimize-to-tray).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/services/window_preferences.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('qcopy_window_prefs_test');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  WindowPreferences prefsOver(Directory dir) =>
      WindowPreferences(resolveBaseDir: () async => dir);

  test('a missing prefs file reads the default (minimize to tray = true)',
      () async {
    expect(await prefsOver(temp).loadMinimizeToTray(), isTrue);
  });

  test('save + load round-trips the choice', () async {
    final store = prefsOver(temp);
    await store.saveMinimizeToTray(false);

    expect(await store.loadMinimizeToTray(), isFalse);
    expect(await prefsOver(temp).loadMinimizeToTray(), isFalse);
  });

  test('a corrupt prefs file degrades to the default instead of throwing',
      () async {
    File('${temp.path}/window_prefs.json')
        .writeAsStringSync('{not json at all');

    expect(await prefsOver(temp).loadMinimizeToTray(), isTrue);
  });

  test('saving merges into an existing prefs file (no lost keys)', () async {
    final file = File('${temp.path}/window_prefs.json');
    await file.writeAsString('{"futureKey": 7}');

    await prefsOver(temp).saveMinimizeToTray(false);

    final content = file.readAsStringSync();
    expect(content, contains('"futureKey"'));
    // jsonEncode emits no space after the colon — assert the decoded value.
    expect(jsonDecode(content)['minimizeToTray'], isFalse);
  });

  group('popup hotkey (2026-10 修改快捷键)', () {
    test('missing / corrupt / non-string values read as the default (null)',
        () async {
      expect(await prefsOver(temp).loadPopupHotkey(), isNull);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{not json at all');
      expect(await prefsOver(temp).loadPopupHotkey(), isNull);
      File('${temp.path}/window_prefs.json').writeAsStringSync('{"popupHotkey": 7}');
      expect(await prefsOver(temp).loadPopupHotkey(), isNull);
    });

    test('save + load round-trips, and null clears the override', () async {
      final store = prefsOver(temp);
      await store.savePopupHotkey('cmd+shift+p');

      expect(await store.loadPopupHotkey(), 'cmd+shift+p');
      // Same file, fresh instance — the choice survives a restart.
      expect(await prefsOver(temp).loadPopupHotkey(), 'cmd+shift+p');
      // The minimize-to-tray key survives the hotkey write.
      await store.saveMinimizeToTray(false);
      expect(await store.loadMinimizeToTray(), isFalse);

      await store.savePopupHotkey(null);
      expect(await store.loadPopupHotkey(), isNull);
      expect(await store.loadMinimizeToTray(), isFalse);
    });
  });

  group('search hotkey (2026-12 搜索快捷键)', () {
    test('missing / corrupt / non-string values read as the default (null)',
        () async {
      expect(await prefsOver(temp).loadSearchHotkey(), isNull);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{not json at all');
      expect(await prefsOver(temp).loadSearchHotkey(), isNull);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{"searchHotkey": 7}');
      expect(await prefsOver(temp).loadSearchHotkey(), isNull);
    });

    test('save + load round-trips, and null clears the override', () async {
      final store = prefsOver(temp);
      await store.savePopupHotkey('cmd+shift+p');
      await store.saveSearchHotkey('cmd+shift+g');

      expect(await store.loadSearchHotkey(), 'cmd+shift+g');
      // Same file, fresh instance — the choice survives a restart.
      expect(await prefsOver(temp).loadSearchHotkey(), 'cmd+shift+g');
      // The two shortcuts live side by side; neither write drops the other.
      expect(await store.loadPopupHotkey(), 'cmd+shift+p');

      await store.saveSearchHotkey(null);
      expect(await store.loadSearchHotkey(), isNull);
      expect(await store.loadPopupHotkey(), 'cmd+shift+p');
    });
  });
}
