/// Desktop implementation of [KeyStoreRepository] (the ed25519 keystore).
///
/// Uses the cryptography package for ed25519 key generation and signing, and
/// persists the private key seed + public key in the OS secure store via a
/// [KeychainBackend]. On supported hardware the production backend targets
/// the Secure Enclave (see README); otherwise the Keychain provides
/// hardware-encrypted at-rest protection.
///
/// Security invariants (terminal PRD BR-T05 / auth PRD BR-P05):
///   - The private key is NEVER returned by any method, NEVER written to the
///     app database (SQLite), and NEVER written to logs.
///   - Only the base64 public key and base64 signatures leave this class.
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

import 'keychain_backend.dart';

/// Platform-neutral desktop ed25519 keystore (macOS Keychain / Windows DPAPI
/// behind [KeychainBackend]).
///
/// Implements the domain [KeyStoreRepository] (which transitively satisfies
/// the platform [KeyStoreInterface]), so it is directly injectable wherever
/// the kernel expects a keystore.
class SecureKeystore implements KeyStoreRepository {
  /// Constructs a keystore backed by [backend].
  ///
  /// Pass a [SecureStorageKeychainBackend] in production; pass an in-memory
  /// double in tests.
  SecureKeystore({required KeychainBackend backend}) : _backend = backend;

  final KeychainBackend _backend;
  final Ed25519 _ed25519 = Ed25519();

  /// Keychain slot for the ed25519 private key seed (base64-encoded 32 bytes).
  static const String privateKeyKey = 'qcopy.ed25519.seed';

  /// Keychain slot for the ed25519 public key (base64-encoded 32 bytes).
  static const String publicKeyKey = 'qcopy.ed25519.pubkey';

  /// Expected ed25519 seed length in bytes.
  static const int seedLength = 32;

  @override
  Future<String> generateKeyPair() async {
    final keyPair = await _ed25519.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    final seed = await keyPair.extractPrivateKeyBytes();

    // Persist to the Keychain. The seed is base64-encoded for storage; the
    // raw bytes never leave this method and are never logged.
    await _backend.write(privateKeyKey, base64Encode(seed));
    await _backend.write(publicKeyKey, base64Encode(publicKey.bytes));

    return base64Encode(publicKey.bytes);
  }

  @override
  Future<String?> getPublicKey() => _backend.read(publicKeyKey);

  @override
  Future<String> sign(List<int> challenge) async {
    final seedB64 = await _backend.read(privateKeyKey);
    if (seedB64 == null) {
      throw KeyUnavailableException(
        'ed25519 private key not found in Keychain',
        cause: 'not_found',
      );
    }

    // Decode and validate the seed. Corruption (invalid base64 or wrong
    // length) must be detected and surfaced as KeyUnavailableException
    // (AC-T04-3) so callers can route the user to re-pairing.
    final seed = _tryDecodeBase64(seedB64);
    if (seed == null || seed.length != seedLength) {
      throw KeyUnavailableException(
        'ed25519 private key in Keychain is corrupted',
        cause: 'corrupted',
      );
    }

    final keyPair = await _ed25519.newKeyPairFromSeed(seed);
    final signature = await _ed25519.sign(challenge, keyPair: keyPair);
    return base64Encode(signature.bytes);
  }

  /// Decodes [b64] as base64, returning null on failure (corruption sentinel).
  /// Kept private so no caller can obtain raw key material via this class.
  static List<int>? _tryDecodeBase64(String b64) {
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }

  /// Fixed toString that never includes key material (BR-T05: private key
  /// never enters logs, even accidentally via object dumps).
  @override
  String toString() => 'SecureKeystore';
}
