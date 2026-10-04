/// Abstract Keychain backend for macOS secure storage.
///
/// Decouples [SecureKeystore] from the concrete storage mechanism so the
/// keystore logic is unit-testable with an in-memory double (no real Keychain
/// required in `flutter test`). The production implementation
/// ([SecureStorageKeychainBackend]) wraps flutter_secure_storage, which uses
/// the macOS Keychain under the hood.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal read/write/delete contract over a platform secure store.
///
/// Mirrors the subset of the flutter_secure_storage API that [SecureKeystore]
/// needs. Keeping it narrow (ISP) lets us swap in a fake during tests and
/// keeps the production backend a thin adapter.
abstract class KeychainBackend {
  /// Reads the value for [key], or null if absent.
  Future<String?> read(String key);

  /// Writes [value] for [key], overwriting any previous value.
  Future<void> write(String key, String value);

  /// Deletes the value for [key] (no-op if absent).
  Future<void> delete(String key);
}

/// Production [KeychainBackend] backed by flutter_secure_storage.
///
/// On macOS, flutter_secure_storage stores items in the Keychain. The macOS
/// options select a dedicated account name (so QCopy credentials are isolated
/// from other apps' Keychain items) and an accessibility class that allows the
/// daemon to read the key after the user has unlocked the session once at boot.
///
/// True Secure Enclave key generation (private key never leaves the SEP) is a
/// future enhancement requiring a native method channel; see README for the
/// roadmap. Today the private key seed is encrypted at rest by the Keychain.
class SecureStorageKeychainBackend implements KeychainBackend {
  SecureStorageKeychainBackend({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  // Isolate QCopy credentials under a stable account name, and make them
  // accessible after first unlock (background-daemon friendly).
  static const MacOsOptions _macOsOptions = MacOsOptions(
    accountName: 'qcopy.qcopy_desktop',
    accessibility: KeychainAccessibility.first_unlock,
  );

  @override
  Future<String?> read(String key) =>
      _storage.read(key: key, mOptions: _macOsOptions);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value, mOptions: _macOsOptions);

  @override
  Future<void> delete(String key) =>
      _storage.delete(key: key, mOptions: _macOsOptions);
}
