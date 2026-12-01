// LAN pairing client (hub gateway contract v1.2 / T-V33): the desktop twin of
// the mini program's lan_client.ts + handshake.ts.
//
// Runs the one-time-code pairing flow against the hub's raw-TCP LAN gateway:
//
//   [4-byte BE length][JSON envelope {proto,type,msg_id,ts,payload}]
//
//   1. C → S: PAIR_BY_CODE {pair_code, device_name, platform,
//              client_ed25519_pubkey(32B hex)}
//   2. S → C: AUTH_CHALLENGE {server_challenge(32B hex), server_cert_pem, ts,
//              nonce, server_ephemeral_x25519_pub(32B b64)}  |  PAIR_FAIL
//      → the caller shows fingerprint16(server_cert_pem) for user confirmation.
//   3. C → S: AUTH_PROOF {signature = b64(ed25519_sign(server_challenge)),
//              client_ephemeral_x25519_pub(32B b64)}
//   4. S → C: AUTH_OK {device_id, server_ts}   (plaintext, contract v1.2)
//
// On success the server fingerprint is persisted (TOFU anchor for the later
// AUTH enforcement, contract A8). The handshake phase stays plaintext — the
// session-key re-key after AUTH_OK belongs to the resident session, not here.
//
// This file is pure Dart (zero host-framework dependency).
library qcopy_sync.data.pairing.lan_pairing_client;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../datasources/fingerprint_store.dart';
import '../sync/sha256_hasher.dart';
import '../../platform/keystore_interface.dart';

/// Wire length-prefix ceiling (contract §2.2: 4 MiB).
const int _maxFrameBytes = 4 * 1024 * 1024;

/// Dial timeout (mini program parity: 8s).
const Duration _connectTimeout = Duration(seconds: 8);

/// Per-frame wait timeout (mini program parity: 6s).
const Duration _frameTimeout = Duration(seconds: 6);

/// Number of hex chars retained from the sha256 digest for the fingerprint
/// (contract A8: `[:16]`).
const int _fingerprintHexLength = 16;

// ── Errors ─────────────────────────────────────────────────────────────────

/// Classification of a LAN pairing failure (gateway PairError codes +
/// transport-level kinds).
enum LanPairingErrorCode {
  /// `NOT_FOUND` — unknown pairing code.
  invalidCode,

  /// `PAIRING_USED` — code already redeemed.
  used,

  /// `PAIRING_EXPIRED` — code TTL elapsed (300s).
  expired,

  /// `SCHEMA_INVALID` — malformed payload (client bug or MITM).
  malformed,

  /// `BLOCKED` — source IP tripped the shared blocklist ladder.
  blocked,

  /// `REVOKED` — the hub registered the pairing but the post-pair AUTH start
  /// refused: this pubkey's device row is revoked on the hub (dashboard
  /// delete = soft revoke, row preserved). Re-pairing needs a fresh
  /// identity — the client must regenerate its keypair (resetIdentity).
  revoked,

  /// Socket connect/read/write failure or timeout.
  network,

  /// Unexpected frame type / schema during the handshake.
  protocol;

  /// Maps a gateway `PAIR_FAIL` / `AUTH_FAIL` wire code to the enum.
  static LanPairingErrorCode fromWire(String? code) {
    switch (code) {
      case 'NOT_FOUND':
        return LanPairingErrorCode.invalidCode;
      case 'PAIRING_USED':
        return LanPairingErrorCode.used;
      case 'PAIRING_EXPIRED':
        return LanPairingErrorCode.expired;
      case 'SCHEMA_INVALID':
        return LanPairingErrorCode.malformed;
      case 'BLOCKED':
        return LanPairingErrorCode.blocked;
      case 'REVOKED':
        return LanPairingErrorCode.revoked;
      default:
        return LanPairingErrorCode.protocol;
    }
  }
}

/// Typed LAN pairing failure carrying the wire error code.
class LanPairingException implements Exception {
  LanPairingException(this.code, this.reason);

  final LanPairingErrorCode code;
  final String reason;

  @override
  String toString() => 'LanPairingException(${code.name}: $reason)';
}

