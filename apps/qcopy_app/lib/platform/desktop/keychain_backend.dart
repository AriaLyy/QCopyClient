/// Abstract secure-store backend for the desktop keystore.
///
/// Decouples [SecureKeystore] from the concrete storage mechanism so the
/// keystore logic is unit-testable with an in-memory double (no real secure
/// store required in `flutter test`). The production implementation
/// ([SecureStorageKeychainBackend]) wraps flutter_secure_storage, which uses
/// the macOS Keychain / Windows DPAPI under the hood.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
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
/// Per-host backing stores:
///
/// * macOS — Keychain items under a dedicated account name
///   ([macOsOptions], `qcopy.qcopy_desktop`) with `first_unlock`
///   accessibility so the background daemon can read the key after the user
///   has unlocked the session once at boot.
/// * Windows — DPAPI-encrypted store ([windowsOptions], per-user); there is
///   no accountName/accessibility concept, so plugin defaults apply.
///
/// Both option sets are forwarded on every call; the plugin selects the one
/// matching the running platform, so the unused side is simply null.
///
/// True Secure Enclave / TEE key generation (private key never leaves the
/// secure element) is a future enhancement requiring a native method channel;
/// see README for the roadmap. Today the private key seed is encrypted at
/// rest by the OS secure store.
class SecureStorageKeychainBackend implements KeychainBackend {
  /// Creates the production backend.
  ///
  /// [isWindows] overrides host detection in tests ([visibleForTesting]
  /// seam); leave null to use `Platform.isWindows`.
  SecureStorageKeychainBackend({
    FlutterSecureStorage? storage,
    @visibleForTesting bool? isWindows,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        windowsOptions =
            (isWindows ?? Platform.isWindows) ? const WindowsOptions() : null,
        macOsOptions =
            (isWindows ?? Platform.isWindows) ? null : _defaultMacOsOptions;

  /// macOS Keychain options: isolate QCopy credentials under a stable
  /// account name, accessible after first unlock (daemon friendly).
  @visibleForTesting
  static const MacOsOptions defaultMacOsOptions = MacOsOptions(
    accountName: 'qcopy.qcopy_desktop',
    accessibility: KeychainAccessibility.first_unlock,
  );

  /// Options applied on Windows hosts (null elsewhere).
  @visibleForTesting
  final WindowsOptions? windowsOptions;

  /// Options applied on macOS hosts (null elsewhere).
  @visibleForTesting
  final MacOsOptions? macOsOptions;

  static const MacOsOptions _defaultMacOsOptions = defaultMacOsOptions;

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(
        key: key,
        mOptions: macOsOptions,
        wOptions: windowsOptions,
      );

  @override
  Future<void> write(String key, String value) => _storage.write(
        key: key,
        value: value,
        mOptions: macOsOptions,
        wOptions: windowsOptions,
      );

  @override
  Future<void> delete(String key) => _storage.delete(
        key: key,
        mOptions: macOsOptions,
        wOptions: windowsOptions,
      );
}
