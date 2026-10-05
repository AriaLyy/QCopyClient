// T-44: Windows registry Run-key auto-start.
//
// Registry access is behind the [RegistryStore] seam; these tests drive the
// full enable/disable/isEnabled lifecycle against an in-memory fake (no
// real registry). Mirrors macos_autostart_test.dart structure.
import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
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
      expect(store.values[kAutostartValueName], r'C:\Apps\qcopy_desktop.exe');
    });

    test('enable overwrites a previous executable path', () async {
      await service.enable(executablePath: r'C:\old\qcopy.exe');
      await service.enable(executablePath: r'C:\new\qcopy.exe');

      expect(store.values[kAutostartValueName], r'C:\new\qcopy.exe');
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
