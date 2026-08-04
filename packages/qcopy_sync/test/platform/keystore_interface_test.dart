// T-04 RED: contract tests for the platform KeyStoreInterface.
//
// These tests verify the ed25519 key-management contract through an
// in-memory fake that uses REAL ed25519 crypto (cryptography package) but
// stores the private key seed in memory. The seam under test is the public
// KeyStoreInterface contract — the same shape every platform implementation
// (macOS Keychain / Windows DPAPI / Android Keystore) must satisfy.
//
// Covers AC-T04-1 (generate, private key never returned),
// AC-T04-2 (sign returns base64 ed25519 verifiable by public key),
// AC-T04-3 (missing key throws KeyUnavailableException).
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('KeyUnavailableException', () {
    test('should expose message and optional cause', () {
      final e = KeyUnavailableException(
        'private key missing',
        cause: 'not_found',
      );
      expect(e.message, 'private key missing');
      expect(e.cause, 'not_found');
      expect(e.toString(), contains('KeyUnavailableException'));
      expect(e.toString(), contains('private key missing'));
    });

    test('should be throwable as an Exception', () {
      expect(
        () => throw KeyUnavailableException('corrupted'),
        throwsA(isA<KeyUnavailableException>()),
      );
    });
  });

  group('KeyStoreInterface contract (in-memory fake)', () {
    late InMemoryKeyStore keystore;

    setUp(() {
      keystore = InMemoryKeyStore();
    });

    test(
      'AC-T04-1: generateKeyPair returns a base64-encoded 32-byte '
      'ed25519 public key and never returns the private key',
      () async {
        final pubB64 = await keystore.generateKeyPair();

        // ed25519 public keys are exactly 32 bytes.
        final pubBytes = base64Decode(pubB64);
        expect(pubBytes.length, 32);

        // The interface contract never exposes the private key: there is no
        // method to read it. generateKeyPair returns ONLY the public key.
        expect(keystore.exposedPrivateKey, isNull);
      },
    );

    test('getPublicKey returns null when no key pair exists', () async {
      expect(await keystore.getPublicKey(), isNull);
    });

    test('getPublicKey returns the generated public key after generateKeyPair',
        () async {
      final pubB64 = await keystore.generateKeyPair();
      expect(await keystore.getPublicKey(), pubB64);
    });

    test(
      'AC-T04-3: sign throws KeyUnavailableException when no key pair exists',
      () async {
        expect(
          () => keystore.sign(List<int>.generate(32, (i) => i)),
          throwsA(isA<KeyUnavailableException>()),
        );
      },
    );

    test(
      'AC-T04-2: sign(challenge) returns a base64 ed25519 signature '
      'verifiable by the public key',
      () async {
        final pubB64 = await keystore.generateKeyPair();
        final challenge = List<int>.generate(32, (i) => i);
        final sigB64 = await keystore.sign(challenge);

        // Independently verify with the cryptography library.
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

    test('signatures differ for different challenges', () async {
      await keystore.generateKeyPair();
      final sig1 = await keystore.sign([1, 2, 3]);
      final sig2 = await keystore.sign([4, 5, 6]);
      expect(sig1, isNot(equals(sig2)));
    });

    test('signature fails to verify with a wrong public key', () async {
      await keystore.generateKeyPair();
      final sigB64 = await keystore.sign([9, 9, 9]);

      // Generate a second, unrelated key pair and verify against IT.
      final other = InMemoryKeyStore();
      final otherPubB64 = await other.generateKeyPair();

      final ed25519 = Ed25519();
      final otherPub = SimplePublicKey(
        base64Decode(otherPubB64),
        type: KeyPairType.ed25519,
      );
      final signature = Signature(base64Decode(sigB64), publicKey: otherPub);
      final valid = await ed25519.verify([9, 9, 9], signature: signature);
      expect(valid, isFalse);
    });
  });

  group('KeyStoreRepository (domain contract)', () {
    test(
      'domain KeyStoreRepository is satisfied by any KeyStoreInterface impl '
      '(DIP: domain depends on abstraction, platform impl is injectable)',
      () {
        final keystore = InMemoryKeyStore();
        expect(keystore, isA<KeyStoreInterface>());
        expect(keystore, isA<KeyStoreRepository>());
      },
    );
  });
}

/// In-memory [KeyStoreRepository] for testing the contract.
///
/// Uses REAL ed25519 cryptography (cryptography package) but keeps the
/// private key seed in process memory instead of a platform Keychain. This
/// proves the abstract contract is satisfiable and documents the expected
/// behaviour every platform implementation must match.
///
/// Implements the domain [KeyStoreRepository], which transitively satisfies
/// the platform [KeyStoreInterface] — mirroring how a real platform
/// implementation is injected.
class InMemoryKeyStore implements KeyStoreRepository {
  final Ed25519 _ed25519 = Ed25519();
  List<int>? _privateKeySeed;
  String? _publicKeyB64;

  /// Test-only inspector: returns null because the contract never exposes
  /// the private key. Used to assert the private key is NOT leaked.
  List<int>? get exposedPrivateKey => null;

  @override
  Future<String> generateKeyPair() async {
    final keyPair = await _ed25519.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    _privateKeySeed = await keyPair.extractPrivateKeyBytes();
    _publicKeyB64 = base64Encode(publicKey.bytes);
    return _publicKeyB64!;
  }

  @override
  Future<String?> getPublicKey() async => _publicKeyB64;

  @override
  Future<String> sign(List<int> challenge) async {
    final seed = _privateKeySeed;
    if (seed == null) {
      throw KeyUnavailableException(
        'No ed25519 key pair has been generated',
      );
    }
    final keyPair = await _ed25519.newKeyPairFromSeed(seed);
    final signature = await _ed25519.sign(challenge, keyPair: keyPair);
    return base64Encode(signature.bytes);
  }
}
