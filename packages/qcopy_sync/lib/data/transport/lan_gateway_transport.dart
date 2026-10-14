// LAN gateway [Transport] — the resident session for the hub's raw-TCP gateway.
//
// WHY THIS EXISTS. The kernel's whole session layer was written against
// `wss://host:port/ws`, but the hub has no `/ws` route at all
// (`hub/crates/api/src/routes/dashboard.rs:68` — "the hub has no
// live-push-connection registry until /ws lands"). All real sync traffic runs on
// the gateway at port 9443 (`gateway/src/lib.rs:36 DEFAULT_LAN_LISTEN`) with
// length-prefixed JSON frames and an encrypted session. This class makes that
// gateway speak the kernel's [Transport] interface so [Heartbeat],
// [CursorReplay], [PushClipUseCase], [OfflineQueue] and
// [ConnectionStateMachine] keep working untouched.
//
// ── DECISION: the transport owns the AUTH state machine (option (a)) ───────
// The task asked for a choice between (a) transport-owned AUTH and (b) keeping
// [AuthHandshaker] in charge behind a codec-install seam. (a) was chosen because
// (b) is not reachable with the current handshaker — it is structurally
// incompatible with the gateway on two independent counts, both verified against
// the hub:
//
//   1. `AuthHandshaker` sends `AUTH_PROOF{signature}` only
//      (auth_handshaker.dart:231-237 with AuthProofPayload, which has no other
//      field). The hub's `AuthProofPayload` REQUIRES
//      `client_ephemeral_x25519_pub` (messages.rs:63-70, no serde default), and
//      `connection.rs:347-352` breaks the connection outright when the payload
//      fails to deserialise. No ephemeral key → no session keys → no traffic.
//   2. `AuthHandshaker` signs via `Ed25519Signer.signChallenge(hex)`, which signs
//      the UTF-8 bytes OF THE HEX STRING (ed25519_signer.dart:48-50). The gateway
//      verifies over the 32 RAW challenge bytes (auth.rs:219-221
//      `verifying.verify(&pending.server_challenge, &sig)`) → `SIG_INVALID`.
//
// Making (b) work would mean injecting an ephemeral public key into a payload the
// handshaker does not own, plus a codec-install seam across an async boundary —
// implicit magic in both directions. With (a) the switchover is race-free **by
// construction**:
//   * one sequential consumer exists at any time — the handshake loop awaits
//     frames first, then hands the very same iterator to the active read loop, so
//     no frame can be observed twice or dropped;
//   * the codec is installed inside that loop, at the AUTH_OK frame, so a sealed
//     frame can never be handed to the plaintext decoder;
//   * `status` stays [TransportStatus.idle] until AUTH_OK, and [send] requires
//     [TransportStatus.connected], so a business frame cannot be written during
//     the handshake — the hub would treat it as an unknown handshake frame and
//     drop the connection (connection.rs:410-413);
//   * [connect] resolving IS the AUTH_OK event, so callers cannot observe
//     "connected but unsealed".
// The one genuine hub-side ordering hazard is handled too: the gateway installs
// its writer codec and registers the broadcast mailbox BEFORE it queues the
// plaintext AUTH_OK (connection.rs:385-407), so a sealed BROADCAST_CLIP can
// legally arrive first. Because the client can already derive the session keys at
// AUTH_CHALLENGE time (it holds every input: its own ephemeral, the challenge,
// the hub ephemeral and the fingerprint), such a frame is opened and HELD, then
// delivered once AUTH_OK has been processed.
//
// [AuthHandshaker] must NOT be run on this transport — see the class doc.
//
// ── DECISION: identity arrives through the constructor, not the Uri ────────
// `Transport.connect(Uri)` has no slot for a device id, so the endpoint Uri is
// data-only and identity is injected at construction:
//
//   final transport = LanGatewayTransport(
//     deviceId: deviceId,                 // from pairing (DeviceTrust.device_id)
//     keystore: keystore,                 // ed25519 identity, private key stays put
//     fingerprintStore: fingerprintStore, // TOFU pin from the pairing guide
//   );
//   await transport.connect(Uri.parse('qcopy-lan://${host}:${port ?? 9443}'));
//
// [LanGatewayEndpoint] owns the convention: scheme `qcopy-lan`, host, optional
// port (default 9443). Any other scheme is rejected with an [ArgumentError] that
// restates the convention, so a `wss://` Uri handed to this transport fails loudly
// instead of silently connecting somewhere wrong.
//
// ── Wire summary (see lan_frame_codec / lan_session_crypto / lan_wire_codec) ─
//   [4B BE len][JSON envelope]  plaintext through AUTH_OK
//   [4B BE len][24B nonce || XChaCha20-Poly1305(envelope)]  everything after
//
// Revocation is NOT a live event on this transport: the gateway has no KICKED
// frame (only the WS path defines it, and the gateway never bridges it), so
// revocation surfaces as `AUTH_FAIL{code:"REVOKED"}` on the NEXT [connect],
// reported as a fatal [LanAuthFailedException]. This transport never synthesises
// a KICKED envelope.
//
// This file is pure Dart (zero host-framework dependency).
library qcopy_sync.data.transport.lan_gateway_transport;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../auth/auth_handshaker.dart' show AuthResult;
import '../codec/message_codec.dart';
import '../datasources/fingerprint_store.dart';
import '../models/messages/message_envelope.dart';
import '../models/messages/message_payload.dart';
import '../models/messages/message_type.dart';
import '../../platform/keystore_interface.dart';
import 'frame_guard.dart';
import 'lan_frame_codec.dart';
import 'lan_session_crypto.dart';
import 'lan_wire_codec.dart';
import 'transport.dart';

