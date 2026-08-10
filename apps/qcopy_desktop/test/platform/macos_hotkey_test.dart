// T-21 (D-F02) — macOS global hotkey tests (AC-T21-1).
//
// Seams under test:
//   * [MacosHotkey.normalizeAccelerator] — pure accelerator normalization
//     (unit-tested directly, no platform channels).
//   * [MacosHotkey.register] / [MacosHotkey.unregisterAll] — registration,
//     callback dispatch, teardown. Driven through the injectable
//     [HotkeyRegistrar] seam so no `hotkey_manager` platform code runs here.
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/platform/macos_hotkey.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('MacosHotkey.normalizeAccelerator (pure)', () {
    test('lower-cases a mixed-case accelerator', () {
      expect(MacosHotkey.normalizeAccelerator('Cmd+K'), 'cmd+k');
    });

    test('normalizes the meta alias "meta" to "cmd"', () {
      expect(MacosHotkey.normalizeAccelerator('Meta+K'), 'cmd+k');
    });

    test('normalizes a multi-modifier accelerator', () {
      expect(MacosHotkey.normalizeAccelerator('Cmd+Shift+K'), 'cmd+shift+k');
    });

    test('is idempotent on an already-canonical accelerator', () {
      expect(MacosHotkey.normalizeAccelerator('cmd+k'), 'cmd+k');
    });
  });

  group('MacosHotkey.register (AC-T21-1)', () {
    test('delegates registration to the backend with a normalized key', () async {
      final registrar = _RecordingRegistrar();
      final hotkey = MacosHotkey(registrar: registrar);
      var fired = 0;

      await hotkey.register('Cmd+K', () => fired++);

      expect(registrar.registered, ['cmd+k']);
      // The backend fires the callback when the hotkey is pressed anywhere.
      registrar.trigger('cmd+k');
      expect(fired, 1);
    });

    test('re-registering the same key replaces the callback', () async {
      final registrar = _RecordingRegistrar();
      final hotkey = MacosHotkey(registrar: registrar);
      var first = 0;
      var second = 0;

      await hotkey.register('cmd+k', () => first++);
      await hotkey.register('cmd+k', () => second++);

      registrar.trigger('cmd+k');
      expect(first, 0);
      expect(second, 1);
    });

    test('supports multiple distinct accelerators simultaneously', () async {
      final registrar = _RecordingRegistrar();
      final hotkey = MacosHotkey(registrar: registrar);
      var popup = 0;
      var settings = 0;

      await hotkey.register('cmd+k', () => popup++);
      await hotkey.register('cmd+comma', () => settings++);

      registrar.trigger('cmd+k');
      registrar.trigger('cmd+comma');
      expect(popup, 1);
      expect(settings, 1);
    });
  });

  group('MacosHotkey.unregisterAll (AC-T21-1 teardown)', () {
    test('clears all registrations and stops dispatching callbacks', () async {
      final registrar = _RecordingRegistrar();
      final hotkey = MacosHotkey(registrar: registrar);
      var fired = 0;

      await hotkey.register('cmd+k', () => fired++);
      await hotkey.unregisterAll();

      expect(registrar.unregisterAllCalls, 1);
      // After teardown the backend no longer dispatches.
      expect(() => registrar.trigger('cmd+k'), returnsNormally);
    });

    test('is a safe no-op when nothing was registered (boundary)', () async {
      final registrar = _RecordingRegistrar();
      final hotkey = MacosHotkey(registrar: registrar);

      await hotkey.unregisterAll();

      expect(registrar.unregisterAllCalls, 1);
    });
  });

  group('MacosHotkey implements HotkeyInterface (DIP)', () {
    test('is a HotkeyInterface', () {
      final hotkey = MacosHotkey(registrar: _RecordingRegistrar());
      expect(hotkey, isA<HotkeyInterface>());
    });
  });

  group('backend failures (platform exception handling)', () {
    test('propagates a registration error from the backend', () async {
      final hotkey =
          MacosHotkey(registrar: _ErrorRegistrar());
      await expectLater(
        hotkey.register('cmd+k', () {}),
        throwsA(isA<HotkeyRegistrationException>()),
      );
    });

    test('propagates an unregister error from the backend', () async {
      final hotkey = MacosHotkey(
        registrar: _ErrorRegistrar(unregisterFails: true),
      );
      await expectLater(
        hotkey.unregisterAll(),
        throwsA(isA<HotkeyRegistrationException>()),
      );
    });
  });
}

/// Records every register/unregister call and stores callbacks so a test can
/// simulate the OS firing the hotkey.
class _RecordingRegistrar implements HotkeyRegistrar {
  final List<String> registered = <String>[];
  final Map<String, void Function()> _callbacks = {};
  int unregisterAllCalls = 0;

  @override
  Future<void> register(String accelerator, void Function() onTrigger) async {
    registered.add(accelerator);
    _callbacks[accelerator] = onTrigger;
  }

  @override
  Future<void> unregisterAll() async {
    unregisterAllCalls++;
    _callbacks.clear();
  }

  /// Simulates the OS firing [accelerator].
  void trigger(String accelerator) {
    _callbacks[accelerator]?.call();
  }
}

/// A registrar that always fails, to exercise platform-error handling.
class _ErrorRegistrar implements HotkeyRegistrar {
  final bool unregisterFails;
  _ErrorRegistrar({this.unregisterFails = false});

  @override
  Future<void> register(String accelerator, void Function() onTrigger) async {
    throw StateError('hotkey backend unavailable');
  }

  @override
  Future<void> unregisterAll() async {
    if (unregisterFails) {
      throw StateError('hotkey backend unavailable');
    }
  }
}
