// T-40: platform dispatch of flutter_secure_storage options.
//
// The keystore logic itself is covered by secure_keystore_test.dart via an
// in-memory backend. Here we verify the production backend wires the
// correct per-OS options (macOS Keychain account/accessibility vs Windows
// DPAPI defaults) without touching any real platform channel — the storage
// is a hand-written subclass capturing every options pair it receives.
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/keychain_backend.dart';

/// Records the (mOptions, wOptions) pair of every call.
class CapturingStorage extends FlutterSecureStorage {
  CapturingStorage();

  final List<(MacOsOptions?, WindowsOptions?)> seen = [];

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    seen.add((mOptions, wOptions));
    return null;
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    seen.add((mOptions, wOptions));
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    seen.add((mOptions, wOptions));
  }
}

void main() {
  group('SecureStorageKeychainBackend options dispatch (AC-T40-1)', () {
    test('Windows host: wOptions set, mOptions null', () async {
      final storage = CapturingStorage();
      final backend = SecureStorageKeychainBackend(
        storage: storage,
        isWindows: true,
      );

      expect(backend.windowsOptions, isA<WindowsOptions>());
      expect(backend.macOsOptions, isNull);

      await backend.read('device_private_key');
      await backend.write('device_private_key', 'seed');
      await backend.delete('device_private_key');

      expect(storage.seen.length, 3);
      for (final (m, w) in storage.seen) {
        expect(m, isNull);
        expect(w, isA<WindowsOptions>());
      }
    });

    test('macOS host: mOptions set with QCopy account, wOptions null',
        () async {
      final storage = CapturingStorage();
      final backend = SecureStorageKeychainBackend(
        storage: storage,
        isWindows: false,
      );

      expect(backend.macOsOptions, isA<MacOsOptions>());
      expect(
        backend.macOsOptions!.toMap()['accountName'],
        'qcopy.qcopy_desktop',
      );
      expect(backend.windowsOptions, isNull);

      await backend.read('device_private_key');

      final (m, w) = storage.seen.single;
      expect(w, isNull);
      expect(m!.toMap()['accountName'], 'qcopy.qcopy_desktop');
    });

    test('default constructor resolves host options without crashing', () {
      final backend = SecureStorageKeychainBackend(
        storage: CapturingStorage(),
      );
      // Whatever the host is, exactly one side must be populated.
      final hasMac = backend.macOsOptions != null;
      final hasWin = backend.windowsOptions != null;
      expect(hasMac ^ hasWin, isTrue);
    });
  });
}
