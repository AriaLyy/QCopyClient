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

import 'package:qcopy_app/core/di/debug_log.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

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
  /// Capability probe for the offline-queue persistence wiring (T-F09):
  /// initializer lists cannot reference instance state, so the queue wiring
  /// calls this static directly; nothing needs to retain the probe result.
  static QueueSnapshotStore? _snapshotCapability(LocalStore store) =>
      store is QueueSnapshotStore ? store as QueueSnapshotStore : null;

  /// Creates a session bound to the hub at [host]:[port].
  ///
  /// Defaults follow the protocol contract: WSS-only endpoint `/ws`
  /// (contract §1.1 mandates TLS), BR-T06 backoff (1s base / 30s max /
  /// ±20% jitter / 60s slow after 10 consecutive failures) and §2.3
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
    ClipLedger? ledger,
    /// Favorites iteration (T-10): called once the offline CONTENT backlog
    /// has drained after AUTH — the outbox flush and reconciliation hang
    /// off it so the order is fixed: clips first, then deletes/favorites.
    void Function()? onBacklogDrained,
  })  : _transportFactory = transportFactory,
        _keystore = keystore,
        _fingerprintStore = fingerprintStore,
        _localStore = localStore,
        _heartbeat = heartbeat ?? Heartbeat(),
        _backoff = backoff ?? ReconnectBackoff(),
        _handshaker = handshaker ?? AuthHandshaker(),
        _cursorReplay = cursorReplay ?? CursorReplay(),
        _offlineQueue = offlineQueue ??
            // T-F09: when the LocalStore supports the snapshot capability
            // (SqfliteLocalStore does), the default queue persists its
            // backlog through it, so a killed process loses nothing queued
            // ([start] restores before any drain). Stores without the
            // capability keep the memory-only behaviour.
            OfflineQueue(
              loadSnapshot:
                  _snapshotCapability(localStore)?.getQueueSnapshot,
              saveSnapshot:
                  _snapshotCapability(localStore)?.setQueueSnapshot,
            ),
        _dedupGuard = dedupGuard ?? DedupGuard(),
        _ledger = ledger,
        _onBacklogDrained = onBacklogDrained {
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
  final ClipLedger? _ledger;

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

  /// Hub LAN-gateway port (mDNS TXT `port`, contract v1.2.1 §6 default 9443).
  final int port;

  /// LAN gateway endpoint (the hub's only sync transport — it has no `/ws`;
  /// AUTH runs inside [LanGatewayTransport.connect], 9443 default).
  Uri get _uri => Uri(scheme: 'qcopy-lan', host: host, port: port);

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

  /// Manual-retry kick ([retryNow] completes it to cut the current backoff
  /// sleep short). Null whenever no backoff sleep is pending; a kick arriving
  /// while the loop is dialing stays armed and skips the NEXT window — still
  /// "retry as soon as possible", just one dial later.
  Completer<void>? _retryKick;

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

  /// Favorites iteration (T-10): see the constructor doc.
  final void Function()? _onBacklogDrained;

  /// Replies of control requests (ACK + non-fatal ERROR) — the claim-by-ts
  /// channel for requestControl. Feed points: _onInbound.
  final StreamController<MessageEnvelope> _replies =
      StreamController<MessageEnvelope>.broadcast();

  /// Sends one control frame (PIN / DELETE / FAVORITES_QUERY) and returns
  /// the reply claiming it: the first ACK or non-fatal ERROR whose ts
  /// equals the request ts (protocol addendum §1 — the hub echoes the ts
  /// and never the msg_id). Null when offline, or when no claimable reply
  /// arrives within [timeout]. The record_id claim (rule 3) stays with
  /// the caller — see OutboxSync.
  Future<MessageEnvelope?> requestControl(
    MessageEnvelope envelope, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (!_sessionActive) return null;
    final claimed = Completer<MessageEnvelope?>();
    late final StreamSubscription<MessageEnvelope> sub;
    sub = _replies.stream.listen((msg) {
      if (msg.ts == envelope.ts && !claimed.isCompleted) {
        claimed.complete(msg);
      }
    });
    final currentTransport = _currentTransport;
    if (currentTransport == null) {
      await sub.cancel();
      return null;
    }
    currentTransport.send(envelope);
    final timer = Timer(timeout, () {
      if (!claimed.isCompleted) claimed.complete(null);
    });
    try {
      return await claimed.future;
    } finally {
      timer.cancel();
      await sub.cancel();
    }
  }

  /// Payloads parked in the offline queue awaiting the next drain.
  int get pendingQueueLength => _offlineQueue.length;

  /// Starts the connect loop. No-op when already running or when the machine
  /// is parked in needsPairing (the device must re-pair first).
  Future<void> start() async {
    if (_running) {
      logPipeline('session.start', 'already running — ignored');
      return;
    }
    if (_machine.state == ConnectionState.needsPairing) {
      logPipeline('session.start',
          'machine parked in needsPairing — connect loop refused');
      return;
    }
    logPipeline('session.start', 'starting connect loop (device=$deviceId)');
    _running = true;
    _halted = false;
    _machine.resume();
    // T-F09: rehydrate the persisted backlog, THEN dial — the first drain
    // (right after AUTH_OK) therefore always sees the restored backlog.
    // Fire-and-forget keeps start() synchronous so the status seed still
    // captures the resumed state.
    unawaited(_restoreThenLoop());
  }

  /// Restore-before-connect chain ([start] body, asynchronous part).
  Future<void> _restoreThenLoop() async {
    await _restoreQueueSnapshot();
    if (!_running || _halted || _sessionActive) return;
    await _connectLoop();
  }

  /// Stops the session and releases the transport (user pause → offline).
  Future<void> stop() async {
    _running = false;
    await _teardownTransport();
    _machine.onUserPause();
    _secondsToNextRetry = null;
    _emitStatus();
  }

  /// Manual reconnect trigger (settings status card / detail drawer).
  ///
  /// Returns whether the request was accepted:
  ///   * needsPairing / halted → false: a revoked or fingerprint-mismatched
  ///     device must re-pair; retrying cannot help.
  ///   * online → false: nothing to retry, the live channel stays untouched.
  ///   * loop parked (never started — e.g. the LNP gate withheld LAN access —
  ///     or user-paused) → true; [start] runs the full restore-then-dial chain.
  ///   * loop sleeping in a backoff window → true: the sleep is cut short and
  ///     the attempt counter resets, so the next failure schedules the base
  ///     window again (BR-T06 restarts, not resumes).
  bool retryNow() {
    if (_halted || _machine.state == ConnectionState.needsPairing) {
      logPipeline('session.retry', 'refused — needsPairing/halted');
      return false;
    }
    if (_machine.state == ConnectionState.online && _sessionActive) {
      logPipeline('session.retry', 'refused — already online');
      return false;
    }
    if (!_running) {
      logPipeline('session.retry', 'loop parked — full start');
      unawaited(start());
      return true;
    }
    logPipeline('session.retry', 'cutting the backoff wait short');
    _secondsToNextRetry = null;
    // resume() resets the attempt counter; offline → reconnecting emits
    // through the machine listener, and when the state is already
    // reconnecting the transition is a no-op — re-emit so the countdown
    // clears in both cases.
    _machine.resume();
    _emitStatus();
    final kick = _retryKick;
    if (kick != null && !kick.isCompleted) kick.complete();
    return true;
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
      logPipeline('session.push',
          'offline — parked (queue=${_offlineQueue.length})');
      throw const PushClipException(code: _offlineCode);
    }
    try {
      return await useCase.push(payload);
    } on PushClipException catch (e) {
      if (e.code == _streamClosedCode) {
        _offlineQueue.enqueue(payload);
        logPipeline('session.push',
            'stream closed mid-send — parked (queue=${_offlineQueue.length})');
      } else {
        logPipelineError('session.push', e);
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
      logPipeline('session.resync',
          'offline — SYNC not sent (lastCursor=$lastCursor)');
      return CursorReplayResult(
        records: const [],
        finalCursor: lastCursor,
        fullRefetchTriggered: false,
        success: false,
      );
    }
    logPipeline('session.resync', 'SYNC from lastCursor=$lastCursor');
    final result = await _cursorReplay.replay(
      transport: transport,
      lastCursor: lastCursor,
    );
    logPipeline('session.resync',
        'replay success=${result.success} records=${result.records.length} finalCursor=${result.finalCursor} fullRefetch=${result.fullRefetchTriggered}');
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
    logPipeline('session.rest',
        'HTTP 401 observed streak=$_restUnauthorizedStreak/$_restUnauthorizedThreshold');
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
      logPipeline('session.connect', 'dialing $_uri (device=$deviceId)');
      try {
        await transport.connect(_uri);
      } on LanAuthFailedException catch (e, st) {
        // The LAN gateway transport performs AUTH inside connect(): the hub's
        // verdict (REVOKED / fingerprint mismatch / TS_SKEW…) arrives typed.
        // Route it exactly like a handshake failure above the transport.
        logPipelineError('session.auth', e, st);
        if (!await _handleAuthFailure(e.result, transport)) return;
        continue;
      } catch (e, st) {
        logPipelineError('session.connect', e, st);
        // Network-level failure (unreachable, timeout): retry later.
        await _closeQuietly(transport);
        if (!await _scheduleReconnect()) return;
        continue;
      }
      logPipeline('session.connect', 'socket up');

      if (transport is! LanGatewayTransport) {
        // Contract v1.2.1 §3.1 transports run AUTH ABOVE the stream; the LAN
        // gateway transport already authenticated inside connect().
        final result = await _runHandshake(transport);
        if (result == null) return; // key unavailable — halted inside

        if (!result.success) {
          if (!await _handleAuthFailure(result, transport)) return;
        } else {
          _onAuthenticated(transport);
          return; // established; reconnection is driven by disconnect events
        }
      } else {
        _onAuthenticated(transport);
        return; // established; reconnection is driven by disconnect events
      }
    }
  }

  /// Routes one failed AUTH to its terminal or retry outcome.
  ///
  /// Returns true when the loop may retry (non-fatal rejection); false when
  /// it halted (fingerprint mismatch / revocation).
  Future<bool> _handleAuthFailure(
      AuthResult result, Transport transport) async {
    await _closeQuietly(transport);
    logPipeline('session.auth',
        'handshake failed success=false fatal=${result.fatal} fpMismatch=${result.fingerprintMismatch} code=${result.failCode} reason=${result.failReason}');

    if (result.fingerprintMismatch) {
      // Refuse to connect and never retry: the precise cause travels on
      // the event; the machine parks in needsPairing for UI routing. (The
      // kernel machine exposes no fingerprint-specific transition, so
      // onKicked is the needsPairing entry point — pairingReason is
      // informational only.)
      _halted = true;
      logPipeline('session.auth',
          'fingerprint mismatch — halting permanently, re-pairing required');
      _machine.onKicked();
      _eventsController.add(
          SessionFingerprintMismatch(detail: result.failReason));
      return false;
    }

    if (result.fatal) {
      // AUTH_FAIL REVOKED / BLOCKED: the LAN gateway never sends KICKED —
      // revocation only surfaces here, at the next AUTH.
      logPipeline(
          'session.auth', 'fatal AUTH_FAIL code=${result.failCode} — halting');
      _haltForRevocation(
        SessionRevocationSource.authFail,
        code: result.failCode,
        reason: result.failReason,
      );
      return false;
    }

    // Non-fatal AUTH_FAIL (TS_SKEW, SIG_INVALID, …): retry with backoff.
    return _scheduleReconnect();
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
    } on KeyUnavailableException catch (e, st) {
      logPipelineError('session.key', e, st);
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
    logPipeline('session.reconnect',
        'attempt=${_machine.reconnectAttempt} retryIn=${delay.inMilliseconds}ms');
    _machine.onReconnectAttemptFailed();
    _secondsToNextRetry = _ceilSeconds(delay);
    _emitStatus();
    await _backoffSleep(delay);
    return _running && !_halted && !_sessionActive;
  }

  /// Wires everything that lives for the lifetime of one authenticated
  /// connection: push use case, inbound fan-out, heartbeat, first drain.
  void _onAuthenticated(Transport transport) {
    logPipeline('session.auth', 'AUTH_OK — online (device=$deviceId)');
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
    unawaited(
      _drainQueue().then((_) => _onBacklogDrained?.call()),
    );
  }

  /// Fan-out for post-auth inbound traffic.
  void _onInbound(MessageEnvelope msg) {
    switch (msg.type) {
      case MessageType.ack:
        // The LAN gateway does NOT echo msg_id (hub mints fresh UUIDs,
        // messages.rs:30), so this ACK cannot be correlated to one specific
        // push — but it is the hub's verdict on the last business frame.
        // Before this log an accepted/rejected record was fully invisible.
        final p = msg.payload;
        final ack = p is AckPayload ? p : null;
        if (!_replies.isClosed) _replies.add(msg);
        logPipeline('session.ack',
            'accepted=${ack?.accepted ?? '?'} code=${ack?.code ?? '-'} '
            'storageKey=${ack?.storageKey ?? '-'} serverTs=${ack?.serverTs ?? '-'}');
        break;
      case MessageType.pong:
        _heartbeat.onPong();
        break;
      case MessageType.kicked:
        _onKicked(msg);
        break;
      case MessageType.error:
        // Contract §5.1: ERROR{fatal:true} (MSG_TOO_LARGE, PROTO_MISMATCH,
        // BLOCKED) means the channel itself is unusable — tear down and
        // treat exactly like a dead connection (reconnect loop takes over).
        // ERROR{fatal:false} (the only kind the LAN gateway sends today:
        // SCHEMA_INVALID / INTERNAL on a rejected request) is logged and
        // the session stays online; the frame still fans out below so the
        // receive pipeline can correlate it via msg_id.
        if (_isFatalError(msg)) {
          logPipeline('session.error',
              'ERROR code=${_errorCode(msg)} fatal — treating the connection '
              'as dead');
          _onConnectionDead();
          return;
        }
        logPipeline('session.error',
            'ERROR code=${_errorCode(msg)} non-fatal — session stays online');
        if (!_replies.isClosed) _replies.add(msg);
        _incomingController.add(msg);
        break;
      // BROADCAST_PIN / BROADCAST_DELETE are contract §2.3 S→C frames with
      // NO dedicated client handling here — deliberately. The hub's LAN
      // gateway is the only real transport and it never emits them: its
      // bridge relays client PING/PUSH_CLIP/SYNC/PIN/DELETE to the core and
      // fans BROADCAST_CLIP back out, nothing else (gateway bridge.rs:151-162;
      // hub service/src/sync.rs:136-140). If a future hub starts sending
      // them, add explicit pin/delete-echo handling in a change that also
      // proves the hub behaviour — do not "fix" this switch blindly.
      default:
        _incomingController.add(msg);
        break;
    }
  }

  /// Whether [msg] carries a fatal ERROR payload (contract §5.1). A
  /// malformed payload is treated as non-fatal — an unparseable complaint
  /// is not proof the channel is dead.
  bool _isFatalError(MessageEnvelope msg) {
    final payload = msg.payload;
    return payload is ErrorPayload && payload.fatal;
  }

  /// Best-effort ERROR code for the log line ('?' when unparseable).
  static String _errorCode(MessageEnvelope msg) {
    final payload = msg.payload;
    return payload is ErrorPayload ? payload.code : '?';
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
    logPipeline('session.kicked', 'KICKED reason=$reason — halting, re-pairing required');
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
    logPipeline('session.conn', 'connection lost — tearing down, will retry');
    unawaited(_teardownTransport());
    _machine.onConnectionLost(); // resets the attempt counter
    unawaited(_reconnectAfterLoss());
  }

  Future<void> _reconnectAfterLoss() async {
    final delay = _backoff.nextDelay(_machine.reconnectAttempt);
    logPipeline('session.reconnect',
        'post-loss retryIn=${delay.inMilliseconds}ms attempt=${_machine.reconnectAttempt}');
    _secondsToNextRetry = _ceilSeconds(delay);
    _emitStatus();
    await _backoffSleep(delay);
    if (!_running || _halted) return;
    await _connectLoop();
  }

  /// One backoff window, cut short when [retryNow] fires the kick.
  Future<void> _backoffSleep(Duration delay) async {
    final kick = _retryKick = Completer<void>();
    await Future.any<void>([Future<void>.delayed(delay), kick.future]);
    if (identical(_retryKick, kick)) _retryKick = null;
  }

  /// Revocation convergence shared by the AUTH_FAIL and REST-401 paths.
  void _haltForRevocation(
    SessionRevocationSource source, {
    String? code,
    String? reason,
  }) {
    logPipeline('session.revoked',
        'halting source=${source.name} code=$code reason=${reason ?? '-'}');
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
    } catch (e) {
      // Teardown must never throw into the connect loop, but it must not be
      // invisible either — a stuck socket looks exactly like a dead hub.
      logPipelineError('session.teardown', e);
    }
  }

  /// Replays the offline backlog in ascending client_ts order (BR-T07).
  ///
  /// Kernel OfflineQueue semantics keep per-item failures queued for the
  /// next reconnect; drain() isolates them so one bad payload cannot block
  /// the rest. Every accepted/duplicate drain also lands in [_ledger]
  /// (2026-12 冷启动分享发送记录缺口: BR-M04 keeps the hub from echoing own
  /// pushes back, and ClipSendService deliberately does not record while
  /// queuedOffline to preserve phantom-mark immunity).
  Future<void> _drainQueue() async {
    if (_offlineQueue.isEmpty) return;
    final useCase = _pushUseCase;
    if (useCase == null) return;
    logPipeline('session.queue', 'draining ${_offlineQueue.length} parked item(s)');
    await _offlineQueue.drain(
      push: (payload) async {
        final result = await useCase.push(payload);
        await _recordDrained(payload, result.serverTs);
        return result;
      },
    );
    logPipeline('session.queue', 'drain done, ${_offlineQueue.length} still pending');
  }

  /// Mirrors an accepted/duplicate drained clip into the local ledger.
  ///
  /// Never throws: once the hub accepted the push, a local ledger failure must
  /// not make [OfflineQueue.drain] treat the push as failed and re-queue it.
  Future<void> _recordDrained(PushClipPayload payload, int? serverTs) async {
    final ledger = _ledger;
    final hash = payload.dedupHash;
    if (ledger == null || hash == null || hash.isEmpty) return;
    try {
      await ledger.record(RecentItem(
        dedupHash: hash,
        type: switch (payload.type) {
          ClipType.text => ClipItemType.text,
          ClipType.image => ClipItemType.image,
          ClipType.fileSmall => ClipItemType.fileSmall,
          ClipType.fileLarge => ClipItemType.fileLarge,
        },
        payload: FileMetadata.encodeClipPayload(payload.type, payload.body),
        serverTs: serverTs ?? payload.clientTs,
        clientTs: payload.clientTs,
        sourceDevice: payload.sourceDevice,
        sourceApp: payload.sourceApp,
      ));
    } on Object catch (e, st) {
      logPipelineError('session.queue.ledger', e, st);
    }
  }

  /// T-F09: loads the persisted backlog into the queue before the connect
  /// loop can drain it. Fail-open — a missing, unreadable or corrupt
  /// snapshot means nothing to add, never a failed startup.
  Future<void> _restoreQueueSnapshot() async {
    try {
      await _offlineQueue.restore();
    } catch (e, st) {
      logPipelineError('session.queue', e, st);
      return;
    }
    if (_offlineQueue.isNotEmpty) {
      logPipeline('session.queue',
          'restored ${_offlineQueue.length} queued send(s) from the local store');
    }
  }

  /// Persists the ACK server_ts as the new sync cursor (fire-and-forget).
  void _onCursorAdvance(int serverTs) {
    unawaited(_persistCursor(serverTs));
  }

  Future<void> _persistCursor(int serverTs) async {
    try {
      await _localStore.setCursor(serverTs);
    } on Object catch (e, st) {
      logPipelineError('session.cursor', e, st);
    }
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
