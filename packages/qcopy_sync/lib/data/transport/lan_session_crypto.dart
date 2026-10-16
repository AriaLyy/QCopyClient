// LAN gateway session crypto (hub `gateway/src/crypto.rs` is the ONLY ground
// truth for this file; its module doc comments still describe XSalsa20 while
// the code was switched to XChaCha20-Poly1305 — crypto.rs:13-18 vs :20-25,
// :170-193. Do not trust the comments).
//
// Key schedule (crypto.rs:93-131, byte-exact):
//
//   shared     = X25519(clientEphPriv, serverEphPub)                        // 32 raw
//   transcript = SHA256( "qcopy-lan-v1"            // 12 ASCII bytes, lib.rs:33
//                      || server_challenge[32 raw]
//                      || client_eph_pub[32 raw]
//                      || server_eph_pub[32 raw]
//                      || fp16[16 ASCII hex chars] )
//   okm        = HKDF-SHA256(ikm = shared, salt = transcript RAW 32, info = "qcopy-session", L = 64)
//   c2s_key    = okm[0..32]   // client seals with this
//   s2c_key    = okm[32..64]  // client opens with this
//
// Two easy-to-miss details, both pinned by tests in
// `test/data/transport/lan_session_crypto_test.dart`:
//   1. The HKDF **salt is the raw 32 transcript bytes**, not its hex string. In
//      `package:cryptography` the HKDF salt parameter is confusingly named
//      `nonce`.
//   2. `fp16` enters the hash as its 16 ASCII characters (`as_bytes()` of a
//      `String`, crypto.rs:104), not as its 8 decoded bytes.
//
// Wire frame after AUTH_OK (crypto.rs:170-193 + frame.rs):
//
//   [4B BE len][ 24B random nonce || XChaCha20-Poly1305(plaintext) ]
//
// where the AEAD output is `ciphertext || 16B tag` and there is **no AAD**
// (`cipher.encrypt(nonce, plaintext)` — crypto.rs:175). Because the overhead is
// [kLanSealedOverhead] bytes, the plaintext budget for a 4 MiB frame cap is
// 4 MiB − 40.
//
// The hub reader is STATELESS: no record counter, no reorder window
// (connection.rs:163 opens each frame independently). A fresh random nonce per
// frame is therefore mandatory and safe.
//
// Directional keys (crypto.rs:153-167): the hub seals with s2c and opens c2s.
// A reflected frame — one the peer echoed back — fails the MAC check, which is
// the anti-reflection property the client must preserve too.
//
// This file is pure Dart (zero host-framework dependency).
library qcopy_sync.data.transport.lan_session_crypto;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// XChaCha20-Poly1305 nonce length, prepended to every sealed frame
/// (crypto.rs:35 SECRETBOX_OVERHEAD's nonce half).
const int kLanNonceBytes = 24;

/// Poly1305 tag length appended by the AEAD (crypto.rs:35 SECRETBOX_OVERHEAD's
/// MAC half).
const int kLanTagBytes = 16;

/// Per-frame sealed overhead: `nonce + tag`. Subtract it from the 4 MiB wire cap
/// to get the plaintext budget (frame.rs:16).
const int kLanSealedOverhead = kLanNonceBytes + kLanTagBytes;

/// Protocol identity mixed into the transcript (lib.rs:33
/// `LAN_PROTOCOL_ID`, 12 ASCII bytes).
const String kLanProtocolId = 'qcopy-lan-v1';

/// HKDF info string (crypto.rs:121 `hk.expand(b"qcopy-session", ...)`).
const String kLanHkdfInfo = 'qcopy-session';

/// Challenge / X25519 key / session key length in bytes.
const int kLanKeyBytes = 32;

/// Length of the OKM the hub expands (crypto.rs:120 `[0u8; 64]`).
const int kLanOkmBytes = 64;

/// Server certificate fingerprint length in hex chars (auth.rs:126
/// `hex::encode(&digest[..8])`).
const int kLanFingerprintHexLength = 16;

/// Raised when a sealed frame cannot be authenticated — wrong direction key,
/// tampered bytes, or a truncated frame.
///
/// In the active phase the hub treats this as fatal and hard-closes
/// (connection.rs:165-169), so the client must do the same rather than skipping
/// the frame.
class LanSessionDecryptException implements Exception {
  const LanSessionDecryptException([this.message = 'session frame failed authentication']);

  final String message;

  @override
  String toString() => 'LanSessionDecryptException: $message';
}

/// The two directional session keys (crypto.rs:108-131 `SessionKeys`).
class LanSessionKeys {
  const LanSessionKeys({
    required this.clientToServer,
    required this.serverToClient,
  });

  /// Client seals, hub opens.
  final Uint8List clientToServer;