/// Fatal socket-framing errors are terminal, so they are all one kind.
enum LanTransportErrorKind {
  /// Dial, read or write failed / the hub closed the socket unexpectedly.
  network,

  /// A dial, handshake or per-frame wait timed out.
  timeout,

  /// An unexpected frame type, or a frame that cannot be decoded.
  protocol,

  /// A hub frame is missing a field the gateway protocol requires.
  malformed,
}

/// A LAN gateway transport failure that is NOT an auth rejection.
class LanTransportException implements Exception {
  const LanTransportException(this.kind, this.reason);

  final LanTransportErrorKind kind;
  final String reason;

  @override
  String toString() => 'LanTransportException(${kind.name}: $reason)';
}

/// The gateway rejected the session (AUTH_FAIL), or the hub fingerprint did not
/// match the persisted pin.
///
/// [result] is exactly the shape `AuthHandshaker.handshake` used to return, so
/// existing app routing keeps working: `result.fatal` (REVOKED / BLOCKED /
/// fingerprint mismatch) means "route to the pairing guide"; anything else is a
/// retryable reconnect failure.
class LanAuthFailedException implements Exception {
  const LanAuthFailedException(this.result);

  final AuthResult result;

  /// Convenience: the AUTH_FAIL wire code, or null on fingerprint mismatch.
  String? get code => result.failCode;

  /// Convenience: REVOKED / BLOCKED / mismatch — the app must re-pair.
  bool get isFatal => result.fatal;

  @override
  String toString() => 'LanAuthFailedException($result)';
}

/// The gateway host/port carried by the `qcopy-lan://` endpoint Uri.
class LanGatewayEndpoint {
  const LanGatewayEndpoint({required this.host, required this.port});

  /// Hub default (`gateway/src/lib.rs:36` — `0.0.0.0:9443`).
  static const int defaultPort = 9443;

  /// Uri scheme identifying a LAN-gateway endpoint.
  static const String scheme = 'qcopy-lan';

  final String host;
  final int port;

  /// Parses [uri], which MUST look like `qcopy-lan://host[:port]`.
  ///
  /// Throws [ArgumentError] for any other scheme or a missing host — this is the
  /// seam where a `wss://` Uri handed to the wrong transport is caught.
  factory LanGatewayEndpoint.parse(Uri uri) {
    if (uri.scheme.toLowerCase() != scheme) {
      throw ArgumentError.value(
        uri.toString(),
        'uri',
        'LanGatewayTransport expects "$scheme://host[:$defaultPort]" — '
        'the gateway endpoint, not a wss:// URL',
      );
    }
    if (uri.host.isEmpty) {
      throw ArgumentError.value(
          uri.toString(), 'uri', 'missing host in "$scheme://host[:port]"');
    }
    return LanGatewayEndpoint(
      host: uri.host,
      port: uri.hasPort ? uri.port : defaultPort,
    );
  }

  Uri toUri() => Uri(scheme: scheme, host: host, port: port);

  @override
  String toString() => '$scheme://$host:$port';
}

/// Seam for dialling the gateway — tests point it at an in-process
/// [ServerSocket] on loopback (same pattern as `LanPairingClient`).
typedef LanSocketFactory = Future<Socket> Function(String host, int port);

