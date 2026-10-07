// T-28 / M3: MobileSyncSession — the authenticated WS session orchestrator.
//
// The sync kernel (qcopy_sync) ships every part of a live connection but no
// orchestrator: Transport, AuthHandshaker, ConnectionStateMachine,
// ReconnectBackoff, Heartbeat, OfflineQueue, CursorReplay and PushClipUseCase
// are all individual, framework-free pieces. This class composes them into
// one observable, reconnecting, send/receive-capable session (tech spec
// §5.1 decision 1: the orchestrator lives in the app layer, the kernel stays
// untouched).
//
// Responsibilities (and nothing else — SRP):
//   * connection lifecycle: connect → AUTH → online, with backoff retries
//   * heartbeat wiring and dead-connection detection
//   * revocation / fingerprint-mismatch / key-loss convergence into a single
//     [SessionEvent] stream the UI routes on (US-T08 AC7–AC9, BR-T08)
//   * offline PUSH_CLIP queue drain after reconnect (BR-T07)
//   * cursor-based incremental SYNC replay on demand ([resync])
//
// Everything crosses kernel abstractions (DIP); the only concrete kernel
// types constructed here are the stateless orchestrating helpers
// (AuthHandshaker, CursorReplay) which carry no I/O.
library;

import 'dart:async';

import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_app/core/di/debug_log.dart';

/// Creates a fresh one-shot [Transport] per connection attempt.
///
/// Kernel transports are single-use (connect once, close once); reconnects
/// must always build a new instance, which is exactly what this factory is
/// for. Tests inject a scripted fake; production injects a
/// [WebSocketTransport] builder via `di/sync_providers.dart`.
typedef TransportFactory = Transport Function();

/// Which protocol surface reported the revocation (BR-T08 / US-T08 AC8).
enum SessionRevocationSource {
  /// WS `KICKED{reason:"revoked"}` frame on an established connection.
  kicked,

  /// AUTH handshake answered `AUTH_FAIL{code:"REVOKED"}` (or BLOCKED).
  authFail,

  /// Two consecutive REST 401s on signed requests (BR-T08 / P11).
  restUnauthorized,
}

/// Session-level signals the UI routes on (tech spec §3 `SessionEvent`).
///
/// Sealed so consumers exhaustively switch today and new variants extend the
/// family without touching existing classes (OCP).
sealed class SessionEvent {
  const SessionEvent();
}

/// The device was revoked server-side; route to the pairing guide (/revoked).
final class SessionRevoked extends SessionEvent {
  const SessionRevoked({required this.source, this.code, this.reason});

  final SessionRevocationSource source;

  /// AUTH_FAIL code (`REVOKED`, `BLOCKED`) or REST 401 body code when known.
  final String? code;

  /// Raw transport-level reason (e.g. the KICKED `reason` field).
  final String? reason;

  @override
  String toString() => 'SessionRevoked(source: $source, code: $code, '
      'reason: $reason)';
}

/// The server fingerprint no longer matches the persisted value — the hub
/// migrated or is being impersonated; refuse to connect and prompt re-pairing
/// (US-T08 AC7 / contract A8).
final class SessionFingerprintMismatch extends SessionEvent {
  const SessionFingerprintMismatch({this.detail});

  final String? detail;

  @override
  String toString() => 'SessionFingerprintMismatch($detail)';
}

/// The ed25519 private key is missing/corrupted (reinstall, device switch);
/// the device cannot sign and must re-pair (US-T08 AC9 / BR-T05).
final class SessionKeyUnavailable extends SessionEvent {
  const SessionKeyUnavailable({required this.message});

  final String message;

  @override
  String toString() => 'SessionKeyUnavailable($message)';
}

