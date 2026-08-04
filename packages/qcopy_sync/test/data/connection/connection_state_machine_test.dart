// T-08 RED: ConnectionStateMachine tests. Tech spec §3.9 / US-T11 / AC-T08-3.
//
// Seam under test: ConnectionStateMachine transition methods + observable
// state. The machine is a synchronous, pure state holder — no timers, no IO.
//
// AC-T08-3:
//   AUTH_OK -> online
//   WS disconnect / PING timeout -> reconnecting
//   backoff exhausted / user pause -> offline
//   KICKED / REVOKED / private-key corruption -> needsPairing (NOT offline)
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:test/test.dart';

void main() {
  group('ConnectionStateMachine', () {
    // ── Initial state ────────────────────────────────────────────────────

    test('initial state is offline before any connection', () {
      final sm = ConnectionStateMachine();
      expect(sm.state, ConnectionState.offline);
      expect(sm.reconnectAttempt, 0);
      expect(sm.pairingReason, isNull);
    });

    // ── AC-T08-3: AUTH_OK -> online ──────────────────────────────────────

    test('AC-T08-3: onAuthOk transitions to online and resets attempt', () {
      final sm = ConnectionStateMachine();
      // Simulate a prior reconnect cycle.
      sm.onConnectionLost();
      sm.onReconnectAttemptFailed();
      sm.onReconnectAttemptFailed();
      expect(sm.state, ConnectionState.reconnecting);
      expect(sm.reconnectAttempt, greaterThan(0));

      sm.onAuthOk();
      expect(sm.state, ConnectionState.online);
      expect(sm.reconnectAttempt, 0);
    });

    // ── AC-T08-3: WS disconnect / PING timeout -> reconnecting ───────────

    test('AC-T08-3: onConnectionLost from online -> reconnecting', () {
      final sm = ConnectionStateMachine();
      sm.onAuthOk();
      expect(sm.state, ConnectionState.online);

      sm.onConnectionLost();
      expect(sm.state, ConnectionState.reconnecting);
      expect(sm.reconnectAttempt, 0,
          reason: 'attempt counter resets when a fresh reconnect cycle starts');
    });

    test('AC-T08-3: onReconnectAttemptFailed increments attempt, stays reconnecting',
        () {
      final sm = ConnectionStateMachine(maxReconnectAttempts: 100);
      sm.onAuthOk();
      sm.onConnectionLost();

      sm.onReconnectAttemptFailed();
      expect(sm.state, ConnectionState.reconnecting);
      expect(sm.reconnectAttempt, 1);

      sm.onReconnectAttemptFailed();
      expect(sm.state, ConnectionState.reconnecting);
      expect(sm.reconnectAttempt, 2);
    });

    // ── AC-T08-3: backoff exhausted / user pause -> offline ──────────────

    test('AC-T08-3: backoff exhausted (max attempts reached) -> offline', () {
      final sm = ConnectionStateMachine(maxReconnectAttempts: 3);
      sm.onAuthOk();
      sm.onConnectionLost();

      sm.onReconnectAttemptFailed(); // attempt 1
      sm.onReconnectAttemptFailed(); // attempt 2
      expect(sm.state, ConnectionState.reconnecting);

      sm.onReconnectAttemptFailed(); // attempt 3 == max => offline
      expect(sm.state, ConnectionState.offline);
    });

    test('AC-T08-3: onUserPause transitions to offline', () {
      final sm = ConnectionStateMachine();
      sm.onAuthOk();
      sm.onConnectionLost();
      expect(sm.state, ConnectionState.reconnecting);

      sm.onUserPause();
      expect(sm.state, ConnectionState.offline);
    });

    test('onUserPause from online also yields offline', () {
      final sm = ConnectionStateMachine();
      sm.onAuthOk();
      sm.onUserPause();
      expect(sm.state, ConnectionState.offline);
    });

    // ── AC-T08-3: KICKED / REVOKED / key corruption -> needsPairing ──────

    test('AC-T08-3: onKicked -> needsPairing (NOT offline)', () {
      final sm = ConnectionStateMachine();
      sm.onAuthOk();
      sm.onKicked();
      expect(sm.state, ConnectionState.needsPairing);
      expect(sm.state, isNot(ConnectionState.offline));
      expect(sm.pairingReason, contains('kicked'));
    });

    test('AC-T08-3: onRevoked -> needsPairing (NOT offline)', () {
      final sm = ConnectionStateMachine();
      sm.onAuthOk();
      sm.onRevoked();
      expect(sm.state, ConnectionState.needsPairing);
      expect(sm.state, isNot(ConnectionState.offline));
      expect(sm.pairingReason, contains('revoked'));
    });

    test('AC-T08-3: onKeyCorruption -> needsPairing (NOT offline)', () {
      final sm = ConnectionStateMachine();
      sm.onAuthOk();
      sm.onKeyCorruption();
      expect(sm.state, ConnectionState.needsPairing);
      expect(sm.state, isNot(ConnectionState.offline));
      expect(sm.pairingReason, contains('key'));
    });

    test('needsPairing is terminal-ish: normal transitions do not leave it', () {
      final sm = ConnectionStateMachine();
      sm.onAuthOk();
      sm.onKicked();
      expect(sm.state, ConnectionState.needsPairing);

      // A stray reconnect attempt must not silently recover from pairing.
      sm.onConnectionLost();
      expect(sm.state, ConnectionState.needsPairing);
      sm.onReconnectAttemptFailed();
      expect(sm.state, ConnectionState.needsPairing);
    });

    // ── Resume from offline ──────────────────────────────────────────────

    test('resume from offline -> reconnecting', () {
      final sm = ConnectionStateMachine();
      sm.onAuthOk();
      sm.onUserPause();
      expect(sm.state, ConnectionState.offline);

      sm.resume();
      expect(sm.state, ConnectionState.reconnecting);
      expect(sm.reconnectAttempt, 0);
    });

    test('resume from needsPairing stays needsPairing (must re-pair)', () {
      final sm = ConnectionStateMachine();
      sm.onKicked();
      sm.resume();
      expect(sm.state, ConnectionState.needsPairing);
    });

    // ── State change stream ──────────────────────────────────────────────

    test('state stream emits every transition in order', () async {
      final sm = ConnectionStateMachine();
      final emitted = <ConnectionState>[];
      sm.stateStream.listen(emitted.add);

      sm.onAuthOk(); // offline -> online
      sm.onConnectionLost(); // online -> reconnecting
      sm.onKicked(); // reconnecting -> needsPairing

      // Allow the broadcast stream to drain.
      await Future<void>.delayed(Duration.zero);

      expect(emitted, [
        ConnectionState.online,
        ConnectionState.reconnecting,
        ConnectionState.needsPairing,
      ]);
    });

    // ── Default backoff never exhausts (BR-T06 keeps slow-retrying) ──────

    test('default machine keeps reconnecting (BR-T06 slow mode never gives up)',
        () {
      final sm = ConnectionStateMachine(); // maxReconnectAttempts null
      sm.onConnectionLost();
      for (var i = 0; i < 1000; i++) {
        sm.onReconnectAttemptFailed();
      }
      expect(sm.state, ConnectionState.reconnecting,
          reason: 'without an explicit cap, BR-T06 slow mode retries forever');
    });
  });
}