/// [Transport] backed by the hub's LAN raw-TCP gateway.
///
/// One instance is one attempt: [connect] dials, runs AUTH and installs the
/// session codec; [close] is terminal and a fresh instance is required for the
/// next reconnect (mirrors [WebSocketTransport], and the gateway has no
/// in-place re-AUTH).
///
/// THE APP MUST NOT run [AuthHandshaker] against this transport: [connect] has
/// already authenticated, and the hub would treat the handshaker's AUTH frame as
/// a business frame and answer `ERROR{SCHEMA_INVALID}`. Treat a successful
/// [connect] as the AUTH_OK event (i.e. call
/// `ConnectionStateMachine.onAuthOk()` after it) and catch
/// [LanAuthFailedException] to route REVOKED / BLOCKED / fingerprint-mismatch to
/// the pairing guide.
class LanGatewayTransport implements Transport {
  /// Creates a one-shot gateway transport.
  ///
  /// [deviceId] is the hub-assigned device id from pairing. [keystore] signs the
  /// challenge (ed25519 private key never leaves it, BR-T05).
  /// [fingerprintStore] holds the pinned hub fingerprint: a persisted value MUST
  /// match the hub's presented certificate before anything is trusted, and the
  /// pin is (re-)written after AUTH_OK — first session after pairing therefore
  /// TOFU-anchors it, exactly like `LanPairingClient.authenticate`.
  ///
  /// [codec] defaults to [LanWireCodec], which adapts the contract models to the
  /// gateway dialect; pass a plain `JsonMessageCodec` only for tests that want
  /// raw contract bytes.
  LanGatewayTransport({
    required String deviceId,
    required KeyStoreInterface keystore,
    required FingerprintStore fingerprintStore,
    MessageCodec? codec,
    LanSocketFactory? socketFactory,
    FrameGuard? frameGuard,
    Duration? connectTimeout,
    Duration? handshakeTimeout,
    Random? random,
    void Function(String message)? onLog,
  })  : _deviceId = deviceId,
        _keystore = keystore,
        _fingerprintStore = fingerprintStore,
        _codec = codec ?? const LanWireCodec(),
        _socketFactory = socketFactory ?? Socket.connect,
        // Sealed frames add a 24B nonce + 16B tag inside the 4 MiB wire cap, so
        // the client-side guard must budget the PLAINTEXT at 4 MiB - 40.
        _frameGuard = frameGuard ??
            FrameGuard(maxBytes: kLanMaxFrameBytes - kLanSealedOverhead),
        _connectTimeout = connectTimeout ?? _defaultConnectTimeout,
        _handshakeTimeout = handshakeTimeout ?? _defaultHandshakeTimeout,
        _random = random ?? Random.secure(),
        _onLog = onLog;

  /// Dial timeout (mini program parity, lan_pairing_client.dart:40).
  static const Duration _defaultConnectTimeout = Duration(seconds: 8);

  /// Whole-handshake budget. Comfortably inside the hub's 30 s proof window
  /// (auth.rs:30 `MAX_SKEW_MS = 30_000`).
  static const Duration _defaultHandshakeTimeout = Duration(seconds: 10);

  /// Wait for one inbound frame during the handshake.
  static const Duration _frameTimeout = Duration(seconds: 6);

  final String _deviceId;
  final KeyStoreInterface _keystore;
  final FingerprintStore _fingerprintStore;
  final MessageCodec _codec;
  final LanSocketFactory _socketFactory;
  final FrameGuard _frameGuard;
  final Duration _connectTimeout;
  final Duration _handshakeTimeout;
  final Random _random;
  final void Function(String message)? _onLog;

  _SocketLink? _link;
  StreamIterator<Uint8List>? _frames;
  TransportStatus _status = TransportStatus.idle;

  /// Installed at AUTH_OK; null means "not sealed yet".
  LanSessionCodec? _sessionCodec;

  /// Derived at AUTH_CHALLENGE, so a sealed frame that overtakes AUTH_OK can be
  /// opened instead of corrupting the stream (see the file header).
  LanSessionCodec? _pendingCodec;

  /// Sealed frames opened before AUTH_OK was processed, in wire order.
  final List<Uint8List> _heldPlaintext = [];

  /// Serialized write chain: seals then frames, so outbound order is preserved.
  Future<void> _writeChain = Future<void>.value();

  Completer<void>? _activeLoopDone;