// ── DTOs ───────────────────────────────────────────────────────────────────

/// Challenge received from the hub (step 2). Held by the caller between the
/// fingerprint-confirmation UI and [LanPairingClient.confirm].
class LanPairingChallenge {
  LanPairingChallenge._(this._channel, {
    required this.serverChallengeHex,
    required this.serverCertPem,
    required this.fingerprint,
    required this.serverEphemeralPubBase64,
  });

  final _FrameChannel _channel;
  final String serverChallengeHex;
  final String serverCertPem;

  /// hex(sha256(utf8(server_cert_pem)))[:16] — the value the user compares
  /// against the dashboard (contract A8).
  final String fingerprint;
  final String serverEphemeralPubBase64;

  bool _consumed = false;

  /// Closes the underlying socket without sending a proof (abort path).
  void close() => _channel.close();
}

/// Successful pairing outcome (AUTH_OK).
class LanPairingResult {
  const LanPairingResult({
    required this.deviceId,
    required this.serverFingerprint,
    required this.serverCertPem,
    required this.serverTs,
  });

  /// Device id assigned by the hub (DeviceTrust.device_id).
  final String deviceId;

  /// Persisted server fingerprint (contract A8).
  final String serverFingerprint;

  /// Hub certificate PEM handed over in the challenge.
  final String serverCertPem;

  /// Hub unix_ms at AUTH_OK.
  final int serverTs;

  @override
  String toString() =>
      'LanPairingResult(deviceId: $deviceId, '
      'serverFingerprint: $serverFingerprint)';
}

// ── Client ─────────────────────────────────────────────────────────────────

/// Drives the PAIR_BY_CODE pairing flow against the hub LAN gateway.
///
/// Dependencies are injected (DIP): [KeyStoreInterface] for the ed25519
/// identity, optional [FingerprintStore] for the TOFU anchor, a socket
/// factory seam so tests run against an in-process [ServerSocket], and an
/// [onLog] hook so the host app can surface wire-level progress in its own
/// logging pipeline.
class LanPairingClient {
  LanPairingClient({
    required this.keystore,
    this.fingerprintStore,
    Future<Socket> Function(String host, int port)? socketFactory,
    Random? random,
    void Function(String message)? onLog,
  })  : _socketFactory = socketFactory ?? Socket.connect,
        _random = random ?? Random.secure(),
        _onLog = onLog;

  final KeyStoreInterface keystore;
  final FingerprintStore? fingerprintStore;
  final Future<Socket> Function(String host, int port) _socketFactory;
  final Random _random;
  final void Function(String message)? _onLog;

  void _log(String message) => _onLog?.call(message);