/// Orchestrates one authenticated WebSocket session out of kernel parts.
///
/// Construct once per app run and keep it resident; [start]/[stop] control
/// the connection loop. All timing collaborators are injectable so tests can
/// drive reconnect schedules deterministically.
class MobileSyncSession {
  /// Creates a session bound to the hub at [host]:[port].
  ///
  /// Defaults follow the protocol contract: WSS-only endpoint `/ws`
  /// (contract §1.1 mandates TLS), BR-T06 backoff (1s base / 30s max /
  /// ±20% jitter / 5min slow after 10 consecutive failures) and §2.3
  /// heartbeat (30s PING, drop after 3 misses).
  MobileSyncSession({
    required TransportFactory transportFactory,
    required KeyStoreInterface keystore,
    required FingerprintStore fingerprintStore,
    required LocalStore localStore,
    required this.deviceId,
    required this.host,
    required this.port,
    Heartbeat? heartbeat,
    ReconnectBackoff? backoff,
    AuthHandshaker? handshaker,
    CursorReplay? cursorReplay,
    OfflineQueue? offlineQueue,
    DedupGuard? dedupGuard,
  })  : _transportFactory = transportFactory,
        _keystore = keystore,
        _fingerprintStore = fingerprintStore,
        _localStore = localStore,
        _heartbeat = heartbeat ?? Heartbeat(),
        _backoff = backoff ?? ReconnectBackoff(),
        _handshaker = handshaker ?? AuthHandshaker(),
        _cursorReplay = cursorReplay ?? CursorReplay(),
        _offlineQueue = offlineQueue ?? OfflineQueue(),
        _dedupGuard = dedupGuard ?? DedupGuard() {
    _machine.stateStream.listen((_) => _emitStatus());
  }

  final TransportFactory _transportFactory;
  final KeyStoreInterface _keystore;
  final FingerprintStore _fingerprintStore;
  final LocalStore _localStore;
  final AuthHandshaker _handshaker;
  final CursorReplay _cursorReplay;
  final ReconnectBackoff _backoff;
  final Heartbeat _heartbeat;
  final ConnectionStateMachine _machine = ConnectionStateMachine();
  final OfflineQueue _offlineQueue;
  final DedupGuard _dedupGuard;

  /// Queue shared with out-of-band senders (desktop clipboard watcher,
  /// T-107) so their sends drain on the same reconnect loop.
  OfflineQueue get offlineQueue => _offlineQueue;

  /// Dedup guard shared with receive-side pipelines (BR-T02 echo
  /// suppression) — the same instance the push path consults.
  DedupGuard get dedupGuard => _dedupGuard;

  /// BR-T08 / P11: consecutive REST 401s that add up to a revocation.
  static const int _restUnauthorizedThreshold = 2;

  /// Push failures that are transport-level and therefore re-queueable.
  static const String _streamClosedCode = 'STREAM_CLOSED';

  /// Synthetic code surfaced when pushing without a live session.
  static const String _offlineCode = 'OFFLINE';

  /// This device's id as registered with the hub during pairing.
  final String deviceId;

  /// Hub host (IP or hostname from pairing / settings).
  final String host;

  /// Hub port (contract default 8443).
  final int port;

  /// WSS endpoint per contract §1.1 (all WS traffic is TLS-encrypted).
  Uri get _uri => Uri(scheme: 'wss', host: host, port: port, path: '/ws');

  // -- Reactive state -------------------------------------------------------

  /// Broadcast status stream; each new subscriber is first seeded with the
  /// current snapshot (via a microtask, so listening during add() is safe).
  late final StreamController<ConnectionStatus> _statusController =
      StreamController<ConnectionStatus>.broadcast(
    onListen: () => scheduleMicrotask(() {
      if (!_statusController.isClosed) _statusController.add(_snapshot());
    }),
  );

  final StreamController<SessionEvent> _eventsController =
      StreamController<SessionEvent>.broadcast();

  final StreamController<MessageEnvelope> _incomingController =
      StreamController<MessageEnvelope>.broadcast();

  /// Connect-loop bookkeeping.
  bool _running = false;

  /// Set when the session must NOT reconnect again (revoked / fingerprint
  /// mismatch / key unavailable) until the device re-pairs.
  bool _halted = false;

  /// True between AUTH_OK and connection teardown.
  bool _sessionActive = false;

  Transport? _currentTransport;
  PushClipUseCase? _pushUseCase;
  StreamSubscription<MessageEnvelope>? _incomingSub;
  int _restUnauthorizedStreak = 0;
  int? _secondsToNextRetry;

  // -- Public interface (tech spec §3) --------------------------------------

