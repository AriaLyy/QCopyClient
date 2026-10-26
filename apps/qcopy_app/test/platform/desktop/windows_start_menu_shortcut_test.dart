// WindowsStartMenuShortcut — Start-Menu .lnk freshness guard.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/windows_start_menu_shortcut.dart';

void main() {
  late Directory temp;
  late Directory appData;
  late Directory startMenu;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('qcopy_win_shortcut_test');
    appData = Directory('${temp.path}/AppData')..createSync(recursive: true);
    startMenu = Directory(
      '${appData.path}\\Microsoft\\Windows\\Start Menu\\Programs',
    )..createSync(recursive: true);
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  WindowsStartMenuShortcut guardOver({
    required String exePath,
    Directory? baseDir,
  }) =>
      WindowsStartMenuShortcut(
        appName: 'QCopy',
        currentExePath: exePath,
        resolveBaseDir: () async => baseDir ?? temp,
        appDataDir: appData.path,
      );

  File link() => File('${startMenu.path}\\QCopy.lnk');

  test('link path mirrors WinToast: %APPDATA%\\...\\Programs\\<appName>.lnk',
      () async {
    link().writeAsStringSync('stub');
    await guardOver(exePath: 'X:\\new.exe').ensureTargetsCurrentExe();

    // Deleted because no run was recorded for this exe yet.
    expect(await link().exists(), isFalse);
  });

  test('a stale-target shortcut (exe path changed) is deleted for rebuild',
      () async {
    link().writeAsStringSync('stub');
    final base = Directory('${temp.path}/state')..createSync(recursive: true);

    // First run on this machine: unknown state → reconcile (delete + record).
    await guardOver(exePath: 'X:\\old.exe', baseDir: base)
        .ensureTargetsCurrentExe();
    expect(await link().exists(), isFalse);

    // The plugin recreates the lnk against the then-running exe.
    link().writeAsStringSync('stub');
    await guardOver(exePath: 'X:\\new.exe', baseDir: base)
        .ensureTargetsCurrentExe();
    expect(await link().exists(), isFalse,
        reason: 'exe changed → stale lnk must go');
  });

  test('a fresh shortcut (exe unchanged) is left alone', () async {
    final base = Directory('${temp.path}/state')..createSync(recursive: true);

    // First run records the exe; the plugin then recreates the lnk.
    await guardOver(exePath: 'X:\\app.exe', baseDir: base)
        .ensureTargetsCurrentExe();
    link().writeAsStringSync('stub');
    await guardOver(exePath: 'X:\\app.exe', baseDir: base)
        .ensureTargetsCurrentExe();

    expect(await link().exists(), isTrue);
  });

  test('no shortcut → no-op, but the run is recorded', () async {
    final base = Directory('${temp.path}/state')..createSync(recursive: true);

    await guardOver(exePath: 'X:\\app.exe', baseDir: base)
        .ensureTargetsCurrentExe();

    expect(await link().exists(), isFalse);
    expect(
      File('${base.path}/win_shortcut_state.json').readAsStringSync(),
      contains('X:\\\\app.exe'),
    );
  });

  test('an unreadable state dir degrades to no-op instead of throwing',
      () async {
    link().writeAsStringSync('stub');
    final guard = WindowsStartMenuShortcut(
      appName: 'QCopy',
      currentExePath: 'X:\\new.exe',
      // A FILE as base dir makes the state read fail inside the guard.
      resolveBaseDir: () async =>
          File('${temp.path}/not-a-dir') as Directory,
      appDataDir: appData.path,
    );

    await guard.ensureTargetsCurrentExe();

    expect(await link().exists(), isTrue,
        reason: 'guard failed → shortcut untouched, no throw');
  });
}
