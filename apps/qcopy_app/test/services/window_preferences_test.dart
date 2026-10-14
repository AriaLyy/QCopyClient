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
}
