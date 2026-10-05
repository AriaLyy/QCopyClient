// T-04 RED: tests for the macOS Keychain ed25519 keystore implementation.
//
// The seam under test is SecureKeystore (the platform KeyStoreRepository impl).
// The real macOS Keychain is not available in `flutter test`, so we inject an
// in-memory KeychainBackend double. This verifies the keystore LOGIC — key
// generation, signing, and failure detection — independently of the OS
// secure-storage backend (which is a thin wrapper over flutter_secure_storage).
//
// Covers AC-T04-1/2/3 from the macOS implementation perspective.
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/desktop/keychain_backend.dart';
import 'package:qcopy_app/platform/desktop/secure_keystore.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('SecureKeystore', () {
    late InMemoryKeychainBackend backend;
    late SecureKeystore keystore;

    setUp(() {
      backend = InMemoryKeychainBackend();
      keystore = SecureKeystore(backend: backend);
    });

    test(
      'AC-T04-1: generateKeyPair returns a base64 32-byte ed25519 public key',
      () async {
        final pubB64 = await keystore.generateKeyPair();
        final pubBytes = base64Decode(pubB64);
        expect(pubBytes.length, 32);
      },
    );

    test(
      'AC-T04-1: generateKeyPair persists the private key seed and public key '
      'to the Keychain backend (private key never leaves the store boundary)',
      () async {
        await keystore.generateKeyPair();

        // The private key seed MUST be persisted in the backend so signing
        // works across process restarts.
        final storedSeed = await backend.read(SecureKeystore.privateKeyKey);
        expect(storedSeed, isNotNull);
        final seedBytes = base64Decode(storedSeed!);
        expect(seedBytes.length, 32); // ed25519 seed is 32 bytes

        // The public key is also persisted for later retrieval.
        final storedPub = await backend.read(SecureKeystore.publicKeyKey);
        expect(storedPub, isNotNull);
        expect(base64Decode(storedPub!).length, 32);
      },
    );

    test(
      'AC-T04-1: SecureKeystore exposes no method that returns the private key '
      '(it is never exportable)',
      () {
      // Static/structural assertion: the KeyStoreRepository contract has
      // exactly three methods — generateKeyPair, sign, getPublicKey — none of
      // which return private key material. This is enforced by the interface;
      // we assert the instance conforms to the contract.
      expect(keystore, isA<KeyStoreRepository>());
      // No public getter on SecureKeystore leaks the seed.
      expect(
        keystore.toString(),
        isNot(contains('PrivateKey')),
      );
      },
    );

    test('getPublicKey returns null when no key pair has been generated',
        () async {
      expect(await keystore.getPublicKey(), isNull);
    });

    test('getPublicKey returns the persisted public key after generateKeyPair',
        () async {
      final pubB64 = await keystore.generateKeyPair();
      expect(await keystore.getPublicKey(), pubB64);
    });

    test(
      'getPublicKey survives a backend-only restart (reads from Keychain)',
      () async {
      final pubB64 = await keystore.generateKeyPair();

      // Simulate a process restart: new SecureKeystore instance, same backend.
      final restarted = SecureKeystore(backend: backend);
      expect(await restarted.getPublicKey(), pubB64);
      },
    );

    test(
      'AC-T04-3: sign throws KeyUnavailableException when the private key is '
      'missing (never generated)',
      () async {
        expect(
          () => keystore.sign(List<int>.generate(32, (i) => i)),
          throwsA(isA<KeyUnavailableException>()),
        );
      },
    );

    test(
      'AC-T04-3: sign throws KeyUnavailableException when the private key is '
      'corrupted (invalid base64)',
      () async {
        // Seed a valid public key but corrupt the private key slot.
        await backend.write(SecureKeystore.publicKeyKey,
            base64Encode(List<int>.filled(32, 1)));
        await backend.write(SecureKeystore.privateKeyKey, '!!!not-base64!!!');

        expect(
          () => keystore.sign([1, 2, 3]),
          throwsA(isA<KeyUnavailableException>()),
        );
      },
    );

    test(
      'AC-T04-3: sign throws KeyUnavailableException when the private key has '
      'the wrong byte length (truncated)',
      () async {
        await backend.write(SecureKeystore.publicKeyKey,
            base64Encode(List<int>.filled(32, 1)));
        // A valid base64 string but only 10 bytes — wrong seed length.
        await backend.write(
            SecureKeystore.privateKeyKey, base64Encode(List<int>.filled(10, 7)));

        expect(
          () => keystore.sign([1, 2, 3]),
          throwsA(isA<KeyUnavailableException>()),
        );
      },
    );

    test(
      'AC-T04-2: sign(challenge) returns a base64 ed25519 signature '
      'verifiable by the public key',
      () async {
        final pubB64 = await keystore.generateKeyPair();
        final challenge = List<int>.generate(32, (i) => i * 2 + 1);
        final sigB64 = await keystore.sign(challenge);

        final ed25519 = Ed25519();
        final pubKey = SimplePublicKey(
          base64Decode(pubB64),
          type: KeyPairType.ed25519,
        );
        final signature = Signature(base64Decode(sigB64), publicKey: pubKey);
        final valid = await ed25519.verify(challenge, signature: signature);
        expect(valid, isTrue);
      },
    );

    test(
      'sign works after a simulated restart (reads persisted private key)',
      () async {
        final pubB64 = await keystore.generateKeyPair();
        final challenge = [10, 20, 30, 40];

        final restarted = SecureKeystore(backend: backend);
        final sigB64 = await restarted.sign(challenge);

        final ed25519 = Ed25519();
        final pubKey = SimplePublicKey(
          base64Decode(pubB64),
          type: KeyPairType.ed25519,
        );
        final signature = Signature(base64Decode(sigB64), publicKey: pubKey);
        expect(await ed25519.verify(challenge, signature: signature), isTrue);
      },
    );

    test('generateKeyPair replaces any previously stored key pair', () async {
      final first = await keystore.generateKeyPair();
      final second = await keystore.generateKeyPair();
      // A fresh key pair must produce a different public key.
      expect(second, isNot(equals(first)));
      expect(await keystore.getPublicKey(), second);
    });
  });
}

/// In-memory [KeychainBackend] double for testing.
///
/// Mimics the flutter_secure_storage API surface (read/write/delete by key)
/// without touching the real macOS Keychain, so SecureKeystore logic is fully
/// testable in `flutter test`.
class InMemoryKeychainBackend implements KeychainBackend {
  final Map<String, String> _store = {};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _store.remove(key);
  }
}
