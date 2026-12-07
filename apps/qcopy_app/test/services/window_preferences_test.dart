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

  group('sync size limit (2026-12 同步大小限制)', () {
    test('missing / corrupt / non-int values read the default 5 MB (AC-T1-1)',
        () async {
      expect(await prefsOver(temp).loadSyncSizeLimitMb(), 5);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{not json at all');
      expect(await prefsOver(temp).loadSyncSizeLimitMb(), 5);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{"syncSizeLimitMb": "7"}');
      expect(await prefsOver(temp).loadSyncSizeLimitMb(), 5);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{"syncSizeLimitMb": 5.5}');
      expect(await prefsOver(temp).loadSyncSizeLimitMb(), 5);
    });

    test('save + load round-trips and survives a fresh instance (AC-T1-2)',
        () async {
      final store = prefsOver(temp);
      await store.saveSyncSizeLimitMb(10);

      expect(await store.loadSyncSizeLimitMb(), 10);
      // Same file, fresh instance — the choice survives a restart.
      expect(await prefsOver(temp).loadSyncSizeLimitMb(), 10);
    });

    test('out-of-range values clamp on write (E7)', () async {
      final store = prefsOver(temp);
      await store.saveSyncSizeLimitMb(0);
      expect(await store.loadSyncSizeLimitMb(), 1);
      await store.saveSyncSizeLimitMb(51);
      expect(await store.loadSyncSizeLimitMb(), 50);
      await store.saveSyncSizeLimitMb(-3);
      expect(await store.loadSyncSizeLimitMb(), 1);
    });

    test('out-of-range values clamp on read too (E7)', () async {
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{"syncSizeLimitMb": 0}');
      expect(await prefsOver(temp).loadSyncSizeLimitMb(), 1);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{"syncSizeLimitMb": 51}');
      expect(await prefsOver(temp).loadSyncSizeLimitMb(), 50);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{"syncSizeLimitMb": -5}');
      expect(await prefsOver(temp).loadSyncSizeLimitMb(), 1);
    });

    test('saving the limit keeps other keys intact', () async {
      final store = prefsOver(temp);
      await store.saveSearchHotkey('cmd+shift+g');
      await store.saveSyncSizeLimitMb(20);

      expect(await store.loadSyncSizeLimitMb(), 20);
      expect(await store.loadSearchHotkey(), 'cmd+shift+g');
    });
  });

  group('capture banner switch (2026-12 同步大小限制)', () {
    test('missing / corrupt / non-bool values read the default (true)',
        () async {
      expect(await prefsOver(temp).loadCaptureBannerEnabled(), isTrue);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{not json at all');
      expect(await prefsOver(temp).loadCaptureBannerEnabled(), isTrue);
      File('${temp.path}/window_prefs.json')
          .writeAsStringSync('{"captureBannerEnabled": "yes"}');
      expect(await prefsOver(temp).loadCaptureBannerEnabled(), isTrue);
    });

    test('save + load round-trips; false survives a fresh instance (A-8)',
        () async {
      final store = prefsOver(temp);
      await store.saveCaptureBannerEnabled(false);

      expect(await store.loadCaptureBannerEnabled(), isFalse);
      expect(await prefsOver(temp).loadCaptureBannerEnabled(), isFalse);

      await store.saveCaptureBannerEnabled(true);
      expect(await prefsOver(temp).loadCaptureBannerEnabled(), isTrue);
    });
  });
}
