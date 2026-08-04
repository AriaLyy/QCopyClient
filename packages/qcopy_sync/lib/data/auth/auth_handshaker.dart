// T-06 / T-F03: AUTH three-step handshake + server fingerprint enforcement.
//
// Executes the protocol-contract §3.1 challenge-response sequence over an
// already-connected [Transport]:
//
//   1. C → S: AUTH{device_id, client_challenge(32-byte hex random)}
//   2. S → C: AUTH_CHALLENGE{server_challenge, server_cert_pem, ts, nonce}
//   3. C verifies server_fingerprint against the persisted value (auth PRD
//      §6.3 / tech spec §3.3). Mismatch → refuse connection (fatal).
//   4. C → S: AUTH_PROOF{signature = ed25519_sign(server_challenge, priv)}
//   5. S → C: AUTH_OK{device_id, server_ts}  or  AUTH_FAIL{code, reason}
//
// AUTH_FAIL code classification (contract §5.2):
//   Non-fatal (retryable): DEVICE_NOT_FOUND, TS_SKEW, SIG_INVALID, NONCE_REPLAY
//   Fatal (route to pairing): REVOKED, BLOCKED
//
// The handshaker depends only on abstract interfaces (Transport,
// KeyStoreInterface, FingerprintStore) — no concrete platform code (DIP).
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../../data/datasources/fingerprint_store.dart';
import '../../data/sync/sha256_hasher.dart';
import '../../platform/keystore_interface.dart';
import '../../data/transport/transport.dart';
import '../../data/auth/ed25519_signer.dart';
import '../../data/models/messages/auth_payloads.dart';
import '../../data/models/messages/message_envelope.dart';
import '../../data/models/messages/message_type.dart';

/// Outcome of an AUTH three-step handshake (contract §3.1 / §5.2).
///
/// Three factory shapes cover every terminal state:
/// - [AuthResult.ok]: AUTH_OK received — the connection is authenticated.
/// - [AuthResult.fail]: AUTH_FAIL received — classified fatal/non-fatal per
///   contract §5.2 so the caller can decide to retry or route to pairing.
/// - [AuthResult.fingerprintMismatch]: computed server fingerprint did not
///   match the persisted value — refuse connection (always fatal).
class AuthResult {
  const AuthResult._({
    required this.success,
    this.deviceId,
    this.serverTs,
    this.failCode,
    this.failReason,
    this.fatal = false,
    this.fingerprintMismatch = false,
  });

  /// Whether the handshake completed with AUTH_OK.
  final bool success;

  /// The device_id echoed back by the server in AUTH_OK.
  final String? deviceId;

  /// The server timestamp from AUTH_OK (unix_ms).
  final int? serverTs;

  /// The AUTH_FAIL code (e.g. `DEVICE_NOT_FOUND`, `REVOKED`), or null on
  /// success / fingerprint mismatch / transport error.
  final String? failCode;

  /// Human-readable reason from AUTH_FAIL, or a synthetic description for
  /// non-AUTH_FAIL failures.
  final String? failReason;

  /// Whether the caller should route to the pairing guide instead of
  /// retrying. True for REVOKED, BLOCKED, and fingerprint mismatch.
  final bool fatal;

  /// Whether the failure was caused by a server-fingerprint mismatch.
  final bool fingerprintMismatch;

  /// AUTH_OK received.
  factory AuthResult.ok({
    required String deviceId,
    required int serverTs,
  }) =>
      AuthResult._(
        success: true,
        deviceId: deviceId,
        serverTs: serverTs,
      );

  /// AUTH_FAIL received, classified by [fatal] per contract §5.2.
  factory AuthResult.fail({
    required String code,
    String? reason,
    bool fatal = false,
  }) =>
      AuthResult._(
        success: false,
        failCode: code,
        failReason: reason,
        fatal: fatal,
      );