  /// Steps 1–2: dial the gateway, send PAIR_BY_CODE, await AUTH_CHALLENGE.
  ///
  /// Pairing-code errors (invalid / used / expired / blocked) surface as
  /// [LanPairingException] with the mapped wire code; transport problems as
  /// `LanPairingErrorCode.network`.
  Future<LanPairingChallenge> startPairing({
    required String host,
    required int port,
    required String pairCode,
    required String deviceName,
    required String platform,
    String totp = '',
  }) async {
    final pubkeyB64 = await keystore.getPublicKey() ??
        await keystore.generateKeyPair();
    final pubkeyHex = _base64ToHex(pubkeyB64);

    _log('dial $host:$port');
    final Socket socket;
    try {
      socket = await _socketFactory(host, port).timeout(_connectTimeout,
          onTimeout: () => throw TimeoutException('connect timeout'));
    } catch (e) {
      _log('dial failed: $e');
      throw LanPairingException(
        LanPairingErrorCode.network,
        'connect failed: $e',
      );
    }
    _log('connected');

    final channel = _FrameChannel(socket, onLog: _log);
    try {
      channel.write(jsonEncode({
        'proto': 'v1',
        'type': 'PAIR_BY_CODE',
        'msg_id': _msgId(),
        'ts': DateTime.now().millisecondsSinceEpoch,
        'payload': {
          'pair_code': pairCode.trim().toUpperCase(),
          'device_name': deviceName,
          'platform': platform,
          'client_ed25519_pubkey': pubkeyHex,
          // Two-factor for dashboard invitations; ignored by the hub for
          // in-memory startup codes and by pre-TOTP hub builds.
          'totp': totp.trim(),
        },
      }));
      _log('PAIR_BY_CODE sent (code=$pairCode, platform=$platform, '
          // First 16 hex of the identity pubkey: after an identity reset the
          // marker changes, so a repeated AUTH_FAIL REVOKED with the SAME
          // marker proves the revoked identity was reused (2026-11-28).
          'pubkey=${pubkeyHex.substring(0, 16)}…)');

      final reply = await channel.readEnvelope();
      final type = reply['type'] as String?;
      if (type == 'PAIR_FAIL') {
        final fail = _failException(reply);
        _log('PAIR_FAIL code=${fail.code.name} reason=${fail.reason}');
        throw fail;
      }
      // The gateway answers AUTH_FAIL — not PAIR_FAIL — when the code redeemed
      // but the POST-PAIR AUTH start refused (device row revoked on the hub:
      // dashboard delete keeps the row + pubkey, redeem refreshes it, auth
      // start refuses revoked). Typed so the UI can route the fix (identity
      // reset) instead of a bare protocol error (2026-11-28 field repro).
      if (type == 'AUTH_FAIL') {
        final fail = _failException(reply);
        _log('AUTH_FAIL code=${fail.code.name} reason=${fail.reason}');
        throw fail;
      }
      if (type != 'AUTH_CHALLENGE') {
        _log('unexpected frame: $type');
        throw LanPairingException(
          LanPairingErrorCode.protocol,
          'expected AUTH_CHALLENGE, got $type',
        );
      }
      _log('AUTH_CHALLENGE received');

      final payload = _payloadMap(reply);
      final challengeHex = payload['server_challenge'] as String?;
      final certPem = payload['server_cert_pem'] as String?;
      final serverEph = payload['server_ephemeral_x25519_pub'] as String?;
      if (challengeHex == null || certPem == null || serverEph == null) {
        _log('AUTH_CHALLENGE missing fields '
            '(challenge=${challengeHex != null}, cert=${certPem != null}, '
            'ephemeral=${serverEph != null})');
        throw LanPairingException(
          LanPairingErrorCode.malformed,
          'AUTH_CHALLENGE missing fields',
        );
      }

      final challenge = LanPairingChallenge._(
        channel,
        serverChallengeHex: challengeHex,
        serverCertPem: certPem,
        fingerprint: await computeLanFingerprint(certPem),
        serverEphemeralPubBase64: serverEph,
      );
      _log('fingerprint=${challenge.fingerprint}');
      return challenge;
    } on LanPairingException {
      channel.close();
      rethrow;
    } catch (e) {
      _log('handshake failed: $e');
      channel.close();
      throw LanPairingException(
        LanPairingErrorCode.network,
        'handshake failed: $e',
      );
    }
  }