  /// Live connection-status snapshots for UI consumers.
  ///
  /// Bridges [ConnectionStateMachine.stateStream] plus the backoff schedule
  /// (attempt counter + whole seconds to the next retry, refreshed when a
  /// retry is scheduled — not on a per-second tick). New subscribers receive
  /// the current snapshot first.
  Stream<ConnectionStatus> get status => _statusController.stream;

  /// Post-auth inbound envelopes for the receive pipeline and the assistant
  /// page (BROADCAST_*, FILE_CHUNK, ACK, …).
  ///
  /// PONG and KICKED are session-internal and never forwarded.
  Stream<MessageEnvelope> get incoming => _incomingController.stream;

  /// Session-level signals: revoked / fingerprintMismatch / keyUnavailable.
  Stream<SessionEvent> get events => _eventsController.stream;

  /// Whether an authenticated channel is currently established.
  bool get isOnline => _sessionActive;

  /// Payloads parked in the offline queue awaiting the next drain.
  int get pendingQueueLength => _offlineQueue.length;

  /// Starts the connect loop. No-op when already running or when the machine
  /// is parked in needsPairing (the device must re-pair first).
  Future<void> start() async {
    if (_running) return;
    if (_machine.state == ConnectionState.needsPairing) return;
    _running = true;
    _halted = false;
    _machine.resume();
    unawaited(_connectLoop());
  }

  /// Stops the session and releases the transport (user pause → offline).
  Future<void> stop() async {
    _running = false;
    await _teardownTransport();
    _machine.onUserPause();
    _secondsToNextRetry = null;
    _emitStatus();
  }

  /// Sends one PUSH_CLIP over the authenticated channel.
  ///
  /// While offline (or when the transport dies mid-await) the payload is
  /// parked in the offline queue for the next drain and a
  /// `PushClipException('OFFLINE' | 'STREAM_CLOSED')` is thrown so the caller
  /// knows the content is queued, not delivered. Business rejections
  /// (QUOTA_EXCEEDED, SCHEMA_INVALID, …) are NOT queued — retrying them
  /// would poison the backlog.
  Future<PushClipResult> push(PushClipPayload payload) async {
    final useCase = _pushUseCase;
    if (!_sessionActive || useCase == null) {
      _offlineQueue.enqueue(payload);
      throw const PushClipException(code: _offlineCode);
    }
    try {
      return await useCase.push(payload);
    } on PushClipException catch (e) {
      if (e.code == _streamClosedCode) {
        _offlineQueue.enqueue(payload);
      }
      rethrow;
    }
  }

  /// Sends one raw control envelope (PIN, …) over the authenticated channel
  /// (T-37 wiring for the pin toggle; no offline queue — control messages
  /// are user-triggered and must surface their failure immediately).
  ///
  /// Throws [PushClipException]('OFFLINE') while no channel is established;
  /// transport-level failures (frame too large, channel closing) propagate
  /// from [Transport.send] as-is.
  void sendEnvelope(MessageEnvelope envelope) {
    final transport = _currentTransport;
    if (!_sessionActive || transport == null) {
      throw const PushClipException(code: _offlineCode);
    }
    transport.send(envelope);
  }

  /// The live authenticated transport, or null while offline.
  ///
  /// Consumers that need direct transport access (WS file download chunks,
  /// T-35) resolve this lazily per attempt and must tolerate null.
  Transport? get liveTransport => _currentTransport;

  /// Cursor SYNC incremental replay + queue drain (foreground `resumed`).
  ///
  /// Sends `SYNC{last_cursor}` from the persisted cursor, pages through
  /// SYNC_BATCH, persists the advanced cursor on success, then drains the
  /// offline queue. Returns the replay outcome; when offline the result is
  /// unsuccessful and nothing is sent (BR-T07 / UI §2.3.1).
  Future<CursorReplayResult> resync() async {
    final lastCursor = await _localStore.getCursor() ?? 0;
    final transport = _currentTransport;
    if (!_sessionActive || transport == null) {
      return CursorReplayResult(
        records: const [],
        finalCursor: lastCursor,
        fullRefetchTriggered: false,
        success: false,
      );
    }
    final result = await _cursorReplay.replay(
      transport: transport,
      lastCursor: lastCursor,
    );
    if (result.success) {
      await _localStore.setCursor(result.finalCursor);
    }
    await _drainQueue();
    return result;
  }