  /// Hub seals, client opens.
  final Uint8List serverToClient;
}

/// hex(sha256(utf8(server_cert_pem)))[:16] — the TOFU pin the transcript binds.
///
/// Identical computation to the pairing client's `computeLanFingerprint`, kept
/// independent here so the transport layer does not import the pairing library.
Future<String> lanServerFingerprint16(String serverCertPem) async {
  final digest = await Sha256().hash(utf8.encode(serverCertPem));
  return _toHex(Uint8List.fromList(digest.bytes))
      .substring(0, kLanFingerprintHexLength);
}

/// Builds the transcript hash binding challenge, both ephemeral public keys and
/// the pinned fingerprint (crypto.rs:93-106).
///
/// [serverChallenge], [clientEphemeralPub] and [serverEphemeralPub] must be 32
/// raw bytes each; [fingerprintHex16] must be the 16 lowercase hex characters
/// (fed in as ASCII, exactly like Rust's `fingerprint_hex16.as_bytes()`).
Future<Uint8List> lanTranscriptHash({
  required List<int> serverChallenge,
  required List<int> clientEphemeralPub,
  required List<int> serverEphemeralPub,
  required String fingerprintHex16,
}) async {
  _expectLength(serverChallenge, kLanKeyBytes, 'serverChallenge');
  _expectLength(clientEphemeralPub, kLanKeyBytes, 'clientEphemeralPub');
  _expectLength(serverEphemeralPub, kLanKeyBytes, 'serverEphemeralPub');
  if (fingerprintHex16.length != kLanFingerprintHexLength) {
    throw ArgumentError.value(fingerprintHex16, 'fingerprintHex16',
        'must be $kLanFingerprintHexLength hex chars');
  }

  final protocolId = utf8.encode(kLanProtocolId);
  final fp = utf8.encode(fingerprintHex16);
  final input = Uint8List(
    protocolId.length +
        kLanKeyBytes * 3 +
        fp.length,
  );
  var offset = 0;
  for (final part in <List<int>>[
    protocolId,
    serverChallenge,
    clientEphemeralPub,
    serverEphemeralPub,
    fp,
  ]) {
    input.setRange(offset, offset + part.length, part);
    offset += part.length;
  }

  final digest = await Sha256().hash(input);
  return Uint8List.fromList(digest.bytes);
}

/// HKDF-SHA256 expansion into the two directional keys (crypto.rs:118-131).
///
/// [transcript] is used as the raw SALT (crypto.rs:119
/// `Hkdf::<Sha256>::new(Some(transcript), shared_secret)`); the `nonce`
/// parameter of `package:cryptography`'s HKDF is the salt.
Future<LanSessionKeys> lanDeriveSessionKeys({
  required List<int> sharedSecret,
  required List<int> transcript,
}) async {
  _expectLength(sharedSecret, kLanKeyBytes, 'sharedSecret');
  _expectLength(transcript, kLanKeyBytes, 'transcript');

  final okm = await Hkdf(hmac: Hmac.sha256(), outputLength: kLanOkmBytes)
      .deriveKey(
    secretKey: SecretKey(sharedSecret),
    nonce: transcript,
    info: utf8.encode(kLanHkdfInfo),
  );
  final bytes = Uint8List.fromList(okm.bytes);
  return LanSessionKeys(
    clientToServer: Uint8List.sublistView(bytes, 0, kLanKeyBytes),
    serverToClient: Uint8List.sublistView(bytes, kLanKeyBytes, kLanOkmBytes),
  );
}

/// X25519 Diffie-Hellman: the 32 raw shared bytes (crypto.rs:82-88).
Future<Uint8List> lanX25519SharedSecret({
  required KeyPair ephemeral,
  required List<int> peerPublicKey,
}) async {
  _expectLength(peerPublicKey, kLanKeyBytes, 'peerPublicKey');
  final remote = SimplePublicKey(peerPublicKey, type: KeyPairType.x25519);
  final secret = await X25519().sharedSecretKey(
    keyPair: ephemeral,
    remotePublicKey: remote,
  );
  return Uint8List.fromList(await secret.extractBytes());
}

/// Generates a fresh X25519 ephemeral key pair for the AUTH_PROOF exchange.
Future<KeyPair> lanNewEphemeralKeyPair() => X25519().newKeyPair();

