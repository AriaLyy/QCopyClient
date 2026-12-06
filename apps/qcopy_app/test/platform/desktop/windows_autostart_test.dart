// T-44: Windows registry Run-key auto-start.
//
// Registry access is behind the [RegistryStore] seam; these tests drive the
// full enable/disable/isEnabled lifecycle against an in-memory fake (no
// real registry). Mirrors macos_autostart_test.dart structure.
import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/login_launch.dart';
import 'package:qcopy_app/platform/desktop/macos_autostart.dart';
import 'package:qcopy_app/platform/desktop/windows_autostart.dart';

class InMemoryRegistryStore implements RegistryStore {
  final Map<String, String> values = {};
  final List<String> writeCalls = [];
  final List<String> deleteCalls = [];

  @override
  String? readString(String valueName) => values[valueName];

  @override
  void writeString(String valueName, String value) {
    writeCalls.add(valueName);
    values[valueName] = value;
  }

  @override
  void delete(String valueName) {
    deleteCalls.add(valueName);
    values.remove(valueName);
  }
}

class ThrowingStore extends InMemoryRegistryStore {
  @override
  void writeString(String valueName, String value) {
    throw StateError('write refused');
  }

  @override
  void delete(String valueName) {
    throw StateError('delete refused');
  }
}

void main() {
  group('WindowsAutostartService lifecycle (AC-T44-1)', () {
    late InMemoryRegistryStore store;
    late WindowsAutostartService service;

    setUp(() {
      store = InMemoryRegistryStore();
      service = WindowsAutostartService(store: store);
    });

    test('disabled by default; enable registers the Run value', () async {
      expect(await service.isEnabled(), isFalse);

      await service.enable(executablePath: r'C:\Apps\qcopy_desktop.exe');

      expect(await service.isEnabled(), isTrue);
      expect(
        store.values[kAutostartValueName],
        loginRunCommand(r'C:\Apps\qcopy_desktop.exe'),
      );
    });

    test('enable overwrites a previous executable path', () async {
      await service.enable(executablePath: r'C:\old\qcopy.exe');
      await service.enable(executablePath: r'C:\new\qcopy.exe');

      expect(
        store.values[kAutostartValueName],
        loginRunCommand(r'C:\new\qcopy.exe'),
      );
    });

    test('disable removes the Run value and is idempotent', () async {
      await service.enable(executablePath: r'C:\Apps\qcopy.exe');
      await service.disable();
      await service.disable();

      expect(await service.isEnabled(), isFalse);
      expect(store.values, isEmpty);
      expect(store.deleteCalls.length, 2,
          reason: 'both disable calls must reach the store (idempotent delete)');
    });
  });

  // 登录项静默启动 (2026-12 用户报告「开机启动时弹出窗口」): the Run value
  // used to be the bare exe path, so a login launch was indistinguishable from
  // a manual one and the runner's first-frame Show() always won.
  group('silent login start (2026-12)', () {
    const exe = r'C:\Apps\QCopy\qcopy.exe';
    late InMemoryRegistryStore store;
    late WindowsAutostartService service;

    setUp(() {
      store = InMemoryRegistryStore();
      service = WindowsAutostartService(store: store);
    });

    test('the Run value is the quoted exe followed by the login switch',
        () async {
      await service.enable(executablePath: exe);

      expect(store.values[kAutostartValueName], '"$exe" --autostart');
    });

    test('an exe path with spaces stays one argument', () async {
      await service.enable(executablePath: r'C:\Program Files\QCopy\qcopy.exe');

      expect(
        store.values[kAutostartValueName],
        '"C:\\Program Files\\QCopy\\qcopy.exe" --autostart',
      );
    });

    group('ensureCurrentCommand', () {
      test('rewrites the legacy bare-path value written by earlier builds',
          () async {
        // What ≤ 2026-11 builds registered: the exe and nothing else.
        store.values[kAutostartValueName] = exe;

        final updated = await service.ensureCurrentCommand(executablePath: exe);

        expect(updated, isTrue,
            reason: 'the caller logs the upgrade — it decides whether the '
                'NEXT login is silent');
        expect(store.values[kAutostartValueName], '"$exe" --autostart');
      });

      test('leaves a value registered for ANOTHER executable alone — a debug '
          'build must not hijack the login entry', () async {
        // `flutter run` makes the current exe build\...\Debug\qcopy_app.exe;
        // the entry belongs to the installed app and must stay its own.
        const debugExe =
            r'D:\dev\build\windows\x64\runner\Debug\qcopy_app.exe';
        store.values[kAutostartValueName] = exe; // the installed app's entry

        final updated =
            await service.ensureCurrentCommand(executablePath: debugExe);

        expect(updated, isFalse);
        expect(store.values[kAutostartValueName], exe,
            reason: 'rewriting it would make the next login start this '
                'build instead of the installed one');
        expect(store.writeCalls, isEmpty);
      });

      test('a value already carrying the switch under another exe is not '
          'touched either', () async {
        final other = loginRunCommand(r'C:\Other\qcopy.exe');
        store.values[kAutostartValueName] = other;

        final updated = await service.ensureCurrentCommand(executablePath: exe);

        expect(updated, isFalse);
        expect(store.values[kAutostartValueName], other);
      });

      test('an up-to-date value is matched regardless of path case', () async {
        store.values[kAutostartValueName] =
            r'"c:\apps\qcopy\QCOPY.exe" --autostart';

        final updated = await service.ensureCurrentCommand(executablePath: exe);

        expect(updated, isFalse,
            reason: 'same entry, only letter case differs');
        expect(store.writeCalls, isEmpty);
      });

      test('leaves an up-to-date value untouched — no write at every boot',
          () async {
        await service.enable(executablePath: exe);
        store.writeCalls.clear();

        final updated = await service.ensureCurrentCommand(executablePath: exe);

        expect(updated, isFalse);
        expect(store.writeCalls, isEmpty);
      });

      test('does nothing while auto-start is off (must not switch it on)',
          () async {
        final updated = await service.ensureCurrentCommand(executablePath: exe);

        expect(updated, isFalse);
        expect(await service.isEnabled(), isFalse);
        expect(store.values, isEmpty);
      });

      test('a refused write wraps into AutostartException', () async {
        final throwing = ThrowingStore();
        throwing.values[kAutostartValueName] = exe; // legacy ⇒ needs a rewrite
        final service = WindowsAutostartService(store: throwing);

        await expectLater(
          service.ensureCurrentCommand(executablePath: exe),
          throwsA(isA<AutostartException>()),
        );
      });
    });
  });

  group('WindowsAutostartService error wrapping (AC-T44-2)', () {
    test('store write failures wrap into AutostartException', () async {
      final service = WindowsAutostartService(store: ThrowingStore());

      await expectLater(
        service.enable(executablePath: r'C:\x.exe'),
        throwsA(isA<AutostartException>()),
      );
    });

    test('store delete failures wrap into AutostartException', () async {
      final service = WindowsAutostartService(store: ThrowingStore());

      await expectLater(service.disable(), throwsA(isA<AutostartException>()));
    });
  });

  group('Run-key constants (AC-T44-3)', () {
    test('targets the per-user Run key with the QCopy value name', () {
      expect(
        kRunKeySubPath,
        equalsIgnoringCase(
            r'Software\Microsoft\Windows\CurrentVersion\Run'),
      );
      expect(kAutostartValueName, 'qcopy_desktop');
    });
  });

  group('Win32RegistryStore live probe (Windows host only)', () {
    // Writes a dedicated probe value under the Run key, reads it back,
    // deletes it. Self-cleaning; never touches the real qcopy value.
    test('AC-T44-4: REG_SZ write/read/delete roundtrip on HKCU', () {
      if (!Platform.isWindows) return;
      const store = Win32RegistryStore();
      const probe = '__qcopy_t44_probe__';

      store.writeString(probe, r'C:\probe\path.exe');
      expect(store.readString(probe), r'C:\probe\path.exe');

      store.delete(probe);
      store.delete(probe); // idempotent
      expect(store.readString(probe), isNull);
      expect(store.readString('__qcopy_t44_absent__'), isNull);
    });
  });
}
