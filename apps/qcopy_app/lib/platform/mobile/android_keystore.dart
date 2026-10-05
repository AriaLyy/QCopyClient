/// Android implementation of the kernel ed25519 keystore contract (T-26 / M2).
///
/// Mirrors the desktop `MacosKeystore` pattern: the ed25519 logic (generate /
/// sign / public-key retrieval) lives in this class, while the raw secure
/// storage access is delegated to a [SecureStorageBackend] sub-seam (DIP).
/// Production wires [FlutterSecureStorageBackend] — flutter_secure_storage
/// with `EncryptedSharedPreferences`, whose AES-GCM keys are held inside the
/// Android Keystore (AC-T26-1: "Android Keystore 加密的 secure storage").
/// Tests inject an in-memory double so the logic runs on the host VM without
/// platform channels (LSP: same contract, different backend).
///
/// Security invariants (terminal PRD BR-T05 / US-T08 AC5):
///   - The ed25519 private key seed is stored ONLY inside the secure-storage
///     boundary. It is never returned by any method, never persisted to the
///     app database (SQLite), and never written to logs — including object
///     dumps ([toString] is a fixed constant).
///   - Only the base64 public key and base64 signatures leave this class.
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Minimal read/write/delete contract over the Android secure store.
///
/// Mirrors the subset of the flutter_secure_storage API that
/// [AndroidKeystore] needs. Keeping it narrow (ISP) lets tests swap in an
/// in-memory double and keeps the production backend a thin adapter.
abstract class SecureStorageBackend {
  /// Reads the value for [key], or null if absent.
  Future<String?> read(String key);

  /// Writes [value] for [key], overwriting any previous value.
  Future<void> write(String key, String value);

  /// Deletes the value for [key] (no-op if absent).
  Future<void> delete(String key);
}

/// Production [SecureStorageBackend] backed by flutter_secure_storage.
///
/// `AndroidOptions(encryptedSharedPreferences: true)` enables
/// EncryptedSharedPreferences: values are encrypted with AES256-GCM under
/// keys that live in the Android Keystore, and the dataset is tied to the
/// app's signing identity (reinstall/device switch wipes it — which is
/// exactly the AC-T26-2 missing-key scenario the session layer handles).
class FlutterSecureStorageBackend implements SecureStorageBackend {
  /// Creates the production backend.
  FlutterSecureStorageBackend({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const AndroidOptions _androidOptions =
      AndroidOptions(encryptedSharedPreferences: true);

  @override
  Future<String?> read(String key) =>
      _storage.read(key: key, aOptions: _androidOptions);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value, aOptions: _androidOptions);

  @override
  Future<void> delete(String key) =>
      _storage.delete(key: key, aOptions: _androidOptions);
}

/// Android-platform ed25519 keystore.
///
/// Implements the kernel [KeyStoreRepository] (which transitively satisfies
/// [KeyStoreInterface]), so it is directly injectable wherever the sync core
/// expects a keystore (pairing, AUTH handshake).
class AndroidKeystore implements KeyStoreRepository {
  /// Constructs a keystore backed by [backend].
  ///
  /// Pass a [FlutterSecureStorageBackend] in production; pass an in-memory
  /// double in tests.
  AndroidKeystore({required SecureStorageBackend backend}) : _backend = backend;

  final SecureStorageBackend _backend;
  final Ed25519 _ed25519 = Ed25519();

  /// Secure-storage slot for the ed25519 private key seed (base64, 32 bytes).
  static const String privateKeyKey = 'qcopy.ed25519.seed';

  /// Secure-storage slot for the ed25519 public key (base64, 32 bytes).
  static const String publicKeyKey = 'qcopy.ed25519.pubkey';

  /// Expected ed25519 seed length in bytes.
  static const int seedLength = 32;

  @override
  Future<String> generateKeyPair() async {
    final keyPair = await _ed25519.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    final seed = await keyPair.extractPrivateKeyBytes();

    // Persist to secure storage. The seed is base64-encoded for storage; the
    // raw bytes never leave this method and are never logged.
    await _backend.write(privateKeyKey, base64Encode(seed));
    await _backend.write(publicKeyKey, base64Encode(publicKey.bytes));

    return base64Encode(publicKey.bytes);
  }

  @override
  Future<String?> getPublicKey() => _backend.read(publicKeyKey);

  @override
  Future<String> sign(List<int> challenge) async {
    final seedB64 = await _readPrivateKeySeed();
    if (seedB64 == null) {
      throw KeyUnavailableException(
        'ed25519 private key not found in secure storage',
        cause: 'not_found',
      );
    }

    // Decode and validate the seed. Corruption (invalid base64 or wrong
    // length) must surface as KeyUnavailableException (AC-T26-2) so callers
    // route the user to re-pairing (US-T08 AC9).
    final seed = _tryDecodeBase64(seedB64);
    if (seed == null || seed.length != seedLength) {
      throw KeyUnavailableException(
        'ed25519 private key in secure storage is corrupted',
        cause: 'corrupted',
      );
    }

    final keyPair = await _ed25519.newKeyPairFromSeed(seed);
    final signature = await _ed25519.sign(challenge, keyPair: keyPair);
    return base64Encode(signature.bytes);
  }

  /// Reads the stored seed, wrapping backend failures (e.g. a
  /// flutter_secure_storage PlatformException on Android) as
  /// [KeyUnavailableException] so the kernel contract — sign throws
  /// KeyUnavailableException when signing is impossible — always holds.
  Future<String?> _readPrivateKeySeed() async {
    try {
      return await _backend.read(privateKeyKey);
    } catch (e) {
      throw KeyUnavailableException(
        'secure storage backend failed while reading the private key',
        cause: e,
      );
    }
  }

  /// Decodes [b64] as base64, returning null on failure (corruption
  /// sentinel). Kept private so no caller can obtain raw key material via
  /// this class.
  static List<int>? _tryDecodeBase64(String b64) {
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }

  /// Fixed toString that never includes key material (BR-T05: the private
  /// key never enters logs, even accidentally via object dumps).
  @override
  String toString() => 'AndroidKeystore';
}