  // onListen replays frames parked while nobody listened (see [_deliver]);
  // late final because the callback is an instance method.
  late final StreamController<MessageEnvelope> _incomingController =
      StreamController<MessageEnvelope>.broadcast(onListen: _flushHeld);

  /// Device id the session authenticated as (echoed by AUTH_OK).
  String get deviceId => _deviceId;

  /// Hub certificate fingerprint pinned for this session (null before connect).
  String? get serverFingerprint => _serverFingerprint;
  String? _serverFingerprint;

  /// Hub unix_ms from AUTH_OK — the only authoritative clock reading available
  /// before the first ACK (gateway replies echo the REQUEST ts, bridge.rs:152).
  int? get authServerTs => _authServerTs;
  int? _authServerTs;

  /// Whether the session codec is installed (i.e. AUTH_OK was reached). Always
  /// true while [status] is [TransportStatus.connected].
  bool get isSealed => _sessionCodec != null;

  // ── Transport interface ──────────────────────────────────────────────────

  @override
  TransportStatus get status => _status;

  @override
  Stream<MessageEnvelope> get incoming => _incomingController.stream;

  @override
  Future<void> connect(Uri uri) async {
    if (_status != TransportStatus.idle) {
      throw StateError('Cannot connect: transport is $_status, expected idle');
    }

    final endpoint = LanGatewayEndpoint.parse(uri);
    try {
      await _handshake(endpoint);
    } on LanAuthFailedException {
      // AUTH failure: the socket is dead and nothing further can arrive, but
      // the incoming stream stays OPEN — a late listener must observe
      // silence (no invented KICKED / error frame), not an instant done.
      await _teardown(surfaceError: false, closeIncoming: false);
      rethrow;
    } on LanTransportException {
      await _teardown(surfaceError: false);
      rethrow;
    } catch (e) {
      // Anything unexpected (socket, JSON cast, crypto) is a transport failure.
      await _teardown(surfaceError: false);
      throw LanTransportException(
          LanTransportErrorKind.network, 'LAN auth failed: $e');
    }
  }

  @override
  void send(MessageEnvelope msg) {
    if (_status != TransportStatus.connected) {
      throw StateError('Cannot send: transport is $_status, expected connected');
    }

    final encoded = _codec.encode(msg);
    // Client-side guard before the bytes reach the wire (contract §2.2).
    _frameGuard.guard(encoded);

    final codec = _sessionCodec;
    final link = _link;
    if (codec == null || link == null) {
      throw StateError('Cannot send: session codec is not installed');
    }

    final plain = Uint8List.fromList(utf8.encode(encoded));
    _writeChain = _writeChain.then((_) async {
      // The session may have died while this frame was queued.
      if (_status != TransportStatus.connected) return;
      final sealed = await codec.seal(plain);
      link.write(encodeLanFrame(sealed));
      _log('sealed ${msg.type.wireName} ${sealed.length}B');
    }).catchError((Object error, StackTrace stack) {
      _failTransport(error, stack, 'outbound frame failed');
    });
  }

  @override
  Future<void> close() async {
    if (_status == TransportStatus.closing || _status == TransportStatus.closed) {
      return;
    }
    if (_status == TransportStatus.idle) {
      _status = TransportStatus.closed;
      await _closeIncoming();
      return;
    }
    _log('closing');
    await _teardown(surfaceError: false);
  }

  // ── Handshake (AUTH → AUTH_OK) ───────────────────────────────────────────

  Future<void> _handshake(LanGatewayEndpoint endpoint) async {
    _log('dial ${endpoint.host}:${endpoint.port}');
    final Socket socket;
    try {
      socket = await _socketFactory(endpoint.host, endpoint.port)
          .timeout(_connectTimeout,
              onTimeout: () => throw TimeoutException('connect timeout'));
    } on TimeoutException {
      throw const LanTransportException(
          LanTransportErrorKind.timeout, 'connect timed out');
    } catch (e) {
      throw LanTransportException(
          LanTransportErrorKind.network, 'connect failed: $e');
    }
    _link = _SocketLink(socket, onLog: _onLog);
    // ONE sequential consumer for the whole connection lifetime: the handshake
    // loop below, then the active read loop. No frame can be observed twice.
    _frames = StreamIterator<Uint8List>(_link!.frames);

    // The X25519 ephemeral belongs to the transport (the hub requires it in
    // AUTH_PROOF and the private half never leaves this object).
    final ephemeral = await lanNewEphemeralKeyPair();
    final ephemeralPub =
        await ephemeral.extractPublicKey() as SimplePublicKey;

    // ONE sequential consumer: _awaitEnvelope drives the iterator through the
    // handshake, then _startActiveLoop() takes the same iterator over. A
    // prefetch here would both throw "Already waiting for next" and swallow
    // the AUTH_CHALLENGE frame into a future nobody awaits.
    await _runAuth(ephemeral, ephemeralPub);
  }

