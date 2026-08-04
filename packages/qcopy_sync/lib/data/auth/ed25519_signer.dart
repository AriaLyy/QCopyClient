// T-06 / T-F03: ed25519 signing adapter for the AUTH handshake.
//
// Thin adapter over [KeyStoreInterface] that produces ed25519 signatures for
// the AUTH three-step challenge-response (protocol contract §3.1 step 3):
//
//   signature = ed25519_sign(server_challenge, device_privkey)  → base64
//
// The private key never leaves the platform keystore (BR-T05). This class
// exists to give the auth handshake a focused, domain-typed signing surface
// that is independently testable and mockable, separate from the keystore's
// key-management responsibilities (ISP).
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:convert';

import '../../platform/keystore_interface.dart';

/// Signs challenges with the device's ed25519 private key for the AUTH
/// handshake (contract §3.1).
///
/// The signer delegates to an injected [KeyStoreInterface] (DIP): it never
/// touches the raw private key itself. The keystore returns a base64-encoded
/// 64-byte ed25519 signature, which this class passes through unchanged.
///
/// Usage:
/// ```
/// final signer = Ed25519Signer(keystore);
/// final signature = await signer.signChallenge(serverChallengeHex);
/// ```
class Ed25519Signer {
  /// Creates a signer backed by [keystore].
  const Ed25519Signer(this._keystore);

  final KeyStoreInterface _keystore;

  /// Signs a hex-encoded challenge string with the device private key.
  ///
  /// The challenge (e.g. `server_challenge` from AUTH_CHALLENGE, a 32-byte hex
  /// string per contract §3.1) is signed as its UTF-8 byte representation,
  /// consistent with the REST canonical-string signing approach in RestSigner.
  ///
  /// Returns a base64-encoded 64-byte ed25519 signature.
  ///
  /// Throws [KeyUnavailableException] if no key pair exists or the stored key
  /// is corrupted.
  Future<String> signChallenge(String challengeHex) {
    return _keystore.sign(utf8.encode(challengeHex));
  }

  /// Signs raw [data] bytes with the device private key.
  ///
  /// Returns a base64-encoded 64-byte ed25519 signature.
  Future<String> sign(List<int> data) => _keystore.sign(data);
}