  /// Feeds one REST 401 observation into the revocation convergence
  /// (BR-T08 / P11: two consecutive 401s on signed requests → revoked).
  ///
  /// REST callers (file upload/download through RestSigner-signed requests)
  /// report HTTP 401 responses here; the session owns the streak counting.
  void recordRestUnauthorized() {
    if (_machine.state == ConnectionState.needsPairing) return;
    _restUnauthorizedStreak++;
    if (_restUnauthorizedStreak >= _restUnauthorizedThreshold) {
      _haltForRevocation(
        SessionRevocationSource.restUnauthorized,
        code: 'REVOKED',
      );
    }
  }

  /// Feeds one successful REST observation; resets the 401 streak so only
  /// *consecutive* failures trigger revocation.
  void recordRestSuccess() => _restUnauthorizedStreak = 0;

  // -- Connect loop ---------------------------------------------------------

  Future<void> _connectLoop() async {
    while (_running && !_halted) {
      if (_machine.state == ConnectionState.needsPairing) return;
      if (_sessionActive) return;

      final transport = _transportFactory();
      try {
        await transport.connect(_uri);
      } catch (e, st) {
        logPipelineError('session.connect', e, st);
        // Network-level failure (unreachable, TLS, timeout): retry later.
        await _closeQuietly(transport);
        if (!await _scheduleReconnect()) return;
        continue;
      }

      final result = await _runHandshake(transport);
      if (result == null) return; // key unavailable — halted inside

      if (result.success) {
        _onAuthenticated(transport);
        return; // established; reconnection is driven by disconnect events
      }

      await _closeQuietly(transport);

      if (result.fingerprintMismatch) {
        // Refuse to connect and never retry: the precise cause travels on
        // the event; the machine parks in needsPairing for UI routing. (The
        // kernel machine exposes no fingerprint-specific transition, so
        // onKicked is the needsPairing entry point — pairingReason is
        // informational only.)
        _halted = true;
        _machine.onKicked();
        _eventsController.add(
            SessionFingerprintMismatch(detail: result.failReason));
        return;
      }

      if (result.fatal) {
        // AUTH_FAIL REVOKED / BLOCKED (contract §5.2): route to pairing.
        _haltForRevocation(
          SessionRevocationSource.authFail,
          code: result.failCode,
          reason: result.failReason,
        );
        return;
      }

      // Non-fatal AUTH_FAIL (TS_SKEW, SIG_INVALID, …): retry with backoff.
      if (!await _scheduleReconnect()) return;
    }
  }

  /// Runs the AUTH handshake, converging [KeyUnavailableException] into the
  /// keyUnavailable event (US-T08 AC9). Returns null when halted that way.
  Future<AuthResult?> _runHandshake(Transport transport) async {
    try {
      return await _handshaker.handshake(
        transport: transport,
        keystore: _keystore,
        deviceId: deviceId,
        fingerprintStore: _fingerprintStore,
      );
    } on KeyUnavailableException catch (e) {
      await _closeQuietly(transport);
      _halted = true;
      _machine.onKeyCorruption();
      _eventsController.add(SessionKeyUnavailable(message: e.message));
      return null;
    }
  }

  /// Records one failed attempt, waits the backoff delay and reports whether
  /// the loop should keep going.
  ///
  /// The delay is computed from the failure count BEFORE the increment, so
  /// the first retry waits `nextDelay(0)` (base, 1s) and the slow tier kicks
  /// in once ten consecutive retries have failed (BR-T06).
  Future<bool> _scheduleReconnect() async {
    final delay = _backoff.nextDelay(_machine.reconnectAttempt);
    _machine.onReconnectAttemptFailed();
    _secondsToNextRetry = _ceilSeconds(delay);
    _emitStatus();
    await Future<void>.delayed(delay);
    return _running && !_halted && !_sessionActive;
  }

  /// Wires everything that lives for the lifetime of one authenticated
  /// connection: push use case, inbound fan-out, heartbeat, first drain.
  void _onAuthenticated(Transport transport) {
    _currentTransport = transport;
    _sessionActive = true;
    _restUnauthorizedStreak = 0;
    _secondsToNextRetry = null;
    _machine.onAuthOk(); // → online, resets the reconnect attempt counter
    _pushUseCase = PushClipUseCase(
      transport: transport,
      dedupGuard: _dedupGuard,
      advanceCursor: _onCursorAdvance,
    );
    _incomingSub?.cancel();
    _incomingSub = transport.incoming.listen(
      _onInbound,
      onDone: _onConnectionDead,
      onError: (Object _) => _onConnectionDead,
      cancelOnError: false,
    );
    _heartbeat.start(sendPing: transport.send, onTimeout: _onConnectionDead);
    unawaited(_drainQueue());
  }