  /// Steps 3–4: send AUTH_PROOF for the confirmed challenge and await
  /// AUTH_OK. Persists the server fingerprint when a store was injected.
  Future<LanPairingResult> confirm(LanPairingChallenge challenge) async {
    if (challenge._consumed) {
      throw LanPairingException(
        LanPairingErrorCode.protocol,
        'challenge already used',
      );
    }
    challenge._consumed = true;

    try {
      final challengeBytes = _hexDecode(challenge.serverChallengeHex);
      if (challengeBytes.length != 32) {
        _log('server_challenge must be 32-byte hex, '
            'got ${challengeBytes.length} bytes');
        throw LanPairingException(
          LanPairingErrorCode.malformed,
          'server_challenge must be 32-byte hex',
        );
      }
      final signature = await keystore.sign(challengeBytes);

      final ephemeral = await X25519().newKeyPair();
      final ephemeralPub = await ephemeral.extractPublicKey();

      challenge._channel.write(jsonEncode({
        'proto': 'v1',
        'type': 'AUTH_PROOF',
        'msg_id': _msgId(),
        'ts': DateTime.now().millisecondsSinceEpoch,
        'payload': {
          'signature': signature,
          'client_ephemeral_x25519_pub': base64Encode(ephemeralPub.bytes),
        },
      }));
      _log('AUTH_PROOF sent');

      final reply = await challenge._channel.readEnvelope();
      final type = reply['type'] as String?;
      if (type == 'AUTH_FAIL') {
        final fail = _failException(reply);
        _log('AUTH_FAIL code=${fail.code.name} reason=${fail.reason}');
        throw fail;
      }
      if (type != 'AUTH_OK') {
        _log('unexpected frame: $type');
        throw LanPairingException(
          LanPairingErrorCode.protocol,
          'expected AUTH_OK, got $type',
        );
      }

      final payload = _payloadMap(reply);
      final deviceId = payload['device_id'] as String?;
      final serverTs = payload['server_ts'] as num?;
      if (deviceId == null || serverTs == null) {
        _log('AUTH_OK missing fields '
            '(deviceId=${deviceId != null}, ts=${serverTs != null})');
        throw LanPairingException(
          LanPairingErrorCode.malformed,
          'AUTH_OK missing fields',
        );
      }

      await fingerprintStore?.setFingerprint(challenge.fingerprint);

      final result = LanPairingResult(
        deviceId: deviceId,
        serverFingerprint: challenge.fingerprint,
        serverCertPem: challenge.serverCertPem,
        serverTs: serverTs.toInt(),
      );
      _log('AUTH_OK deviceId=$deviceId');
      return result;
    } on LanPairingException {
      rethrow;
    } catch (e) {
      _log('proof exchange failed: $e');
      throw LanPairingException(
        LanPairingErrorCode.network,
        'proof exchange failed: $e',
      );
    } finally {
      challenge.close();
    }
  }