  /// Server fingerprint did not match the persisted value (always fatal).
  factory AuthResult.fingerprintMismatch({String? reason}) => AuthResult._(
        success: false,
        fatal: true,
        fingerprintMismatch: true,
        failReason: reason ?? 'server fingerprint mismatch',
      );

  @override
  String toString() {
    if (success) {
      return 'AuthResult.ok(deviceId: $deviceId, serverTs: $serverTs)';
    }
    if (fingerprintMismatch) {
      return 'AuthResult.fingerprintMismatch(fatal)';
    }
    return 'AuthResult.fail(code: $failCode, fatal: $fatal)';
  }
}

/// AUTH_FAIL codes that are fatal per protocol contract §5.2.
///
/// REVOKED and BLOCKED require routing the user to the pairing guide rather
/// than retrying the handshake. All other known codes (DEVICE_NOT_FOUND,
/// TS_SKEW, SIG_INVALID, NONCE_REPLAY) are non-fatal and retryable.
const Set<String> _fatalAuthFailCodes = <String>{
  'REVOKED',
  'BLOCKED',
};

/// Executes the AUTH three-step handshake over a connected [Transport].
///
/// One instance is reusable across connections; each call to [handshake]
/// runs a fresh challenge-response exchange on the provided [transport].
///
/// Dependencies are injected per-call (DIP): the caller supplies the
/// [Transport], [KeyStoreInterface], device id, and [FingerprintStore].
class AuthHandshaker {
  /// Creates a handshaker. Stateless between calls — safe to share.
  AuthHandshaker();

  /// Cryptographically-secure RNG for challenge and msg_id generation.
  final Random _random = Random.secure();

  /// Length of the client challenge in bytes (contract §3.1: 32 bytes hex).
  static const int _challengeByteLength = 32;

  /// Number of hex characters retained from the full sha256 digest to form
  /// the server fingerprint (contract A8: `[:16]`).
  static const int _fingerprintHexLength = 16;

