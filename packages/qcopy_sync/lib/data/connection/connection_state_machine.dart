// T-08 / T-F08: Connection state machine.
//
// Drives the connection lifecycle as a synchronous, pure state holder. Tech
// spec §3.9 / US-T11 / AC-T08-3. The machine owns NO timers and NO IO — the
// connection orchestrator (a higher layer) feeds it events and wires
// ReconnectBackoff/Heartbeat timing.
//
// States:
//   offline       — down, not trying (backoff exhausted or user-paused)
//   reconnecting  — a reconnect cycle is in progress (backoff between tries)
//   online        — connected and authenticated (post AUTH_OK)
//   needsPairing  — KICKED / REVOKED / private-key corruption. Distinct from
//                   offline: the UI routes to the pairing guide, and normal
//                   transition events are ignored until the device re-pairs.
//
// "Backoff exhausted" is policy-driven: the default machine never gives up
// (BR-T06 slow mode retries forever); pass [maxReconnectAttempts] to cap the
// reconnect cycle, after which the machine settles on [offline].
//
// This file is pure Dart (zero host-framework dependency).
library;

import 'dart:async';

/// Connection lifecycle states. Tech spec §3.9 / T-08.
enum ConnectionState {
  /// Not connected and not attempting (backoff exhausted or user-paused).
  offline,

  /// A reconnect cycle is in progress.
  reconnecting,

  /// Connected and authenticated (AUTH_OK received).
  online,

  /// KICKED / REVOKED / private-key corruption — route to the pairing guide.
  /// Distinct from [offline] per US-T11 (independent flow).
  needsPairing,
}

/// Synchronous connection state machine. Tech spec §3.9 / T-08.
class ConnectionStateMachine {
  /// Creates a machine.
  ///
  /// [maxReconnectAttempts], when set, caps the reconnect cycle: once the
  /// attempt counter reaches it the machine transitions [reconnecting] →
  /// [offline]. When null (default) the machine retries forever — BR-T06 slow
  /// mode keeps the connection trying until the user pauses or re-pairs.
  ConnectionStateMachine({int? maxReconnectAttempts})
      : _maxReconnectAttempts = maxReconnectAttempts;

  final int? _maxReconnectAttempts;

  ConnectionState _state = ConnectionState.offline;
  int _attempt = 0;
  String? _pairingReason;

  final StreamController<ConnectionState> _controller =
      StreamController<ConnectionState>.broadcast();

  /// Current lifecycle state.
  ConnectionState get state => _state;

  /// Zero-based consecutive reconnect failures since the last reset.
  int get reconnectAttempt => _attempt;

  /// Human-readable reason when [state] == [needsPairing], else null.
  String? get pairingReason => _pairingReason;

  /// Emits every distinct state transition (for Riverpod/reactive wiring).
  Stream<ConnectionState> get stateStream => _controller.stream;

  /// Records AUTH_OK — transitions to [online] and resets the attempt counter.
  void onAuthOk() {
    if (_state == ConnectionState.needsPairing) return;
    _attempt = 0;
    _transition(ConnectionState.online);
  }

  /// Records a connection loss (WS drop or PING timeout) — starts a fresh
  /// reconnect cycle ([reconnecting], attempt reset).
  void onConnectionLost() {
    if (_state == ConnectionState.needsPairing) return;
    _attempt = 0;
    _transition(ConnectionState.reconnecting);
  }

  /// Records a failed reconnect attempt — increments the attempt counter and
  /// either stays [reconnecting] or, when the configured cap is reached,
  /// settles on [offline].
  void onReconnectAttemptFailed() {
    if (_state == ConnectionState.needsPairing) return;
    _attempt++;
    if (_maxReconnectAttempts != null &&
        _attempt >= _maxReconnectAttempts) {
      _transition(ConnectionState.offline);
    } else {
      _transition(ConnectionState.reconnecting);
    }
  }

  /// Records a user-initiated pause — transitions to [offline].
  void onUserPause() {
    if (_state == ConnectionState.needsPairing) return;
    _transition(ConnectionState.offline);
  }

  /// Records a server KICKED{reason:"revoked"} (contract §2.3) — the device
  /// was revoked; route to pairing. Not [offline].
  void onKicked() {
    _pairingReason = 'kicked: device revoked by server';
    _transition(ConnectionState.needsPairing);
  }

  /// Records an AUTH_FAIL{code:REVOKED} (contract §5.2) — route to pairing.
  void onRevoked() {
    _pairingReason = 'revoked: AUTH_FAIL REVOKED';
    _transition(ConnectionState.needsPairing);
  }

  /// Records private-key corruption / unavailability (BR-T05 / US-T08) — the
  /// device cannot sign; route to pairing. Not [offline].
  void onKeyCorruption() {
    _pairingReason = 'key corruption: private key unavailable';
    _transition(ConnectionState.needsPairing);
  }

  /// Resumes from [offline] — starts a fresh reconnect cycle. A no-op from
  /// [needsPairing] (the device must re-pair first).
  void resume() {
    if (_state == ConnectionState.needsPairing) return;
    _attempt = 0;
    _transition(ConnectionState.reconnecting);
  }

  /// Emits [next] on the stream only when it differs from the current state.
  void _transition(ConnectionState next) {
    if (_state == next) return;
    _state = next;
    _controller.add(next);
  }
}