  /// Gateway AUTH 3-step for an ALREADY-PAIRED device (contract v1.2.1:
  /// pairing runs over REST hello/complete; the LAN gateway session starts
  /// with a direct AUTH using the assigned device_id).
  ///
  /// Enforces the persisted TOFU fingerprint against the presented cert when
  /// a [FingerprintStore] is injected (mismatch → protocol error); persists
  /// the fingerprint on success.
  Future<LanPairingResult> authenticate({
    required String host,
    required int port,
    required String deviceId,
  }) async {
    _log('auth dial $host:$port');
    final Socket socket;
    try {
      socket = await _socketFactory(host, port).timeout(_connectTimeout,
          onTimeout: () => throw TimeoutException('connect timeout'));
    } catch (e) {
      _log('auth dial failed: $e');
      throw LanPairingException(
        LanPairingErrorCode.network,
        'connect failed: $e',
      );
    }

    final channel = _FrameChannel(socket, onLog: _log);
    try {
      final clientChallengeBytes = List<int>.generate(32, (_) => _random.nextInt(256));
      final clientChallengeHex =
          clientChallengeBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      channel.write(jsonEncode({
        'proto': 'v1',
        'type': 'AUTH',
        'msg_id': _msgId(),
        'ts': DateTime.now().millisecondsSinceEpoch,
        'payload': {
          'device_id': deviceId,
          'client_challenge': clientChallengeHex,
        },
      }));
      _log('AUTH sent (device_id=$deviceId)');

      final challengeReply = await channel.readEnvelope();
      final challengeType = challengeReply['type'] as String?;
      if (challengeType == 'AUTH_FAIL') {
        final fail = _failException(challengeReply);
        _log('AUTH_FAIL code=${fail.code.name} reason=${fail.reason}');
        throw fail;
      }
      if (challengeType != 'AUTH_CHALLENGE') {
        _log('unexpected frame: $challengeType');
        throw LanPairingException(
          LanPairingErrorCode.protocol,
          'expected AUTH_CHALLENGE, got $challengeType',
        );
      }
      final payload = _payloadMap(challengeReply);
      final challengeHex = payload['server_challenge'] as String?;
      final certPem = payload['server_cert_pem'] as String?;
      if (challengeHex == null || certPem == null) {
        throw LanPairingException(
          LanPairingErrorCode.malformed,
          'AUTH_CHALLENGE missing fields',
        );
      }
      final fingerprint = await computeLanFingerprint(certPem);
      final stored = await fingerprintStore?.getFingerprint();
      if (stored != null && stored != fingerprint) {
        _log('fingerprint mismatch: stored=$stored presented=$fingerprint');
        throw LanPairingException(
          LanPairingErrorCode.protocol,
          'server fingerprint mismatch (possible MITM)',
        );
      }

      final challengeBytes = _hexDecode(challengeHex);
      if (challengeBytes.length != 32) {
        throw LanPairingException(
          LanPairingErrorCode.malformed,
          'server_challenge must be 32-byte hex',
        );
      }
      final signature = await keystore.sign(challengeBytes);
      final ephemeral = await X25519().newKeyPair();
      final ephemeralPub = await ephemeral.extractPublicKey();

      channel.write(jsonEncode({
        'proto': 'v1',
        'type': 'AUTH_PROOF',
        'msg_id': _msgId(),
        'ts': DateTime.now().millisecondsSinceEpoch,
        'payload': {
          'signature': signature,
          'client_ephemeral_x25519_pub': base64Encode(ephemeralPub.bytes),
        },
      }));
      _log('AUTH_PROOF sent');

      final reply = await channel.readEnvelope();
      final replyType = reply['type'] as String?;
      if (replyType == 'AUTH_FAIL') {
        final fail = _failException(reply);
        _log('AUTH_FAIL code=${fail.code.name} reason=${fail.reason}');
        throw fail;
      }
      if (replyType != 'AUTH_OK') {
        throw LanPairingException(
          LanPairingErrorCode.protocol,
          'expected AUTH_OK, got $replyType',
        );
      }
      final okPayload = _payloadMap(reply);
      final okDeviceId = okPayload['device_id'] as String?;
      final serverTs = okPayload['server_ts'] as num?;
      if (okDeviceId == null || serverTs == null) {
        throw LanPairingException(
          LanPairingErrorCode.malformed,
          'AUTH_OK missing fields',
        );
      }

      await fingerprintStore?.setFingerprint(fingerprint);
      _log('AUTH_OK deviceId=$okDeviceId');
      return LanPairingResult(
        deviceId: okDeviceId,
        serverFingerprint: fingerprint,
        serverCertPem: certPem,
        serverTs: serverTs.toInt(),
      );
    } on LanPairingException {
      channel.close();
      rethrow;
    } catch (e) {
      _log('auth failed: $e');
      channel.close();
      throw LanPairingException(
        LanPairingErrorCode.network,
        'auth failed: $e',
      );
    } finally {
      channel.close();
    }
  }

  LanPairingException _failException(Map<String, dynamic> envelope) {
    final payload = envelope['payload'];
    final code = payload is Map<String, dynamic>
        ? payload['code'] as String?
        : null;
    final reason = payload is Map<String, dynamic>
        ? payload['reason'] as String?
        : null;
    return LanPairingException(
      LanPairingErrorCode.fromWire(code),
      reason ?? 'rejected by hub',
    );
  }

  Map<String, dynamic> _payloadMap(Map<String, dynamic> envelope) {
    final payload = envelope['payload'];
    if (payload is Map<String, dynamic>) return payload;
    throw LanPairingException(
      LanPairingErrorCode.protocol,
      'envelope payload is not an object',
    );
  }

  String _msgId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }
}

// ── Frame channel ──────────────────────────────────────────────────────────

/// Length-prefixed JSON-envelope framing over one TCP socket (contract §2.2).
class _FrameChannel {
  _FrameChannel(this._socket, {void Function(String message)? onLog})
      : _onLog = onLog {
    _subscription = _socket.listen(
      (chunk) {
        _onLog?.call('frame chunk ${chunk.length}B (buffered ${_buffer.length}B)');
        _buffer.add(chunk);
        _pump();
      },
      onError: (Object e) => _fail('socket error: $e'),
      onDone: () => _fail('hub closed the connection'),
      cancelOnError: true,
    );
  }

  final Socket _socket;
  final BytesBuilder _buffer = BytesBuilder(copy: true);
  final void Function(String message)? _onLog;
  StreamSubscription<Uint8List>? _subscription;
  Completer<List<int>>? _pending;