  /// Runs the AUTH three-step handshake (contract §3.1).
  ///
  /// Precondition: [transport] is already connected (status == connected).
  ///
  /// Returns an [AuthResult]:
  /// - `.ok` on AUTH_OK.
  /// - `.fail(code, fatal)` on AUTH_FAIL — `fatal` is true for REVOKED /
  ///   BLOCKED (contract §5.2).
  /// - `.fingerprintMismatch()` if the computed server fingerprint does not
  ///   match the persisted value — always fatal; AUTH_PROOF is never sent.
  /// - `.fail(code: 'TRANSPORT_CLOSED')` if the stream closes mid-handshake.
  /// - `.fail(code: 'UNEXPECTED_MESSAGE')` if an unexpected message type
  ///   arrives during the handshake sequence.
  Future<AuthResult> handshake({
    required Transport transport,
    required KeyStoreInterface keystore,
    required String deviceId,
    required FingerprintStore fingerprintStore,
  }) async {
    final signer = Ed25519Signer(keystore);
    final iter = StreamIterator<MessageEnvelope>(transport.incoming);

    try {
      // ── Step 1: send AUTH{device_id, client_challenge} ──────────────
      final clientChallenge = _generateHex(_challengeByteLength);
      transport.send(MessageEnvelope(
        proto: 'v1',
        type: MessageType.auth,
        msgId: _generateMsgId(),
        ts: DateTime.now().millisecondsSinceEpoch,
        payload: AuthPayload(
          deviceId: deviceId,
          clientChallenge: clientChallenge,
        ),
      ));

      // ── Step 2: await AUTH_CHALLENGE ────────────────────────────────
      final challengeResult = await _awaitMessage(
        iter,
        MessageType.authChallenge,
      );
      if (challengeResult == null) {
        return AuthResult.fail(
          code: 'TRANSPORT_CLOSED',
          reason: 'stream closed while awaiting AUTH_CHALLENGE',
        );
      }
      if (challengeResult.type != MessageType.authChallenge) {
        return AuthResult.fail(
          code: 'UNEXPECTED_MESSAGE',
          reason: 'expected AUTH_CHALLENGE, got ${challengeResult.type.wireName}',
        );
      }

      final challengePayload =
          challengeResult.payload as AuthChallengePayload;

      // ── Step 3: verify server fingerprint (auth PRD §6.3 / tech §3.3) ──
      final computedFingerprint = await _computeFingerprint(
        challengePayload.serverCertPem,
      );
      final persistedFingerprint = await fingerprintStore.getFingerprint();

      // A null persisted fingerprint means first connection after pairing —
      // the pairing flow is responsible for persisting it. Skip the check
      // only in that case. Any non-null value must match exactly.
      if (persistedFingerprint != null &&
          persistedFingerprint != computedFingerprint) {
        return AuthResult.fingerprintMismatch(
          reason: 'computed $computedFingerprint does not match persisted '
              '$persistedFingerprint',
        );
      }

      // ── Step 4: sign server_challenge, send AUTH_PROOF ──────────────
      final signature =
          await signer.signChallenge(challengePayload.serverChallenge);
      transport.send(MessageEnvelope(
        proto: 'v1',
        type: MessageType.authProof,
        msgId: _generateMsgId(),
        ts: DateTime.now().millisecondsSinceEpoch,
        payload: AuthProofPayload(signature: signature),
      ));

      // ── Step 5: await AUTH_OK or AUTH_FAIL ──────────────────────────
      final outcomeResult = await _awaitOutcome(iter);
      if (outcomeResult == null) {
        return AuthResult.fail(
          code: 'TRANSPORT_CLOSED',
          reason: 'stream closed while awaiting AUTH_OK / AUTH_FAIL',
        );
      }

      switch (outcomeResult.type) {
        case MessageType.authOk:
          final ok = outcomeResult.payload as AuthOkPayload;
          return AuthResult.ok(deviceId: ok.deviceId, serverTs: ok.serverTs);

        case MessageType.authFail:
          final fail = outcomeResult.payload as AuthFailPayload;
          return AuthResult.fail(
            code: fail.code,
            reason: fail.reason,
            fatal: _fatalAuthFailCodes.contains(fail.code),
          );

        default:
          return AuthResult.fail(
            code: 'UNEXPECTED_MESSAGE',
            reason: 'expected AUTH_OK or AUTH_FAIL, got '
                '${outcomeResult.type.wireName}',
          );
      }
    } finally {
      await iter.cancel();
    }
  }

  /// Reads the next message from the stream, or returns null if the stream
  /// closed before delivering one.
  Future<MessageEnvelope?> _awaitMessage(
    StreamIterator<MessageEnvelope> iter,
    MessageType expectedType,
  ) async {
    final hasMore = await iter.moveNext();
    if (!hasMore) return null;
    return iter.current;
  }

  /// Reads messages until AUTH_OK, AUTH_FAIL, or stream-close.
  Future<MessageEnvelope?> _awaitOutcome(
    StreamIterator<MessageEnvelope> iter,
  ) async {
    final hasMore = await iter.moveNext();
    if (!hasMore) return null;
    return iter.current;
  }

  /// Computes the server fingerprint = hex(sha256(server_cert_pem))[:16]
  /// (contract A8 / tech spec §3.3).
  Future<String> _computeFingerprint(String serverCertPem) async {
    final fullHash =
        await const Sha256Hasher().hashBytes(utf8.encode(serverCertPem));
    return fullHash.substring(0, _fingerprintHexLength);
  }

  /// Generates [byteLength] cryptographically-random bytes as a lowercase
  /// hex string (e.g. 32 bytes → 64 hex chars).
  String _generateHex(int byteLength) {
    final bytes = List<int>.generate(
      byteLength,
      (_) => _random.nextInt(256),
    );
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Generates a v4-style UUID for the `msg_id` field.
  String _generateMsgId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    // Set RFC 4122 v4 version and variant bits.
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }
}
