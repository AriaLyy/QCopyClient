// T-14 / auth PRD §6.3 / protocol contract §3.4: SPAKE2 pairing handshake.
//
// Implements the desktop main pairing path (protocol contract §3.4.1):
//
//   1. POST /api/pairing/hello → server_fingerprint + server_pubkey_spake2
//   2. User confirms the fingerprint (first 8 bytes) against the dashboard.
//   3. User enters the current 6-digit TOTP (= SPAKE2 password; cross-network)
//      or it is computed locally (same-LAN QR path).
//   4. Terminal: spake2.start(password) → client_pubkey_spake2;
//      shared = spake2.finish(server_pubkey_spake2);
//      K = HKDF(shared, "qcopy-pair-v1", sha256, 32);
//      encrypted_payload = ChaCha20Poly1305.seal(K, nonce, plaintext);
//      plaintext = signature over a fresh challenge by the device ed25519 key.
//   5. POST /api/pairing/complete → {device_id, server_cert_pem, ...}
//   6. On success: persist server_fingerprint + generate ed25519 in KeyStore.
//
// Architecture (DIP): the REST endpoints live behind the abstract
// [PairingTransport] seam and the SPAKE2 primitive behind the abstract
// [Spake2Client] seam. The hub uses the RustCrypto `spake2` crate (contract
// A6); no Dart SPAKE2 package exists on pub.dev, so the concrete FFI impl is
// injected by the app package (mirroring KeyStoreInterface / MdnsInterface).
// HKDF / ChaCha20-Poly1305 / SHA-256 come from the `cryptography` package.
//
// This file is pure Dart (zero host-framework dependency).
library qcopy_sync.data.pairing.spake2_pairing;

import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../datasources/fingerprint_store.dart';
import '../sync/sha256_hasher.dart';
import '../../platform/keystore_interface.dart';

// ── Constants (protocol contract §3.4 / A7 / A8) ───────────────────────────

/// HKDF `info` label for deriving the AEAD key from the SPAKE2 shared secret
/// (contract A7).
const String kPairingHkdfInfo = 'qcopy-pair-v1';

/// SPAKE2 identity the hub binds into the transcript as `id_b`
/// (`SPAKE2_ID_B`, hub crates/service/src/pairing.rs).
const String kSpake2HubIdentity = 'qcopy-hub';

/// Derives the SPAKE2 password bytes from the 6-digit dashboard code.
///
/// The hub hashes instead of padding — `sha256("qcopy-pair-v1:" + totp6)`
/// (`pad_totp_password`) — so both sides feed a uniform 32-byte password to
/// the PAKE.
Future<List<int>> spake2Password(String totp6) async {
  final digest = await Sha256().hash(utf8.encode('$kPairingHkdfInfo:$totp6'));
  return digest.bytes;
}

/// AEAD key length derived from HKDF-SHA256 (contract A7: 32 bytes).
const int _pairingKeyLength = 32;

/// ChaCha20-Poly1305 nonce length in bytes.
const int _aeadNonceLength = 12;

/// Number of hex characters retained from the full sha256 digest for the
/// server fingerprint (contract A8: `[:16]`).
const int _fingerprintHexLength = 16;

// ── DTOs ───────────────────────────────────────────────────────────────────

/// `POST /api/pairing/hello` request body (contract §3.4.1 / §4.1).
class PairingHelloRequest {
  final String pairingId;
  const PairingHelloRequest({required this.pairingId});
}

/// `POST /api/pairing/hello` response body (contract §3.4.1).
class PairingHelloResponse {
  /// Stable 16-hex-char hub identifier.
  final String serverId;

  /// Server fingerprint = hex(sha256(server_pubkey_pem))[:16] (contract A8).
  final String serverFingerprint;

  /// Protocol version advertised by the hub (`v1`).
  final String protoVersion;

  /// Hub SPAKE2 public key, base64-encoded.
  final String serverPubkeySpake2Base64;