  /// Sends one envelope frame; throws [LanPairingException] on socket errors.
  void write(String envelopeJson) {
    final payload = utf8.encode(envelopeJson);
    if (payload.isEmpty || payload.length > _maxFrameBytes) {
      throw LanPairingException(
        LanPairingErrorCode.protocol,
        'frame size out of range: ${payload.length}',
      );
    }
    final length = payload.length;
    try {
      _socket.add([
        (length >> 24) & 0xff,
        (length >> 16) & 0xff,
        (length >> 8) & 0xff,
        length & 0xff,
        ...payload,
      ]);
    } catch (e) {
      throw LanPairingException(
        LanPairingErrorCode.network,
        'socket write failed: $e',
      );
    }
  }

  /// Reads the next frame and decodes it as a JSON envelope object.
  Future<Map<String, dynamic>> readEnvelope() async {
    final payload = await _readExact();
    late final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(payload));
    } catch (_) {
      _onLog?.call('frame is not valid JSON (${payload.length}B)');
      throw LanPairingException(
        LanPairingErrorCode.protocol,
        'frame is not valid JSON',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      _onLog?.call('envelope is not a JSON object');
      throw LanPairingException(
        LanPairingErrorCode.protocol,
        'envelope is not a JSON object',
      );
    }
    _onLog?.call('frame decoded type=${decoded['type']} (${payload.length}B)');
    return decoded;
  }

  void close() {
    _pending?.completeError(
      LanPairingException(
        LanPairingErrorCode.network,
        'connection closed by client',
      ),
    );
    _pending = null;
    _subscription?.cancel();
    _socket.destroy();
  }

  /// Resolves as soon as one full frame is buffered.
  Future<List<int>> _readExact() {
    if (_pending != null) {
      throw StateError('concurrent frame reads are not supported');
    }
    final completer = Completer<List<int>>();
    _pending = completer;
    _pump();
    return completer.future.timeout(_frameTimeout, onTimeout: () {
      throw LanPairingException(
        LanPairingErrorCode.network,
        'timed out waiting for hub frame',
      );
    });
  }

  void _pump() {
    final pending = _pending;
    if (pending == null || pending.isCompleted) return;
    // takeBytes() drains the builder; incomplete data is re-buffered below.
    final bytes = _buffer.takeBytes();
    if (bytes.length < 4) {
      _buffer.add(bytes);
      return;
    }
    final length = (bytes[0] << 24) |
        (bytes[1] << 16) |
        (bytes[2] << 8) |
        bytes[3];
    if (length <= 0 || length > _maxFrameBytes) {
      _onLog?.call('frame length out of range: $length');
      _pending = null;
      pending.completeError(LanPairingException(
        LanPairingErrorCode.protocol,
        'frame length out of range: $length',
      ));
      close();
      return;
    }
    if (bytes.length < 4 + length) {
      _onLog?.call('frame incomplete: have ${bytes.length}B, want ${4 + length}B');
      _buffer.add(bytes);
      return;
    }
    _pending = null;
    pending.complete(bytes.sublist(4, 4 + length));
    if (bytes.length > 4 + length) {
      _buffer.add(bytes.sublist(4 + length));
    }
  }

  void _fail(String message) {
    final pending = _pending;
    _pending = null;
    pending?.completeError(
      LanPairingException(LanPairingErrorCode.network, message),
    );
  }
}

// ── Helpers ────────────────────────────────────────────────────────────────

/// Computes the LAN pairing fingerprint = hex(sha256(utf8(pem)))[:16]
/// (contract A8; byte-identical to the mini program's fingerprint16).
Future<String> computeLanFingerprint(String serverCertPem) async {
  final full =
      await const Sha256Hasher().hashBytes(utf8.encode(serverCertPem));
  return full.substring(0, _fingerprintHexLength);
}

String _base64ToHex(String b64) => base64Decode(b64)
    .map((b) => b.toRadixString(16).padLeft(2, '0'))
    .join();

List<int> _hexDecode(String hex) {
  final out = List<int>.filled(hex.length ~/ 2, 0);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}