  /// Fan-out for post-auth inbound traffic.
  void _onInbound(MessageEnvelope msg) {
    switch (msg.type) {
      case MessageType.pong:
        _heartbeat.onPong();
        break;
      case MessageType.kicked:
        _onKicked(msg);
        break;
      default:
        _incomingController.add(msg);
        break;
    }
  }

  void _onKicked(MessageEnvelope msg) {
    var reason = 'unknown';
    final payload = msg.payload;
    if (payload is KickedPayload) reason = payload.reason;
    // TODO(CS-3): contract §2.3 documents only `reason: "revoked"`; whether
    // the hub ever sends other enum values is pending cross-stack
    // verification. Every KICKED currently routes to re-pairing, with the
    // raw reason attached to the event.
    _halted = true;
    _machine.onKicked();
    _eventsController.add(SessionRevoked(
      source: SessionRevocationSource.kicked,
      reason: reason,
    ));
    unawaited(_teardownTransport());
  }

  /// Connection loss (stream done / error / heartbeat timeout): tear down,
  /// flag reconnecting and retry after the (reset) base delay.
  void _onConnectionDead() {
    if (!_running || _halted || !_sessionActive) return;
    unawaited(_teardownTransport());
    _machine.onConnectionLost(); // resets the attempt counter
    unawaited(_reconnectAfterLoss());
  }

  Future<void> _reconnectAfterLoss() async {
    final delay = _backoff.nextDelay(_machine.reconnectAttempt);
    _secondsToNextRetry = _ceilSeconds(delay);
    _emitStatus();
    await Future<void>.delayed(delay);
    if (!_running || _halted) return;
    await _connectLoop();
  }

  /// Revocation convergence shared by the AUTH_FAIL and REST-401 paths.
  void _haltForRevocation(
    SessionRevocationSource source, {
    String? code,
    String? reason,
  }) {
    _halted = true;
    unawaited(_teardownTransport());
    _machine.onRevoked();
    _eventsController
        .add(SessionRevoked(source: source, code: code, reason: reason));
  }

  /// Stops the heartbeat, detaches listeners and closes the transport.
  Future<void> _teardownTransport() async {
    _sessionActive = false;
    _heartbeat.stop();
    await _incomingSub?.cancel();
    _incomingSub = null;
    _pushUseCase = null;
    final transport = _currentTransport;
    _currentTransport = null;
    await _closeQuietly(transport);
  }

  Future<void> _closeQuietly(Transport? transport) async {
    try {
      await transport?.close();
    } catch (_) {
      // Teardown must never throw into the connect loop.
    }
  }

  /// Replays the offline backlog in ascending client_ts order (BR-T07).
  ///
  /// Kernel OfflineQueue semantics keep per-item failures queued for the
  /// next reconnect; drain() isolates them so one bad payload cannot block
  /// the rest.
  Future<void> _drainQueue() async {
    if (_offlineQueue.isEmpty) return;
    final useCase = _pushUseCase;
    if (useCase == null) return;
    await _offlineQueue.drain(push: useCase.push);
  }

  /// Persists the ACK server_ts as the new sync cursor (fire-and-forget).
  void _onCursorAdvance(int serverTs) {
    unawaited(_localStore.setCursor(serverTs));
  }

  // -- Status bridging ------------------------------------------------------

  ConnectionStatus _snapshot() => ConnectionStatus(
        state: _machine.state,
        reconnectAttempt: _machine.reconnectAttempt,
        secondsToNextRetry: _machine.state == ConnectionState.reconnecting
            ? _secondsToNextRetry
            : null,
      );

  void _emitStatus() {
    if (_statusController.isClosed) return;
    _statusController.add(_snapshot());
  }

  static int _ceilSeconds(Duration d) => (d.inMilliseconds + 999) ~/ 1000;
}