/// Seal/open codec for one direction pair (crypto.rs:133-194 `SessionCrypto`).
///
/// The client builds it with [LanSessionCodec.clientSide]: outbound frames are
/// sealed with c2s, inbound frames are opened with s2c.
class LanSessionCodec {
  /// Creates a codec sealing with [sealKey] and opening with [openKey].
  ///
  /// [nonceFactory] supplies the 24-byte per-frame nonce. Production leaves it
  /// null (cryptographically random); tests inject a constant so the
  /// cross-stack ciphertext vector can be asserted byte-for-byte.
  LanSessionCodec({
    required List<int> sealKey,
    required List<int> openKey,
    Uint8List Function()? nonceFactory,
  })  : _sealKey = SecretKey(_copy(sealKey, kLanKeyBytes, 'sealKey')),
        _openKey = SecretKey(_copy(openKey, kLanKeyBytes, 'openKey')),
        _nonceFactory = nonceFactory ?? _randomNonce;

  static final Xchacha20 _cipher = Xchacha20.poly1305Aead();

  final SecretKey _sealKey;
  final SecretKey _openKey;
  final Uint8List Function() _nonceFactory;

  /// Client-side codec: seals c2s, opens s2c (crypto.rs:161-167).
  factory LanSessionCodec.clientSide(LanSessionKeys keys) => LanSessionCodec(
        sealKey: keys.clientToServer,
        openKey: keys.serverToClient,
      );

  /// Server-side codec: seals s2c, opens c2s — tests impersonate the hub with
  /// this (crypto.rs:153-159).
  factory LanSessionCodec.serverSide(LanSessionKeys keys) => LanSessionCodec(
        sealKey: keys.serverToClient,
        openKey: keys.clientToServer,
      );

  /// Symmetric codec (same key both ways) — hub test helper parity
  /// (crypto.rs:145-151).
  factory LanSessionCodec.symmetric(List<int> key) =>
      LanSessionCodec(sealKey: key, openKey: key);

  /// The raw AEAD used by the wire — exposed so the primitive can be verified
  /// against the CFRG vectors with AAD (which QCopy itself never uses).
  ///
  /// This is **X**ChaCha20-Poly1305 (24-byte nonce), matching crypto.rs:24
  /// `XChaCha20Poly1305`. `Chacha20.poly1305Aead()` (12-byte nonce) is a
  /// different construction and would corrupt every frame.
  static Xchacha20 get aead => _cipher;

  /// Wraps [plaintext] into `nonce || ciphertext || tag` wire bytes.
  Future<Uint8List> seal(List<int> plaintext) async {
    final nonce = _nonceFactory();
    if (nonce.length != kLanNonceBytes) {
      throw ArgumentError.value(
          nonce.length, 'nonce', 'must be $kLanNonceBytes bytes');
    }
    final box = await _cipher.encrypt(
      plaintext,
      secretKey: _sealKey,
      nonce: nonce,
      // No AAD — the hub calls `cipher.encrypt(nonce, plaintext)` (crypto.rs:175).
    );
    final out = Uint8List(kLanNonceBytes + box.cipherText.length + kLanTagBytes);
    out.setRange(0, kLanNonceBytes, nonce);
    out.setRange(kLanNonceBytes, kLanNonceBytes + box.cipherText.length,
        box.cipherText);
    out.setRange(out.length - kLanTagBytes, out.length, box.mac.bytes);
    return out;
  }

  /// Reverses [seal], authenticating the frame.
  ///
  /// Throws [LanSessionDecryptException] for a short frame, a MAC failure or
  /// malformed input — never returns unauthenticated bytes.
  Future<Uint8List> open(List<int> wire) async {
    if (wire.length < kLanSealedOverhead) {
      throw const LanSessionDecryptException(
          'frame shorter than nonce + tag overhead');
    }
    final list = wire is Uint8List ? wire : Uint8List.fromList(wire);
    final nonce = Uint8List.sublistView(list, 0, kLanNonceBytes);
    final body = Uint8List.sublistView(list, kLanNonceBytes);
    final cipherText = Uint8List.sublistView(body, 0, body.length - kLanTagBytes);
    final mac = Uint8List.sublistView(body, body.length - kLanTagBytes);

    try {
      final plain = await _cipher.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: _openKey,
      );
      return Uint8List.fromList(plain);
    } on Object catch (e) {
      // package:cryptography raises SecretBoxAuthenticationError on a MAC
      // mismatch; any other engine error is equally un-authenticatable.
      throw LanSessionDecryptException('frame failed authentication: $e');
    }
  }
}

Uint8List _randomNonce() {
  final random = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(kLanNonceBytes, (_) => random.nextInt(256)),
  );
}

Uint8List _copy(List<int> bytes, int expected, String label) {
  if (bytes.length != expected) {
    throw ArgumentError.value(
        bytes.length, label, 'must be $expected bytes');
  }
  return Uint8List.fromList(bytes);
}

void _expectLength(List<int> bytes, int expected, String label) {
  if (bytes.length != expected) {
    throw ArgumentError.value(
        bytes.length, label, 'must be $expected bytes');
  }
}

String _toHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