  Future<void> _runAuth(KeyPair ephemeral, SimplePublicKey ephemeralPub) async {
    final overall = _handshakeTimeout;
    late final Future<void> flow;
    flow = () async {
      // ── Step 1: AUTH{device_id, client_challenge} (plaintext) ────────────
      final clientChallenge = _generateHex(32);
      _writePlaintext(MessageEnvelope(
        proto: 'v1',
        type: MessageType.auth,
        msgId: _generateMsgId(),
        ts: DateTime.now().millisecondsSinceEpoch,
        payload: _RawPayload({
          'device_id': _deviceId,
          'client_challenge': clientChallenge,
        }),
      ));
      _log('AUTH sent (device_id=$_deviceId)');

      // ── Step 2: AUTH_CHALLENGE ──────────────────────────────────────────
      final challenge = await _awaitEnvelope('AUTH_CHALLENGE');
      final challengePayload = _requireMap(challenge, 'AUTH_CHALLENGE');
      final serverChallengeHex = _requireString(
          challengePayload, 'server_challenge', 'AUTH_CHALLENGE');
      final certPem =
          _requireString(challengePayload, 'server_cert_pem', 'AUTH_CHALLENGE');
      final serverEphemeralB64 = _requireString(
          challengePayload, 'server_ephemeral_x25519_pub', 'AUTH_CHALLENGE');

      final serverChallenge = _hexDecode(serverChallengeHex);
      if (serverChallenge.length != kLanKeyBytes) {
        throw const LanTransportException(LanTransportErrorKind.malformed,
            'AUTH_CHALLENGE server_challenge must be 32-byte hex');
      }
      final serverEphemeral = base64Decode(serverEphemeralB64);
      if (serverEphemeral.length != kLanKeyBytes) {
        throw const LanTransportException(LanTransportErrorKind.malformed,
            'AUTH_CHALLENGE server_ephemeral_x25519_pub must decode to 32 bytes');
      }

      // ── Step 3: fingerprint pin BEFORE trusting anything ────────────────
      final fingerprint = await lanServerFingerprint16(certPem);
      final persisted = await _fingerprintStore.getFingerprint();
      if (persisted != null && persisted != fingerprint) {
        _log('fingerprint mismatch: persisted=$persisted presented=$fingerprint');
        throw LanAuthFailedException(AuthResult.fingerprintMismatch(
          reason: 'computed $fingerprint does not match persisted $persisted',
        ));
      }
      _serverFingerprint = fingerprint;

      // Derive the session keys NOW. Every input is known at this point, which
      // is what makes it safe to open a sealed frame that overtakes AUTH_OK.
      final shared = await lanX25519SharedSecret(
        ephemeral: ephemeral,
        peerPublicKey: serverEphemeral,
      );
      final transcript = await lanTranscriptHash(
        serverChallenge: serverChallenge,
        clientEphemeralPub: ephemeralPub.bytes,
        serverEphemeralPub: serverEphemeral,
        fingerprintHex16: fingerprint,
      );
      final keys = await lanDeriveSessionKeys(
        sharedSecret: shared,
        transcript: transcript,
      );
      _pendingCodec = LanSessionCodec.clientSide(keys);

      // ── Step 4: AUTH_PROOF (plaintext, inside the hub's 30 s window) ─────
      // Signature over the RAW 32 challenge bytes (auth.rs:219-221) — NOT the
      // hex string, NOT JSON, NOT prehashed.
      final signature = await _keystore.sign(serverChallenge);
      _writePlaintext(MessageEnvelope(
        proto: 'v1',
        type: MessageType.authProof,
        msgId: _generateMsgId(),
        ts: DateTime.now().millisecondsSinceEpoch,
        payload: _RawPayload({
          'signature': signature,
          'client_ephemeral_x25519_pub': base64Encode(ephemeralPub.bytes),
        }),
      ));
      _log('AUTH_PROOF sent');

      // ── Step 5: AUTH_OK — the LAST plaintext frame ───────────────────────
      final ok = await _awaitEnvelope('AUTH_OK');
      final okPayload = _requireMap(ok, 'AUTH_OK');
      final okDeviceId = _requireString(okPayload, 'device_id', 'AUTH_OK');
      final serverTs = okPayload['server_ts'];
      if (serverTs is! int) {
        throw const LanTransportException(
            LanTransportErrorKind.malformed, 'AUTH_OK server_ts must be an int');
      }

      // ── Step 6: install the codec, then and only then go connected ───────
      _sessionCodec = _pendingCodec;
      _pendingCodec = null;
      _authServerTs = serverTs;
      _deviceIdFromHub = okDeviceId;
      await _fingerprintStore.setFingerprint(fingerprint);
      _log('AUTH_OK deviceId=$okDeviceId — session sealed');

      // Active-phase reading continues on the SAME iterator.
      _startActiveLoop();
      _status = TransportStatus.connected;

      // Flush anything held from before AUTH_OK, in wire order. _deliver may
      // park frames back into _heldPlaintext (no listener yet), so hand it a
      // copy — never iterate the live list while delivering.
      final pending = List.of(_heldPlaintext);
      _heldPlaintext.clear();
      for (final held in pending) {
        _deliver(held);
      }
    }();

    try {
      await flow.timeout(overall, onTimeout: () {
        throw const LanTransportException(
            LanTransportErrorKind.timeout, 'AUTH handshake timed out');
      });
    } on TimeoutException {
      throw const LanTransportException(
          LanTransportErrorKind.timeout, 'AUTH handshake timed out');
    }
  }