  const PairingHelloResponse({
    required this.serverId,
    required this.serverFingerprint,
    required this.protoVersion,
    required this.serverPubkeySpake2Base64,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PairingHelloResponse &&
          serverId == other.serverId &&
          serverFingerprint == other.serverFingerprint &&
          protoVersion == other.protoVersion &&
          serverPubkeySpake2Base64 == other.serverPubkeySpake2Base64;

  @override
  int get hashCode => Object.hash(
        serverId,
        serverFingerprint,
        protoVersion,
        serverPubkeySpake2Base64,
      );

  @override
  String toString() =>
      'PairingHelloResponse(serverId: $serverId, serverFingerprint: '
      '$serverFingerprint, protoVersion: $protoVersion)';
}

/// `POST /api/pairing/complete` request body (contract §3.4.1).
///
/// [encryptedPayloadBase64] carries the AEAD frame as the hub reads it:
/// `nonce(12) || ciphertext || tag` — there is no separate nonce field on the
/// wire.
class PairingCompleteRequest {
  final String pairingId;
  final String clientPubkeySpake2Base64;
  final String clientEd25519PubkeyBase64;
  final String deviceName;
  final String platform;
  final String encryptedPayloadBase64;

  const PairingCompleteRequest({
    required this.pairingId,
    required this.clientPubkeySpake2Base64,
    required this.clientEd25519PubkeyBase64,
    required this.deviceName,
    required this.platform,
    required this.encryptedPayloadBase64,
  });
}

/// `POST /api/pairing/complete` success response (contract §3.4.1).
class PairingCompleteResponse {
  final String deviceId;
  final String serverCertPem;
  final String serverSignature;
  final int pairedAt;

  const PairingCompleteResponse({
    required this.deviceId,
    required this.serverCertPem,
    required this.serverSignature,
    required this.pairedAt,
  });
}

/// Outcome of a successful pairing (task interface contract).
class PairingResult {
  /// Device id assigned by the hub (DeviceTrust.device_id).
  final String deviceId;

  /// Hub self-signed certificate PEM (used to compute the fingerprint).
  final String serverCertPem;

  /// Persisted server fingerprint = hex(sha256(pubkey))[:16] (contract A8).
  final String serverFingerprint;

  const PairingResult({
    required this.deviceId,
    required this.serverCertPem,
    required this.serverFingerprint,
  });

  @override
  String toString() =>
      'PairingResult(deviceId: $deviceId, serverFingerprint: $serverFingerprint)';
}

// ── Errors ─────────────────────────────────────────────────────────────────

/// Typed pairing error codes (protocol contract §3.4.4 / §5.2).
enum PairingErrorCode {
  /// 3 candidate TOTPs all failed (contract §3.4.4).
  spake2Fail,

  /// ed25519 signature verification failed in `complete`.
  sigFail,

  /// pairing_id already consumed (HTTP 410).
  used,

  /// pairing_id expired (HTTP 410).
  expired,

  /// Source IP blocked by IpBlocklist (HTTP 429).
  blocked,

  /// Anything else (network error, 5xx, unmapped code).
  unknown;

  /// Maps a wire error code + HTTP status to a typed enum (AC-T14-4).
  static PairingErrorCode fromWire(String? code, int status) {
    switch (code) {
      case 'PAIRING_SPAKE2_FAIL':
        return PairingErrorCode.spake2Fail;
      case 'PAIRING_SIG_FAIL':
        return PairingErrorCode.sigFail;
      case 'PAIRING_USED':
        return PairingErrorCode.used;
      case 'PAIRING_EXPIRED':
        return PairingErrorCode.expired;
      case 'BLOCKED':
        return PairingErrorCode.blocked;
      default:
        return PairingErrorCode.unknown;
    }
  }
}

/// Low-level HTTP error raised by a [PairingTransport] for non-2xx responses.
///
/// Carries the raw `code` string parsed from the JSON body and the HTTP
/// status so the service layer can classify it into a [PairingErrorCode].
class PairingHttpException implements Exception {
  final int statusCode;
  final String? code;
  final String reason;

  const PairingHttpException({
    required this.statusCode,
    required this.code,
    required this.reason,
  });

  @override
  String toString() =>
      'PairingHttpException($statusCode, code: $code, reason: $reason)';
}

/// Service-level typed pairing failure (AC-T14-4 classification surface).
class PairingException implements Exception {
  final PairingErrorCode code;
  final String reason;
  final int? statusCode;

  PairingException(this.code, this.reason, {this.statusCode});

  @override
  String toString() =>
      'PairingException(code: $code, reason: $reason, status: $statusCode)';
}

// ── Seams (DIP) ────────────────────────────────────────────────────────────

/// Abstract HTTP transport for the two pairing endpoints (contract §4.1).
///
/// Implementations live where dio/TLS is configured (e.g. an app-side adapter);
/// the qcopy_sync core depends only on this abstraction.
abstract class PairingTransport {
  /// `POST /api/pairing/hello`.
  ///
  /// Throws [PairingHttpException] for non-2xx responses.
  Future<PairingHelloResponse> hello(PairingHelloRequest request);

  /// `POST /api/pairing/complete`.
  ///
  /// Throws [PairingHttpException] for non-2xx responses.
  Future<PairingCompleteResponse> complete(PairingCompleteRequest request);
}

/// Abstract SPAKE2 primitive (DIP seam — no Dart SPAKE2 package exists).
///
/// The hub uses the RustCrypto `spake2` crate (contract A6). The concrete
/// implementation (FFI to Rust/Swift, or a pure-Dart port) is injected by the
/// app package. A correct implementation MUST be byte-compatible with the
/// `spake2` crate's group + scalar encoding, validated by cross-stack
/// integration tests against the live hub.
abstract class Spake2Client {
  /// Begins the client ("A") half of a SPAKE2 exchange.
  ///
  /// [password] is the derived PAKE password (see [spake2Password]); [idA] is
  /// the pairing id and [idB] the hub identity. Both identities bind into the
  /// transcript, so a mismatch yields a different key rather than an error.
  Spake2Session start({
    required List<int> password,
    required List<int> idA,
    required List<int> idB,
  });
}

/// A started SPAKE2 session (DIP seam).
abstract class Spake2Session {
  /// Returns this client's SPAKE2 public key (raw bytes).
  List<int> publicKey();

  /// Completes the session against [peerPublicKey] (the hub's SPAKE2 pubkey
  /// from the hello response) and returns the raw shared secret.
  List<int> finish(List<int> peerPublicKey);
}

// ── PairingService ─────────────────────────────────────────────────────────

/// Orchestrates the SPAKE2 pairing handshake (protocol contract §3.4.1).
///
/// The flow is split into two phases to honour the user-in-the-loop checkpoint
/// between hello and complete:
///   1. [fetchHello] — POST hello, return the fingerprint for the UI to show.
///   2. [completePairing] — once the user confirmed the fingerprint and entered
///      the TOTP, run SPAKE2 + AEAD + POST complete, then persist the
///      fingerprint and ensure an ed25519 key pair exists.
///
/// Dependencies are injected (DIP): transport, spake2, keystore,
/// fingerprintStore, and a [Random] (deterministic in tests).
class PairingService {
  PairingService({
    required this.transport,
    required this.spake2,
    required this.keystore,
    required this.fingerprintStore,
    required Random random,
  }) : _random = random;

  final PairingTransport transport;
  final Spake2Client spake2;
  final KeyStoreInterface keystore;
  final FingerprintStore fingerprintStore;
  final Random _random;

  /// HKDF info bytes derived once from [kPairingHkdfInfo].
  static final List<int> _hkdfInfo = utf8.encode(kPairingHkdfInfo);

  /// Phase 1: POST /api/pairing/hello.
  ///
  /// Returns the hub fingerprint + SPAKE2 pubkey for the UI to display and
  /// the user to confirm. The returned object is fed back into
  /// [completePairing].
  Future<PairingHelloResponse> fetchHello(String pairingId) {
    return transport.hello(PairingHelloRequest(pairingId: pairingId));
  }

  /// Phase 2: run SPAKE2 + AEAD and POST /api/pairing/complete, then persist
  /// the fingerprint and ensure an ed25519 key pair exists.
  ///
  /// [totpPassword] is the 6-digit TOTP the SPAKE2 client uses as its password
  /// (entered by the user on the cross-network path, or computed locally on
  /// the same-LAN path). [hello] is the value returned by [fetchHello].
  ///
  /// Throws [PairingException] (typed) for any non-2xx complete response.
  Future<PairingResult> completePairing({
    required String pairingId,
    required String totpPassword,
    required PairingHelloResponse hello,
    required String deviceName,
    required String platform,
  }) async {
    // Decoded before the session opens: an implementation releases its session
    // inside finish(), so nothing may throw between start and finish.
    final serverPubkeySpake2 = base64Decode(hello.serverPubkeySpake2Base64);

    // SPAKE2: derive client pubkey + shared secret from the TOTP password.
    // The hub binds the pairing id and its own identity into the transcript
    // (start_b(pw, pairing_id, "qcopy-hub")), so the client must mirror them.
    final session = spake2.start(
      password: await spake2Password(totpPassword),
      idA: utf8.encode(pairingId),
      idB: utf8.encode(kSpake2HubIdentity),
    );
    final clientPubkeySpake2 = session.publicKey();
    final sharedSecret = session.finish(serverPubkeySpake2);

    // Derive the AEAD key: K = HKDF(shared, "qcopy-pair-v1", sha256, 32).
    final aeadKey = await _deriveKey(sharedSecret);

    // Ensure the device has an ed25519 key pair (generate on first pairing).
    var clientPubB64 = await keystore.getPublicKey();
    if (clientPubB64 == null) {
      clientPubB64 = await keystore.generateKeyPair();
    }

    // Plaintext = signed challenge proving possession of the ed25519 key. The
    // hub hex-decodes `challenge` and base64-decodes `signature`
    // (verify_device_proof).
    final challenge = _randomBytes(32);
    final signature = await keystore.sign(challenge);
    final plaintext = utf8.encode(
      jsonEncode({'challenge': _toHex(challenge), 'signature': signature}),
    );

    // AEAD seal (ChaCha20-Poly1305) framed as the hub reads it:
    // `nonce(12) || ciphertext || tag` (decrypt_chacha20poly1305).
    final nonce = _randomBytes(_aeadNonceLength);
    final secretBox = await Chacha20.poly1305Aead().encrypt(
      plaintext,
      secretKey: aeadKey,
      nonce: nonce,
    );
    final encryptedPayload = <int>[
      ...nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ];

    final request = PairingCompleteRequest(
      pairingId: pairingId,
      clientPubkeySpake2Base64: base64Encode(clientPubkeySpake2),
      clientEd25519PubkeyBase64: clientPubB64,
      deviceName: deviceName,
      platform: platform,
      encryptedPayloadBase64: base64Encode(encryptedPayload),
    );

    final PairingCompleteResponse response;
    try {
      response = await transport.complete(request);
    } on PairingHttpException catch (e) {
      throw PairingException(
        PairingErrorCode.fromWire(e.code, e.statusCode),
        e.reason,
        statusCode: e.statusCode,
      );
    }

    // Persist the server fingerprint so subsequent AUTH connections can
    // enforce it (T-06 AuthHandshaker / AC-T14-3).
    await fingerprintStore.setFingerprint(hello.serverFingerprint);

    return PairingResult(
      deviceId: response.deviceId,
      serverCertPem: response.serverCertPem,
      serverFingerprint: hello.serverFingerprint,
    );
  }

  /// Computes the server fingerprint = hex(sha256(serverCertPem))[:16]
  /// (contract A8). Used to verify a subsequently presented cert against the
  /// persisted value (AC-T14-3 enforcement primitive).
  static Future<String> computeFingerprint(String serverCertPem) async {
    final full =
        await const Sha256Hasher().hashBytes(utf8.encode(serverCertPem));
    return full.substring(0, _fingerprintHexLength);
  }

  /// Derives the 32-byte AEAD key from the SPAKE2 shared secret via HKDF-SHA256
  /// (contract A7: info="qcopy-pair-v1", 32-byte output).
  Future<SecretKey> _deriveKey(List<int> sharedSecret) async {
    return Hkdf(hmac: Hmac.sha256(), outputLength: _pairingKeyLength)
        .deriveKey(
          secretKey: SecretKey(sharedSecret),
          info: _hkdfInfo,
        );
  }

  List<int> _randomBytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256));

  static String _toHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
