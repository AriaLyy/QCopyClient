/// File-backed [SecureStorageBackend] for desktop hosts — replaces the macOS
/// Keychain / Windows DPAPI path that used to sit behind
/// `flutter_secure_storage`.
///
/// Why it left the Keychain: the plugin defaults to the *data-protection*
/// keychain, which derives its access group from the code-signing identity, so
/// every call from an ad-hoc signed build fails with -34018
/// (errSecMissingEntitlement). The classic-keychain fallback works but re-prompts
/// for Keychain access on every rebuild, because each build has a new cdhash.
/// Neither failure mode is worth what the Keychain was buying here.
///
/// What this does guarantee: files are created 0600 inside a 0700 directory
/// under the app-support directory, so only this user can read them — the same
/// practical bar an *unlocked* login keychain set. What it does not guarantee:
/// the ed25519 seed stays exportable to anyone with your account. Real
/// non-exportability means Secure Enclave (macOS) / TPM (Windows) / hardware
/// Keystore (Android), which is separate work.
///
/// The stored values are one revocable device key seed plus four public values
/// (server fingerprint, device id, hub address, server cert PEM); the hub can
/// revoke the device at any time, which bounds the value of a stolen seed.
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:qcopy_app/platform/secure_storage_backend.dart';

/// Sub-directory (under app-support) holding the credential files.
const String _credentialsDirName = 'credentials';

/// Keys that are safe to use verbatim as a file name.
final RegExp _fileNameSafe = RegExp(r'^[A-Za-z0-9._-]+$');

/// Desktop [SecureStorageBackend] storing one value per file.
class DesktopSecretStore implements SecureStorageBackend {
  /// Uses the app-support directory unless [directory] overrides it (tests).
  DesktopSecretStore({Future<Directory> Function()? directory})
      : _directory = directory ?? _defaultDirectory;

  final Future<Directory> Function() _directory;
  Directory? _root;

  static Future<Directory> _defaultDirectory() async {
    final support = await getApplicationSupportDirectory();
    return _ensurePrivateDirectory(
      Directory('${support.path}${Platform.pathSeparator}$_credentialsDirName'),
    );
  }

  /// Creates [dir] (and parents) and restricts it to the owning user.
  static Future<Directory> _ensurePrivateDirectory(Directory dir) async {
    if (!await dir.exists()) {
      await dir.create(recursive: true);
      await _restrictMode(dir.path, '700');
    }
    return dir;
  }

  Future<Directory> _rootOrThrow() async => _root ??= await _directory();

  File _fileFor(Directory root, String key) {
    if (!_fileNameSafe.hasMatch(key) || key.contains('..')) {
      // Keys come from constants today, but a future caller could pass user
      // input, and this class writes files by name.
      throw ArgumentError.value(
        key,
        'key',
        'must be usable as a file name (letters, digits, dot, dash, underscore)',
      );
    }
    return File('${root.path}${Platform.pathSeparator}$key');
  }

  @override
  Future<String?> read(String key) async {
    final file = _fileFor(await _rootOrThrow(), key);
    try {
      return await file.readAsString();
    } on FileSystemException {
      return null; // absent reads as null, matching the keychain behaviour
    }
  }

  @override
  Future<void> write(String key, String value) async {
    final root = await _rootOrThrow();
    final target = _fileFor(root, key);
    // Write-then-rename: a crash mid-write cannot leave a truncated seed
    // behind, which the keystore would read back as corruption.
    final staging = File('${target.path}.tmp');
    await staging.writeAsString(value, flush: true);
    await _restrictMode(staging.path, '600');
    await staging.rename(target.path);
  }

  @override
  Future<void> delete(String key) async {
    final file = _fileFor(await _rootOrThrow(), key);
    if (await file.exists()) {
      await file.delete();
    }
  }
}

/// Restricts [path] to the owning user on POSIX hosts.
///
/// Dart exposes no file-mode API, so this shells out to `chmod`. Writes are
/// rare (pairing and first run), so the process spawn costs nothing measurable.
/// Windows needs nothing: the per-user app-data directory already carries the
/// ACL, and `chmod` does not exist there.
Future<void> _restrictMode(String path, String mode) async {
  if (Platform.isWindows) return;
  await Process.run('chmod', [mode, path]);
}