  String? _deviceIdFromHub;

  /// The `device_id` the hub echoed in AUTH_OK. Normally identical to the
  /// [LanGatewayTransport] constructor's device id; exposed so the app can
  /// assert / log identity agreement after the handshake (a divergence means
  /// the hub re-registered the device and the stored id is stale).
  String? get deviceIdFromHub => _deviceIdFromHub;

  /// Reads frames until one yields the expected handshake envelope.
  ///
  /// AUTH_FAIL is translated into a [LanAuthFailedException] wherever it
  /// appears, and a sealed frame (opened with the pre-derived key) is held.
  Future<Map<String, dynamic>> _awaitEnvelope(String expectedType) async {
    while (true) {
      final Uint8List frame;
      try {
        final iter = _frames!;
        final hasNext = await iter.moveNext().timeout(_frameTimeout,
            onTimeout: () => throw TimeoutException('frame wait'));
        if (!hasNext) {
          throw const LanTransportException(LanTransportErrorKind.network,
              'hub closed the connection during AUTH');
        }
        frame = iter.current;
      } on TimeoutException {
        throw const LanTransportException(
            LanTransportErrorKind.timeout, 'timed out waiting for a hub frame');
      }

      final decoded = _tryDecodePlaintext(frame);
      if (decoded != null) {
        final type = decoded['type'];
        if (type == 'AUTH_FAIL') {
          final payload = decoded['payload'];
          final code = payload is Map<String, dynamic>
              ? payload['code'] as String?
              : null;
          final reason = payload is Map<String, dynamic>
              ? payload['reason'] as String?
              : null;
          _log('AUTH_FAIL code=$code reason=$reason');
          throw LanAuthFailedException(AuthResult.fail(
            code: code ?? 'AUTH_FAIL',
            reason: reason ?? 'rejected by hub',
            fatal: _fatalAuthFailCodes.contains(code),
          ));
        }
        if (type == expectedType) return decoded;
        throw LanTransportException(
          LanTransportErrorKind.protocol,
          'expected $expectedType, got $type',
        );
      }

      // Not plaintext. During AUTH the only legitimate explanation is a sealed
      // frame the hub queued ahead of AUTH_OK (connection.rs:385-407).
      final codec = _pendingCodec ?? _sessionCodec;
      if (codec == null) {
        throw const LanTransportException(LanTransportErrorKind.protocol,
            'handshake frame is not a JSON envelope');
      }
      final Uint8List plain;
      try {
        plain = await codec.open(frame);
      } on Object catch (e) {
        throw LanTransportException(LanTransportErrorKind.protocol,
            'pre-AUTH_OK frame is neither plaintext nor session-authentic: $e');
      }
      _log('held sealed frame received before AUTH_OK (${plain.length}B)');
      _heldPlaintext.add(plain);
    }
  }

  Map<String, dynamic>? _tryDecodePlaintext(Uint8List frame) {
    try {
      final decoded = jsonDecode(utf8.decode(frame));
      if (decoded is Map<String, dynamic>) return decoded;
      return null;
    } catch (_) {
      return null;
    }
  }

