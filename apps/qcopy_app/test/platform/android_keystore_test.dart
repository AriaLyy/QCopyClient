// T-26 RED: contract tests for AndroidKeystore — the Android secure-storage
// ed25519 keystore adapter.
//
// Seam under test: AndroidKeystore (the kernel [KeyStoreInterface] /
// [KeyStoreRepository] implementation for Android). The real secure storage
// (flutter_secure_storage → EncryptedSharedPreferences, keys in the Android
// Keystore) is unavailable in `flutter test`, so the [SecureStorageBackend]
// sub-seam is injected with an in-memory double. This verifies the keystore
// LOGIC — generation, signing, corruption detection — on the host VM (LSP:
// the fake satisfies the same contract the production backend will).
//
// Covers AC-T26-1 (private key stays inside the storage boundary, never in
// any API output) and AC-T26-2 (missing/corrupted key →
// KeyUnavailableException for the session layer to route to re-pairing).
import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

void main() {
  group('AndroidKeystore', () {
    late InMemorySecureStorageBackend backend;
    late AndroidKeystore keystore;

    setUp(() {
      backend = InMemorySecureStorageBackend();
      keystore = AndroidKeystore(backend: backend);
    });

    // -----------------------------------------------------------------
    // AC-T26-1: generate → sign → getPublicKey happy path
    // -----------------------------------------------------------------

    test(
        'AC-T26-1: generateKeyPair returns a base64 32-byte ed25519 public key',
        () async {
      final pubB64 = await keystore.generateKeyPair();
      final pubBytes = base64Decode(pubB64);
      expect(pubBytes.length, 32);
    });

    test(
        'AC-T26-1: generateKeyPair persists the seed and public key in the '
        'secure-storage backend (the only place the private key lives)',
        () async {
      await keystore.generateKeyPair();

      // The private key seed MUST be persisted in the backend so signing
      // survives process restarts; it must be a 32-byte seed, base64-encoded.
      final storedSeed =
          await backend.read(AndroidKeystore.privateKeyKey);
      expect(storedSeed, isNotNull);
      final seedBytes = base64Decode(storedSeed!);
      expect(seedBytes.length, AndroidKeystore.seedLength);

      final storedPub = await backend.read(AndroidKeystore.publicKeyKey);
      expect(storedPub, isNotNull);
      expect(base64Decode(storedPub!).length, 32);
    });

    test(
        'AC-T26-1: no API output ever carries the private key material',
        () async {
      final pubB64 = await keystore.generateKeyPair();
      final sigB64 =
          await keystore.sign(List<int>.generate(32, (i) => i));

      final storedSeed =
          (await backend.read(AndroidKeystore.privateKeyKey))!;

      // The stored seed (as stored, or as raw bytes) never equals any value
      // the keystore hands out; outputs are public key (32B) and signature
      // (64B), never the 32-byte seed.
      expect(pubB64, isNot(equals(storedSeed)));
      expect(sigB64, isNot(equals(storedSeed)));
      expect(base64Decode(pubB64), isNot(equals(base64Decode(storedSeed))));
      // Object dumps never include key material either.
      expect(keystore.toString(), isNot(contains(storedSeed)));
      expect(keystore.toString(), 'AndroidKeystore');
    });

    test(
        'AC-T26-1: the contract surface is exactly the kernel keystore '
        'interface (generateKeyPair / sign / getPublicKey — nothing exposes '
        'the private key)',
        () {
      expect(keystore, isA<KeyStoreInterface>());
      expect(keystore, isA<KeyStoreRepository>());
    });

    test(
        'AC-T26-1: sign(challenge) returns a base64 ed25519 signature '
        'verifiable by the generated public key',
        () async {
      final pubB64 = await keystore.generateKeyPair();
      final challenge = List<int>.generate(32, (i) => i * 2 + 1);
      final sigB64 = await keystore.sign(challenge);
      expect(base64Decode(sigB64).length, 64);

      final ed25519 = Ed25519();
      final pubKey = SimplePublicKey(
        base64Decode(pubB64),
        type: KeyPairType.ed25519,
      );
      final signature = Signature(base64Decode(sigB64), publicKey: pubKey);
      expect(await ed25519.verify(challenge, signature: signature), isTrue);
    });

    test('sign works with an empty challenge (boundary: zero-length input)',
        () async {
      final pubB64 = await keystore.generateKeyPair();
      final sigB64 = await keystore.sign(const []);

      final ed25519 = Ed25519();
      final pubKey = SimplePublicKey(
        base64Decode(pubB64),
        type: KeyPairType.ed25519,
      );
      final signature = Signature(base64Decode(sigB64), publicKey: pubKey);
      expect(await ed25519.verify(const [], signature: signature), isTrue);
    });

    test(
        'sign works after a simulated process restart (reads the persisted '
        'seed from secure storage)',
        () async {
      final pubB64 = await keystore.generateKeyPair();
      final challenge = [10, 20, 30, 40];

      final restarted = AndroidKeystore(backend: backend);
      final sigB64 = await restarted.sign(challenge);

      final ed25519 = Ed25519();
      final pubKey = SimplePublicKey(
        base64Decode(pubB64),
        type: KeyPairType.ed25519,
      );
      final signature = Signature(base64Decode(sigB64), publicKey: pubKey);
      expect(await ed25519.verify(challenge, signature: signature), isTrue);
    });

    test('generateKeyPair replaces any previously stored key pair', () async {
      final first = await keystore.generateKeyPair();
      final second = await keystore.generateKeyPair();
      expect(second, isNot(equals(first)));
      expect(await keystore.getPublicKey(), second);
    });

    test(
        'getPublicKey returns null before any key pair exists (boundary: '
        'first run)',
        () async {
      expect(await keystore.getPublicKey(), isNull);
    });

    test(
        'getPublicKey returns the persisted public key after generateKeyPair '
        'and survives a restart',
        () async {
      final pubB64 = await keystore.generateKeyPair();
      expect(await keystore.getPublicKey(), pubB64);

      final restarted = AndroidKeystore(backend: backend);
      expect(await restarted.getPublicKey(), pubB64);
    });

    // -----------------------------------------------------------------
    // AC-T26-2: missing / corrupted key → KeyUnavailableException
    // -----------------------------------------------------------------

    test(
        'AC-T26-2: sign throws KeyUnavailableException when no key pair was '
        'ever generated',
        () async {
      await expectLater(
        keystore.sign(List<int>.generate(32, (i) => i)),
        throwsA(isA<KeyUnavailableException>()),
      );
    });

    test(
        'AC-T26-2: sign throws KeyUnavailableException after the stored seed '
        'is deleted (reinstall / device switch wipes secure storage)',
        () async {
      await keystore.generateKeyPair();
      await backend.delete(AndroidKeystore.privateKeyKey);

      await expectLater(
        keystore.sign([1, 2, 3]),
        throwsA(
          isA<KeyUnavailableException>()
              .having((e) => e.cause, 'cause sentinel', 'not_found'),
        ),
      );
    });

    test(
        'AC-T26-2: sign throws KeyUnavailableException when the stored seed '
        'is corrupted (invalid base64)',
        () async {
      await backend.write(AndroidKeystore.publicKeyKey,
          base64Encode(List<int>.filled(32, 1)));
      await backend.write(AndroidKeystore.privateKeyKey, '!!!not-base64!!!');

      await expectLater(
        keystore.sign([1, 2, 3]),
        throwsA(
          isA<KeyUnavailableException>()
              .having((e) => e.cause, 'cause sentinel', 'corrupted'),
        ),
      );
    });

    test(
        'AC-T26-2: sign throws KeyUnavailableException when the stored seed '
        'has the wrong byte length (truncated)',
        () async {
      await backend.write(AndroidKeystore.publicKeyKey,
          base64Encode(List<int>.filled(32, 1)));
      await backend.write(AndroidKeystore.privateKeyKey,
          base64Encode(List<int>.filled(10, 7)));

      await expectLater(
        keystore.sign([1, 2, 3]),
        throwsA(isA<KeyUnavailableException>()),
      );
    });

    test(
        'AC-T26-2: sign surfaces a secure-storage backend failure as '
        'KeyUnavailableException instead of a raw platform error '
        '(flutter_secure_storage can throw PlatformException on Android)',
        () async {
      final failing = _ThrowingSecureStorageBackend();
      final keystoreWithFailingBackend =
          AndroidKeystore(backend: failing);

      await expectLater(
        keystoreWithFailingBackend.sign([1, 2, 3]),
        throwsA(
          isA<KeyUnavailableException>().having(
              (e) => e.cause, 'wraps the original backend error', isNotNull),
        ),
      );
    });
  });
}

/// In-memory [SecureStorageBackend] double for testing.
///
/// Mimics the flutter_secure_storage API surface (read/write/delete by key)
/// without touching the real Android Keystore-backed storage, so the
/// keystore logic is fully testable in `flutter test` on the host VM.
class InMemorySecureStorageBackend implements SecureStorageBackend {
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

/// Backend double whose reads always fail, simulating a platform-channel
/// error from flutter_secure_storage (e.g. corrupted EncryptedSharedPreferences).
class _ThrowingSecureStorageBackend implements SecureStorageBackend {
  @override
  Future<String?> read(String key) async => throw Exception('channel down');

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}