  // ── Active phase ─────────────────────────────────────────────────────────

  void _startActiveLoop() {
    _activeLoopDone = Completer<void>();
    unawaited(_activeReadLoop());
  }

  Future<void> _activeReadLoop() async {
    final iter = _frames;
    final codec = _sessionCodec;
    if (iter == null || codec == null) {
      _finishActiveLoop();
      return;
    }
    while (true) {
      final Uint8List frame;
      try {
        if (!await iter.moveNext()) break; // hub hung up
        frame = iter.current;
      } on Object catch (error, stack) {
        // Framing errors and socket errors are terminal, and are surfaced once.
        _failTransport(error, stack, 'inbound stream failed');
        return;
      }

      final Uint8List plain;
      try {
        plain = await codec.open(frame);
      } on Object catch (error, stack) {
        // MAC failure / truncated frame: the hub hard-closes on the same
        // condition (connection.rs:163-169), so do the same after reporting it.
        _failTransport(error, stack, 'inbound frame failed authentication');
        return;
      }

      final MessageEnvelope envelope;
      try {
        envelope = _codec.decode(utf8.decode(plain));
      } on Object catch (error, stack) {
        // Malformed JSON in the active phase is equally terminal
        // (connection.rs:171-177).
        _failTransport(error, stack, 'inbound envelope could not be decoded');
        return;
      }
      if (_incomingController.isClosed || _status != TransportStatus.connected) {
        return;
      }
      _incomingController.add(envelope);
    }
    await _remoteClosed();
  }

  /// Decodes a held pre-AUTH_OK frame and publishes it.
  void _deliver(Uint8List plain) {
    if (_status != TransportStatus.connected) return;
    if (!_incomingController.hasListener) {
      // A broadcast stream drops events nobody listens to. The hub legally
      // delivered this frame already (connection.rs:385-407), so park it and
      // let [_flushHeld] replay it when the first listener attaches — the
      // session subscribes right after connect(), never mid-frame.
      _heldPlaintext.add(plain);
      return;
    }
    _decodeAndAdd(plain);
  }

  void _decodeAndAdd(Uint8List plain) {
    try {
      final envelope = _codec.decode(utf8.decode(plain));
      if (!_incomingController.isClosed) _incomingController.add(envelope);
    } on Object catch (error, stack) {
      _failTransport(error, stack, 'held frame could not be decoded');
    }
  }

  /// Replays frames parked while nobody listened (see [_deliver]).
  void _flushHeld() {
    if (_heldPlaintext.isEmpty) return;
    final pending = List.of(_heldPlaintext);
    _heldPlaintext.clear();
    for (final plain in pending) {
      if (_incomingController.isClosed) return;
      _decodeAndAdd(plain);
    }
  }

  // ── Teardown helpers ────────────────────────────────────────────────────

  void _failTransport(Object error, StackTrace stack, String context) {
    _log('$context: $error');
    if (!_incomingController.isClosed) {
      _incomingController.addError(_toTransportError(error), stack);
    }
    unawaited(_teardown(surfaceError: false));
  }

  Object _toTransportError(Object error) {
    if (error is LanFrameException) {
      // Framing errors are terminal on the hub too — keep the typed frame so
      // callers can tell them apart from a decode failure.
      return error;
    }
    if (error is LanSessionDecryptException) return error;
    if (error is LanTransportException) return error;
    return LanTransportException(
        LanTransportErrorKind.protocol, 'stream failure: $error');
  }

  Future<void> _remoteClosed() async {
    _log('hub closed the connection');
    await _teardown(surfaceError: false);
  }

  Future<void> _teardown({
    required bool surfaceError,
    bool closeIncoming = true,
  }) async {
    if (_status == TransportStatus.closed) {
      if (closeIncoming) await _closeIncoming();
      return;
    }
    _status = TransportStatus.closing;

    final iter = _frames;
    _frames = null;
    final link = _link;
    _link = null;
    _sessionCodec = null;
    _pendingCodec = null;
    _heldPlaintext.clear();
    _finishActiveLoop();

    try {
      await iter?.cancel();
    } catch (_) {
      // Cancelling an already-aborted subscription can throw; teardown ignores it.
    }
    await link?.dispose();

    _status = TransportStatus.closed;
    if (closeIncoming) await _closeIncoming();
  }

  void _finishActiveLoop() {
    final done = _activeLoopDone;
    _activeLoopDone = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  Future<void> _closeIncoming() async {
    if (!_incomingController.isClosed) await _incomingController.close();
  }

  /// Writes a handshake-phase frame straight to the wire (never sealed).
  void _writePlaintext(MessageEnvelope msg) {
    final json = _codec.encode(msg);
    _link!.write(encodeLanFrame(utf8.encode(json)));
  }

  // ── Small validation helpers ─────────────────────────────────────────────

  Map<String, dynamic> _requireMap(Map<String, dynamic> envelope, String type) {
    final payload = envelope['payload'];
    if (payload is Map<String, dynamic>) return payload;
    throw LanTransportException(
        LanTransportErrorKind.malformed, '$type payload is not an object');
  }

  String _requireString(
      Map<String, dynamic> payload, String field, String type) {
    final value = payload[field];
    if (value is String && value.isNotEmpty) return value;
    throw LanTransportException(LanTransportErrorKind.malformed,
        '$type is missing the "$field" field');
  }

  void _log(String message) => _onLog?.call(message);

  String _generateHex(int byteLength) {
    final bytes =
        List<int>.generate(byteLength, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Decodes the hub's lowercase hex fields (`server_challenge`, the pin).
  /// Mixed-case input is tolerated; odd length throws [FormatException].
  List<int> _hexDecode(String hex) {
    final clean = hex.trim();
    if (clean.length.isOdd) {
      throw FormatException('odd-length hex: ${clean.length} chars');
    }
    return List<int>.generate(
      clean.length ~/ 2,
      (i) => int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16),
    );
  }

  String _generateMsgId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }
}

/// AUTH_FAIL codes that require re-pairing (contract §5.2) — the same set
/// [AuthHandshaker] classifies as fatal, kept in sync deliberately.
const Set<String> _fatalAuthFailCodes = <String>{'REVOKED', 'BLOCKED'};

/// One live gateway socket: raw bytes in, whole frame payloads out.
class _SocketLink {
  _SocketLink(this._socket, {void Function(String message)? onLog})
      : _onLog = onLog {
    _subscription = _socket.listen(
      (chunk) {
        _decoder.add(chunk);
        final List<Uint8List> frames;
        try {
          frames = _decoder.takeFrames();
        } on Object catch (error, stack) {
          // ANY framing error is a hard socket teardown, with no error frame —
          // exactly what frame.rs + connection.rs:137 do on the hub side.
          _onLog?.call('framing error: $error');
          if (!_controller.isClosed) _controller.addError(error, stack);
          destroy();
          return;
        }
        for (final frame in frames) {
          if (!_controller.isClosed) _controller.add(frame);
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!_controller.isClosed) _controller.addError(error, stack);
        destroy();
      },
      onDone: () {
        if (!_controller.isClosed) {
          unawaited(_controller.close());
        }
      },
      cancelOnError: true,
    );
  }

  final Socket _socket;
  final LanFrameDecoder _decoder = LanFrameDecoder();
  final void Function(String message)? _onLog;
  final StreamController<Uint8List> _controller =
      StreamController<Uint8List>();
  StreamSubscription<Uint8List>? _subscription;

  /// Whole frame payloads (header stripped), buffered until a listener attaches.
  Stream<Uint8List> get frames => _controller.stream;

  /// Writes one already-encoded frame (`[4B len][payload]`).
  void write(List<int> frameBytes) {
    if (_controller.isClosed) {
      throw const LanTransportException(
          LanTransportErrorKind.network, 'socket already torn down');
    }
    _socket.add(frameBytes);
  }

  void destroy() {
    try {
      _socket.destroy();
    } catch (_) {
      // Already dead — teardown is best-effort.
    }
  }

  Future<void> dispose() async {
    final sub = _subscription;
    _subscription = null;
    try {
      await sub?.cancel();
    } catch (_) {
      // Socket errors during teardown are expected.
    }
    destroy();
    if (!_controller.isClosed) await _controller.close();
  }
}

/// A payload passthrough used for the handshake frames, whose fields the hub
/// validates structurally rather than through the contract models.
///
/// `AuthProofPayload` / `AuthChallengePayload` cannot express the gateway's
/// ephemeral-key fields (see the file header), and inventing new payload models
/// would leak gateway-only shapes into the shared contract layer, so the
/// transport emits the wire maps directly through this adapter.
class _RawPayload extends MessagePayload {
  _RawPayload(this.fields);

  final Map<String, dynamic> fields;

  @override
  Map<String, dynamic> toJson() => fields;
}
