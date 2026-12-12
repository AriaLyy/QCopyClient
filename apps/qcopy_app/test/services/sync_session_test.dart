// T-28 / M3: MobileSyncSession orchestration tests.
//
// Seams under test (public interface only, tech spec §3):
//   * MobileSyncSession.start/stop/status/incoming/push/resync/events
//   * SessionEvent convergence (revoked / fingerprintMismatch / keyUnavailable)
//
// All kernel collaborators are exercised for real (AuthHandshaker,
// ConnectionStateMachine, ReconnectBackoff, Heartbeat, OfflineQueue,
// CursorReplay, PushClipUseCase); only the wire is faked — FakeSyncTransport
// plays the hub side of the protocol so every test runs on the host VM.
//
// Backoff windows are derived independently from the spec (BR-T06):
// delay_r ∈ (0.8·c_r, min(1.2·c_r, 30s)] with c_r = min(1s·2^(r-1), 30s),
// slow tier 60s after 10 consecutive failures. The expectations never call
// the kernel backoff code to compute expected values (no tautology).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

const _deviceId = 'device-1';
const _host = '192.168.1.10';
const _port = 8443;
const _serverChallengeHex =
    '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
const _signature = 'c2lnLWJhc2U2NC1zaWduYXR1cmU='; // arbitrary fixture
const _certA = 'CERT-A';
const _certB = 'CERT-B';

int _msgSeq = 0;

/// Builds a hub-side envelope. A reply passes the request's [ts]: the hub
/// echoes it (protocol addendum §1) and the kernel's push use case claims its
/// reply by it.
MessageEnvelope _env(
  MessageType type,
  MessagePayload payload, {
  int? ts,
}) {
  return MessageEnvelope(
    proto: 'v1',
    type: type,
    msgId: 'msg-${_msgSeq++}',
    ts: ts ?? DateTime.now().millisecondsSinceEpoch,
    payload: payload,
  );
}

PushClipPayload _textPush({required int clientTs, String text = 'hello'}) {
  return PushClipPayload(
    type: ClipType.text,
    body: ClipBody(text: text),
    sourceDevice: _deviceId,
    sourceApp: 'com.example.qcopy',
    clientTs: clientTs,
  );
}

/// Pumps the event loop a few microtask rounds so multi-await handshakes and
/// drains settle without real time passing.
Future<void> _pump([int rounds = 30]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Waits until [condition] holds, then asserts it. Pumps small real delays so
/// short injected timers (e.g. a 1ms test backoff) can fire too. The generous
/// budget keeps the wait robust when suites run under a loaded runner.
Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 750 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(condition(), isTrue, reason: 'condition never became true');


}


// ---------------------------------------------------------------------------
// Fakes (hub side of the wire + kernel persistence seams)
// ---------------------------------------------------------------------------

typedef HubTransportCallback = void Function(
    FakeSyncTransport transport, MessageEnvelope msg);

/// Scripted hub behaviour shared by every transport the factory produces.
class FakeHubBehavior {
  /// When true, `connect` fails like an unreachable network.
  bool connectThrows = false;

  /// Certificate presented in AUTH_CHALLENGE (drives the fingerprint check).
  String serverCertPem = _certA;

  /// Extra AUTH_FAIL to send after AUTH_PROOF instead of AUTH_OK.
  /// Null → AUTH_OK.
  AuthFailPayload? authFail;

  /// Whether PING is answered with PONG (heartbeat keep-alive).
  bool answerPings = false;

  /// Records every transport created by the session's factory.
  final List<FakeSyncTransport> created = [];

  HubTransportCallback? onAuth;
  HubTransportCallback? onAuthProof;
  HubTransportCallback? onPushClip;
  HubTransportCallback? onSync;
  HubTransportCallback? onPing;

  /// Wires the protocol-contract happy path (§3.1 AUTH + §2.5 ACK).
  void standard() {
    onAuth = (t, _) => t.emit(_env(
          MessageType.authChallenge,
          AuthChallengePayload(
            serverChallenge: _serverChallengeHex,
            serverCertPem: serverCertPem,
            ts: DateTime.now().millisecondsSinceEpoch,
            nonce: 'nonce-1',
          ),
        ));
    onAuthProof = (t, _) => t.emit(authFail == null
        ? _env(MessageType.authOk,
            AuthOkPayload(deviceId: _deviceId, serverTs: 1700000000000))
        : _env(MessageType.authFail, authFail!));
    onPushClip = (t, msg) {
      t.emit(_env(
        MessageType.ack,
        const AckPayload(
          serverTs: 1700000000123,
          accepted: true,
          storageKey: 'abc123',
        ),
        ts: msg.ts,
      ));
    };
    onSync = (t, _) => t.emit(_env(
          MessageType.syncBatch,
          SyncBatchPayload(
            records: const [
              {'record_id': 'r1', 'type': 'text'},
            ],
            hasMore: false,
            nextCursor: 5000,
          ),
        ));
    onPing = (t, _) {
      if (answerPings) t.emit(_env(MessageType.pong, const PingPongPayload()));
    };
  }

  FakeSyncTransport spawn() {
    final t = FakeSyncTransport(this);
    created.add(t);
    return t;
  }
}

/// Fake [Transport] playing the hub: records what the session sends and lets
/// the scripted behaviour answer on the shared incoming stream.
class FakeSyncTransport implements Transport {
  FakeSyncTransport(this._behavior);

  final FakeHubBehavior _behavior;

  final StreamController<MessageEnvelope> _incoming =
      StreamController<MessageEnvelope>.broadcast();

  final List<MessageEnvelope> sent = [];
  int connectCalls = 0;
  Uri? lastUri;

  @override
  TransportStatus status = TransportStatus.idle;

  /// Delivers a hub-side message asynchronously, like a real network frame.
  ///
  /// Synchronous delivery would drop the event: kernel consumers use
  /// StreamIterator, which subscribes only on the first moveNext() — a
  /// same-tick add() happens while there is still no listener.
  void emit(MessageEnvelope msg) => scheduleMicrotask(() {
        if (!_incoming.isClosed) _incoming.add(msg);
      });

  /// Simulates a network drop: incoming stream completes without more data.
  Future<void> dropStream() => _incoming.close();

  List<MessageEnvelope> sentOfType(MessageType type) =>
      sent.where((m) => m.type == type).toList();

  @override
  Future<void> connect(Uri uri) async {
    lastUri = uri;
    connectCalls++;
    if (_behavior.connectThrows) {
      throw const SocketException('hub unreachable');
    }
    status = TransportStatus.connected;
  }

  @override
  Stream<MessageEnvelope> get incoming => _incoming.stream;

  @override
  void send(MessageEnvelope msg) {
    sent.add(msg);
    switch (msg.type) {
      case MessageType.auth:
        _behavior.onAuth?.call(this, msg);
      case MessageType.authProof:
        _behavior.onAuthProof?.call(this, msg);
      case MessageType.pushClip:
        _behavior.onPushClip?.call(this, msg);
      case MessageType.sync:
        _behavior.onSync?.call(this, msg);
      case MessageType.ping:
        _behavior.onPing?.call(this, msg);
      default:
        break;
    }
  }

  @override
  Future<void> close() async {
    status = TransportStatus.closed;
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
  }
}

/// Fake keystore returning a fixed signature and capturing the signed bytes.
class FakeDeviceKeyStore implements KeyStoreInterface {
  FakeDeviceKeyStore({this.throwOnSign = false});

  final bool throwOnSign;
  List<int>? capturedChallenge;

  @override
  Future<String> sign(List<int> challenge) async {
    if (throwOnSign) {
      throw KeyUnavailableException('private key missing (reinstall)');
    }
    capturedChallenge = List<int>.from(challenge);
    return _signature;
  }

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

class FakeFingerprintStore implements FingerprintStore {
  FakeFingerprintStore(this.fingerprint);

  String? fingerprint;

  @override
  Future<String?> getFingerprint() async => fingerprint;

  @override
  Future<void> setFingerprint(String value) async => fingerprint = value;

  @override
  Future<void> close() async {}
}

class FakeLocalStore implements LocalStore {
  int? cursor;
  final List<int> setCursorCalls = [];
  final List<RecentItem> upserts = [];
  Object? setCursorError;

  @override
  Future<int?> getCursor() async => cursor;

  @override
  Future<void> setCursor(int serverTs) async {
    if (setCursorError != null) throw setCursorError!;
    cursor = serverTs;
    setCursorCalls.add(serverTs);
  }

  @override
  Future<List<RecentItem>> getRecent(int limit) async => [];

  @override
  Future<void> upsert(RecentItem record) async => upserts.add(record);

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<void> close() async {}
}

/// Builds a session wired to a scripted hub; returns the session plus the
/// behavior so tests can flip hub responses mid-flight.
(FakeHubBehavior, MobileSyncSession) _session({
  FakeHubBehavior? behavior,
  FakeDeviceKeyStore? keystore,
  FakeFingerprintStore? fingerprintStore,
  FakeLocalStore? localStore,
  Heartbeat? heartbeat,
  ReconnectBackoff? backoff,
  ClipLedger? ledger,
  void Function()? onBacklogDrained,
}) {
  final hub = behavior ?? (FakeHubBehavior()..standard());
  final session = MobileSyncSession(
    transportFactory: hub.spawn,
    keystore: keystore ?? FakeDeviceKeyStore(),
    fingerprintStore: fingerprintStore ?? FakeFingerprintStore(null),
    localStore: localStore ?? FakeLocalStore(),
    deviceId: _deviceId,
    host: _host,
    port: _port,
    heartbeat: heartbeat,
    backoff: backoff,
    ledger: ledger,
    onBacklogDrained: onBacklogDrained,
  );
  return (hub, session);
}

/// Near-zero backoff for real-async tests that exercise reconnect flows
/// without fake time (timing itself is covered by the fakeAsync groups).
ReconnectBackoff _instantBackoff() => ReconnectBackoff(
      baseDelay: const Duration(milliseconds: 1),
      maxDelay: const Duration(milliseconds: 5),
      slowModeDelay: const Duration(milliseconds: 5),
      jitter: 0,
    );

// ---------------------------------------------------------------------------
// AC-T28-1: WS AUTH with ed25519-signed challenge establishes the channel
// ---------------------------------------------------------------------------

void main() {
  group('AC-T28-1 AUTH handshake and channel', () {
    test(
        'should complete connect→challenge→sign→AUTH_OK and deliver a push '
        'when the hub accepts', () async {
      final keys = FakeDeviceKeyStore();
      final (hub, session) = _session(keystore: keys);
      final statuses = <ConnectionStatus>[];
      final statusSub = session.status.listen(statuses.add);
      await session.start();
      await _until(() => hub.created.single.sent.length >= 2);
      await _pump();

      final wire = hub.created.single;
      // connect targeted the LAN gateway (the hub's only sync transport —
      // it has no /ws; AUTH happens inside the LAN transport's connect).
      expect(wire.lastUri, Uri(scheme: 'qcopy-lan', host: _host, port: _port));
      expect(session.isOnline, isTrue);
      expect(statuses.last.state, ConnectionState.online);

      // Step 1: AUTH carries device_id and a fresh 32-byte hex challenge.
      final auth = wire.sentOfType(MessageType.auth).single;
      final authPayload = auth.payload as AuthPayload;
      expect(authPayload.deviceId, _deviceId);
      expect(authPayload.clientChallenge, matches(RegExp(r'^[0-9a-f]{64}$')));

      // Step 3: AUTH_PROOF signature = keystore sign over the challenge bytes.
      final proof = wire.sentOfType(MessageType.authProof).single;
      final proofPayload = proof.payload as AuthProofPayload;
      expect(proofPayload.signature, _signature);
      expect(keys.capturedChallenge, utf8.encode(_serverChallengeHex));

      // Channel usable: PUSH_CLIP → ACK → accepted result.
      final payload = _textPush(clientTs: 42);
      final result = await session.push(payload);
      expect(result.accepted, isTrue);
      expect(result.serverTs, 1700000000123);
      final pushed = wire.sentOfType(MessageType.pushClip).single;
      expect(pushed.payload, same(payload));
      expect(session.pendingQueueLength, 0);

      await statusSub.cancel();
      await session.stop();
    });

    test('should relay post-auth inbound envelopes except PONG and KICKED',
        () async {
      final (hub, session) = _session();
      final received = <MessageEnvelope>[];
      final sub = session.incoming.listen(received.add);
      await session.start();
      await _until(() => session.isOnline);
      await _pump();

      final wire = hub.created.single;
      wire.emit(_env(
        MessageType.broadcastClip,
        BroadcastClipPayload(
          type: ClipType.text,
          body: const ClipBody(text: 'from hub'),
          sourceDevice: 'device-2',
          sourceApp: 'com.other',
          clientTs: 7,
          serverTs: 8,
          recordId: 'r1',
        ),
      ));
      wire.emit(_env(MessageType.pong, const PingPongPayload()));
      wire.emit(_env(MessageType.kicked, const KickedPayload(reason: 'x')));
      await _pump();

      expect(received.map((m) => m.type),
          contains(MessageType.broadcastClip));
      expect(received.map((m) => m.type), isNot(contains(MessageType.pong)));
      expect(
          received.map((m) => m.type), isNot(contains(MessageType.kicked)));
      await sub.cancel();
      await session.stop();
    });
  });

  // -------------------------------------------------------------------------
  // AC-T28-2: three states + backoff base 1s / max 30s / jitter 20% / slow 60s
  // -------------------------------------------------------------------------

  group('AC-T28-2 reconnect backoff', () {
    // Spec-derived retry centers: c_r = min(1s·2^(r-1), 30s); slow 60s
    // after 10 consecutive failures (BR-T06). Independent of kernel code.
    final centers = <int>[
      for (var r = 1; r <= 11; r++) r <= 10 ? min(1000 << (r - 1), 30000) : 60000,
    ];
    // delay_r ∈ [round(0.8·c), min(round(1.2·c), 30s)] (clamped jitter); the
    // slow tier is not clamped. ±2ms absorbs round().
    final lowerBounds = <int>[
      for (final c in centers) c * 4 ~/ 5 - 2,
    ];
    final upperBounds = <int>[
      for (final c in centers)
        (c == 60000 ? 72000 : min(c * 6 ~/ 5, 30000)) + 2,
    ];

    int sum(Iterable<int> xs) => xs.fold(0, (a, b) => a + b);

    test(
        'should retry with exponential backoff 1s→30s within ±20% jitter '
        'while staying reconnecting', () {
      fakeAsync((async) {
        final statuses = <ConnectionStatus>[];
        final (hub, session) = _session(
          behavior: FakeHubBehavior()
            ..standard()
            ..connectThrows = true,
        );
        session.status.listen(statuses.add);

        session.start();
        async.flushMicrotasks();
        expect(hub.created.length, 1);

        var clockMs = 0;
        void elapseTo(int ms) {
          async.elapse(Duration(milliseconds: ms - clockMs));
          clockMs = ms;
          async.flushMicrotasks();
        }

        // Retries 1..6: centers 1s, 2s, 4s, 8s, 16s, 30s (cap kicks in at
        // attempt 6 where 32s would exceed the max).
        for (var r = 1; r <= 6; r++) {
          final lo = sum(lowerBounds.sublist(0, r));
          final hi = sum(upperBounds.sublist(0, r));
          elapseTo(lo);
          expect(hub.created.length, r,
              reason: 'retry $r must not fire before 80% of its delay');
          elapseTo(hi);
          expect(hub.created.length, r + 1,
              reason: 'retry $r must fire by 120% of its delay (capped)');
        }

        // Never settled offline — BR-T06 keeps retrying forever.
        expect(statuses.map((s) => s.state),
            isNot(contains(ConnectionState.offline)));
        expect(statuses.last.state, ConnectionState.reconnecting);
        expect(statuses.last.reconnectAttempt, greaterThanOrEqualTo(6));
      });
    });

    test('should switch to ~60s slow retries after 10 consecutive failures',
        () {
      fakeAsync((async) {
        final statuses = <ConnectionStatus>[];
        final (hub, session) = _session(
          behavior: FakeHubBehavior()
            ..standard()
            ..connectThrows = true,
        );
        session.status.listen(statuses.add);

        session.start();

        var clockMs = 0;
        void elapseTo(int ms) {
          async.elapse(Duration(milliseconds: ms - clockMs));
          clockMs = ms;
          async.flushMicrotasks();
        }

        // Walk past retry 10, then assert retry 11 lands in the 60s window
        // (48s–72s after the 10th failure's own window).
        elapseTo(sum(upperBounds.sublist(0, 10)));
        expect(hub.created.length, 11, reason: 'first 10 retries exhausted');

        final slowLo = sum(lowerBounds.sublist(0, 11));
        final slowHi = sum(upperBounds.sublist(0, 11));
        elapseTo(slowLo);
        expect(hub.created.length, 11, reason: 'slow retry not before 48s');
        elapseTo(slowHi);
        expect(hub.created.length, 12,
            reason: 'slow retry fires within 72s (60s ± 20%)');
        expect(statuses.last.reconnectAttempt,
            greaterThanOrEqualTo(10)); // BR-T06 threshold reached
      });
    });

    // Real async, deterministic discriminator: the scheduled delay surfaces
    // on the status snapshot as secondsToNextRetry. With jitter 0 and
    // base=900ms a reset retry schedules ceil(0.9s)=1s; a non-reset counter
    // would double the delay to 1.8s → 2s. No wall-clock windows involved,
    // so the assertion is immune to scheduler noise under a loaded runner.
    test('should reset the backoff after a successful AUTH', () async {
      final (hub, session) = _session(
        backoff: ReconnectBackoff(
          baseDelay: const Duration(milliseconds: 900),
          maxDelay: const Duration(seconds: 30),
          slowModeDelay: const Duration(minutes: 5),
          jitter: 0,
        ),
      );
      final statuses = <ConnectionStatus>[];
      final statusSub = session.status.listen(statuses.add);
      await session.start();
      await _until(() => session.isOnline);
      await _pump(1);

      ConnectionStatus lastReconnecting() => statuses
          .lastWhere((s) => s.state == ConnectionState.reconnecting);

      await hub.created[0].dropStream();
      await _until(() =>
          statuses.any((s) => s.state == ConnectionState.reconnecting));
      expect(lastReconnecting().secondsToNextRetry, 1,
          reason: 'first retry schedules ~base (900ms → 1s)');
      await _until(() => session.isOnline); // AUTH_OK resets the counter

      final beforeSecondDrop = statuses.length;
      await hub.created[1].dropStream();
      await _until(() => statuses
          .skip(beforeSecondDrop)
          .any((s) => s.state == ConnectionState.reconnecting));
      expect(
          statuses
              .skip(beforeSecondDrop)
              .lastWhere((s) => s.state == ConnectionState.reconnecting)
              .secondsToNextRetry,
          1,
          reason: 'second drop schedules base again — counter was reset '
          '(a kept counter would double to 1.8s → 2)');

      await statusSub.cancel();
      await session.stop();
    });

    test('should cycle offline→reconnecting→online across drops and stop()',
        () async {
      final (hub, session) = _session(backoff: _instantBackoff());
      final states = <ConnectionState>[];
      // Distinct-state sequence starts with the seeded offline snapshot.
      session.status.listen((s) {
        if (states.isEmpty || states.last != s.state) states.add(s.state);
      });
      // Let the seeded snapshot land before any connection activity.
      await _pump(1);

      await session.start();
      await _until(() => session.isOnline);
      await hub.created.single.dropStream();
      await _until(() => hub.created.length == 2);
      await _until(() => session.isOnline);
      await session.stop();
      await _pump(); // stop()'s offline emission is delivered asynchronously

      expect(states, [
        ConnectionState.offline,
        ConnectionState.reconnecting,
        ConnectionState.online,
        ConnectionState.reconnecting,
        ConnectionState.online,
        ConnectionState.offline,
      ]);
    });
  });

  // -------------------------------------------------------------------------
  // AC-T28-3: persisted server fingerprint enforced; mismatch refuses + event
  // -------------------------------------------------------------------------

  group('AC-T28-3 server fingerprint enforcement', () {
    test(
        'should refuse the connection, halt retries and emit '
        'fingerprintMismatch when the hub certificate changed', () async {
      // Persisted fingerprint must match CERT-A (hex(sha256(pem))[:16], A8).
      final persisted = (await const Sha256Hasher()
              .hashBytes(utf8.encode(_certA)))
          .substring(0, 16);
      final keys = FakeDeviceKeyStore();
      final (hub, session) = _session(
        behavior: FakeHubBehavior()
          ..standard()
          ..serverCertPem = _certB, // tampered / migrated hub
        keystore: keys,
        fingerprintStore: FakeFingerprintStore(persisted),
      );
      final events = <SessionEvent>[];
      final sub = session.events.listen(events.add);
      final statuses = <ConnectionStatus>[];
      final statusSub = session.status.listen(statuses.add);

      await session.start();
      await _pump();

      final wire = hub.created.single;
      expect(wire.sentOfType(MessageType.authProof), isEmpty,
          reason: 'AUTH_PROOF must never be sent on mismatch');
      expect(keys.capturedChallenge, isNull);
      expect(session.isOnline, isFalse);
      expect(events.single, isA<SessionFingerprintMismatch>());
      expect(statuses.last.state, ConnectionState.needsPairing);

      // Retry refused: no second transport even after generous pumping.
      await _pump(50);
      expect(hub.created.length, 1);

      await sub.cancel();
      await statusSub.cancel();
    });
  });

  // -------------------------------------------------------------------------
  // AC-T28-4: revocation / key-loss convergence into SessionEvent
  // -------------------------------------------------------------------------

  group('AC-T28-4 revocation convergence', () {
    test('should emit revoked and stop reconnecting on WS KICKED(reason '
        '=revoked)', () async {
      final (hub, session) = _session();
      final events = <SessionEvent>[];
      final sub = session.events.listen(events.add);
      final statuses = <ConnectionStatus>[];
      final statusSub = session.status.listen(statuses.add);

      await session.start();
      await _until(() => session.isOnline);

      hub.created.single.emit(
          _env(MessageType.kicked, const KickedPayload(reason: 'revoked')));
      await _pump();

      final event = events.single;
      expect(event, isA<SessionRevoked>());
      final revoked = event as SessionRevoked;
      expect(revoked.source, SessionRevocationSource.kicked);
      expect(revoked.reason, 'revoked');
      expect(statuses.last.state, ConnectionState.needsPairing);
      expect(session.isOnline, isFalse);

      await _pump(50);
      expect(hub.created.length, 1, reason: 'no retry after KICKED');

      await sub.cancel();
      await statusSub.cancel();
    });

    test('should emit revoked and stop reconnecting on AUTH_FAIL REVOKED',
        () async {
      final (hub, session) = _session(
        behavior: FakeHubBehavior()
          ..standard()
          ..authFail = const AuthFailPayload(code: 'REVOKED', reason: 'nope'),
      );
      final events = <SessionEvent>[];
      final sub = session.events.listen(events.add);
      final statuses = <ConnectionStatus>[];
      final statusSub = session.status.listen(statuses.add);

      await session.start();
      await _pump();

      final event = events.single;
      expect(event, isA<SessionRevoked>());
      final revoked = event as SessionRevoked;
      expect(revoked.source, SessionRevocationSource.authFail);
      expect(revoked.code, 'REVOKED');
      expect(statuses.last.state, ConnectionState.needsPairing);

      await _pump(50);
      expect(hub.created.length, 1, reason: 'fatal AUTH_FAIL must not retry');

      await sub.cancel();
      await statusSub.cancel();
    });

    test('should emit revoked after two consecutive REST 401s and reset the '
        'streak on success or re-auth', () async {
      final (hub, session) = _session();
      final events = <SessionEvent>[];
      final sub = session.events.listen(events.add);
      final statuses = <ConnectionStatus>[];
      final statusSub = session.status.listen(statuses.add);

      await session.start();
      await _until(() => session.isOnline);

      // One isolated 401 must not trigger anything.
      session.recordRestUnauthorized();
      await _pump();
      expect(events, isEmpty);

      // A success resets the streak (BR-T08 "consecutive").
      session.recordRestSuccess();
      session.recordRestUnauthorized();
      await _pump();
      expect(events, isEmpty);

      session.recordRestUnauthorized(); // first of a new streak
      session.recordRestUnauthorized(); // second → revoked
      await _pump();

      final event = events.single;
      expect(event, isA<SessionRevoked>());
      expect((event as SessionRevoked).source,
          SessionRevocationSource.restUnauthorized);
      expect(statuses.last.state, ConnectionState.needsPairing);

      await _pump(50);
      expect(hub.created.length, 1, reason: 'revocation halts reconnection');

      await sub.cancel();
      await statusSub.cancel();
    });

    test('should emit keyUnavailable and halt when signing is impossible',
        () async {
      final (hub, session) = _session(
        keystore: FakeDeviceKeyStore(throwOnSign: true),
      );
      final events = <SessionEvent>[];
      final sub = session.events.listen(events.add);
      final statuses = <ConnectionStatus>[];
      final statusSub = session.status.listen(statuses.add);

      await session.start();
      await _pump();

      expect(events.single, isA<SessionKeyUnavailable>());
      expect(statuses.last.state, ConnectionState.needsPairing);
      await _pump(50);
      expect(hub.created.length, 1, reason: 'no retry without a usable key');

      await sub.cancel();
      await statusSub.cancel();
    });
  });

  // -------------------------------------------------------------------------
  // AC-T28-5: offline queue drain (client_ts asc) + cursor SYNC replay
  // -------------------------------------------------------------------------

  group('AC-T28-5 queue drain and cursor replay', () {
    test(
        'should enqueue pushes while offline and drain them in ascending '
        'client_ts order after reconnect', () async {
      final (hub, session) = _session();

      // Pushed while offline → queued locally, surfaced as OFFLINE failure.
      for (final ts in [300, 100, 200]) {
        await expectLater(
          session.push(_textPush(clientTs: ts)),
          throwsA(isA<PushClipException>()
              .having((e) => e.code, 'code', 'OFFLINE')),
        );
      }
      expect(session.pendingQueueLength, 3);

      await session.start();
      await _until(() => session.isOnline);
      await _until(() =>
          hub.created.single.sentOfType(MessageType.pushClip).length == 3);

      final order = hub.created.single
          .sentOfType(MessageType.pushClip)
          .map((m) => (m.payload as PushClipPayload).clientTs)
          .toList();
      expect(order, [100, 200, 300], reason: 'BR-T07 ascending client_ts');
      expect(session.pendingQueueLength, 0);

      await session.stop();
    });

    test('should re-queue a push whose transport died mid-await', () async {
      final (hub, session) = _session(backoff: _instantBackoff());
      await session.start();
      await _until(() => session.isOnline);

      // Swallow the ACK: the pending push awaits a response that never comes.
      hub.onPushClip = (_, __) {};
      final wire = hub.created.single;
      final pendingPush = session.push(_textPush(clientTs: 1));
      await _pump(3);
      await wire.dropStream();
      await expectLater(
          pendingPush,
          throwsA(isA<PushClipException>()
              .having((e) => e.code, 'code', 'STREAM_CLOSED')));
      expect(session.pendingQueueLength, 1,
          reason: 'transport-death pushes stay queued for the next drain');

      await session.stop();
    });

    test('should NOT re-queue business rejections (QUOTA_EXCEEDED)',
        () async {
      final (hub, session) = _session();
      // Respond with an explicit quota rejection instead of a benign ACK.
      hub.onPushClip = (t, m) => t.emit(_env(
            MessageType.ack,
            const AckPayload(
              serverTs: 1,
              accepted: false,
              code: 'QUOTA_EXCEEDED',
            ),
            ts: m.ts,
          ));

      await session.start();
      await _until(() => session.isOnline);

      await expectLater(
          session.push(_textPush(clientTs: 1)),
          throwsA(isA<PushClipException>()
              .having((e) => e.code, 'code', 'QUOTA_EXCEEDED')));
      expect(session.pendingQueueLength, 0,
          reason: 'quota errors must not poison the retry queue');

      await session.stop();
    });
    // AC-T10-6 / E9: the offline CONTENT backlog drains BEFORE the
    // favorites hook fires — the fixed order clips → deletes/favorites.
    test('on_authenticated_drains_clips_before_favorites', () async {
      final order = <String>[];
      final (hub, session) = _session(
        backoff: _instantBackoff(),
        onBacklogDrained: () => order.add('backlog'),
      );
      // First visit: the hub swallows the push so it parks, then the
      // transport dies — the proven re-queue path.
      hub.onPushClip = (_, __) {};

      await session.start();
      await _until(() => session.isOnline);
      final wire = hub.created.single;
      // Hold the reconnect BEFORE killing the stream: the re-queue and the
      // reconnect race, and the hook must observe a NON-empty backlog.
      hub.connectThrows = true;
      final pending = session.push(_textPush(clientTs: 1));
      await _pump(3);
      await wire.dropStream();
      await expectLater(pending, throwsA(isA<PushClipException>()));
      await _until(() => session.pendingQueueLength == 1);
      hub.onPushClip = (t, m) {
        order.add('clip');
        t.emit(_env(
          MessageType.ack,
          const AckPayload(serverTs: 1700000000123, accepted: true),
          ts: m.ts,
        ));
      };
      hub.connectThrows = false;

      await _until(() => order.contains('clip'));
      await _pump(3);

      // The hook fires after EVERY auth (flush is idempotent); the
      // meaningful order is the LAST of each: the drain completes before
      // the post-drain hook of that same auth.
      expect(order, contains('clip'));
      expect(order, contains('backlog'));
      expect(order.lastIndexOf('clip'), lessThan(order.lastIndexOf('backlog')),
          reason: 'E9: 先补传内容，再触发收藏补发');
      await session.stop();
    });

    test(
        'should replay incremental SYNC from the persisted cursor on resync '
        'and persist the new cursor', () async {
      final store = FakeLocalStore()..cursor = 4242;
      final (hub, session) = _session(localStore: store);
      await session.start();
      await _until(() => session.isOnline);

      final result = await session.resync();

      expect(result.success, isTrue);
      expect(result.records, hasLength(1));
      expect(result.finalCursor, 5000);
      expect(store.setCursorCalls.last, 5000, reason: 'cursor persisted');

      final syncMsg = hub.created.single.sentOfType(MessageType.sync).single;
      expect((syncMsg.payload as SyncPayload).lastCursor, 4242,
          reason: 'resync resumes from the stored cursor');

      await session.stop();
    });

    test('should return an unsuccessful result from resync when offline',
        () async {
      final (hub, session) = _session();
      final result = await session.resync();
      expect(result.success, isFalse);
      expect(result.records, isEmpty);
      expect(hub.created, isEmpty, reason: 'no transport spawned offline');
    });

    test('should drain nothing when the queue is empty (boundary)', () async {
      final (hub, session) = _session();
      await session.start();
      await _until(() => session.isOnline);
      await _pump();

      expect(hub.created.single.sentOfType(MessageType.pushClip), isEmpty);
      await session.stop();
    });

    // 2026-12 冷启动系统分享发送记录缺口: on cold start, handleColdStart()
    // pushes before the connect loop finishes AUTH_OK, so the shared image
    // parks in OfflineQueue (and ClipSendService deliberately does NOT land a
    // queuedOffline row to keep phantom-mark immunity). Moments later AUTH_OK
    // drains the queue straight to the hub, which never echoes back to the
    // sender (BR-M04) — without recording accepted drains here, the mobile
    // chat list stays empty until a manual resync.
    test(
        'drained clips land in the ledger (store + live feed) with hub '
        'serverTs', () async {
      final store = FakeLocalStore();
      final ledger = ClipLedger(store: store);
      addTearDown(ledger.dispose);
      final live = <ClipLanded>[];
      final sub = ledger.stream.listen(live.add);
      addTearDown(sub.cancel);

      final (hub, session) = _session(localStore: store, ledger: ledger);

      final imagePayload = PushClipPayload(
        type: ClipType.fileSmall,
        body: const ClipBody(
          filename: 'photo.png',
          mime: 'image/png',
          size: 4,
          dataB64: 'AQIDBA==',
        ),
        sourceDevice: _deviceId,
        sourceApp: 'share',
        clientTs: 100,
        dedupHash: 'img-hash-1',
      );
      await expectLater(
        session.push(imagePayload),
        throwsA(isA<PushClipException>()
            .having((e) => e.code, 'code', 'OFFLINE')),
      );
      expect(store.upserts, isEmpty, reason: 'nothing landed while offline');

      await session.start();
      await _until(() => session.isOnline);
      await _until(() => session.pendingQueueLength == 0);
      await _pump(3);

      expect(store.upserts, hasLength(1));
      expect(store.upserts.single.dedupHash, 'img-hash-1');
      expect(store.upserts.single.type, ClipItemType.fileSmall);
      expect(isImageShapedClip(store.upserts.single), isTrue);
      expect(store.upserts.single.sourceDevice, _deviceId);
      expect(store.upserts.single.sourceApp, 'share');
      expect(store.upserts.single.serverTs, greaterThan(0),
          reason: 'hub authoritative serverTs from drain ACK');
      expect(live, hasLength(1),
          reason: 'open AssistantPage receives the drained clip live');

      await session.stop();
    });

    test('rejected drain keeps the ledger untouched', () async {
      final store = FakeLocalStore();
      final ledger = ClipLedger(store: store);
      addTearDown(ledger.dispose);
      final (hub, session) = _session(localStore: store, ledger: ledger);
      hub.onPushClip = (t, m) => t.emit(_env(
            MessageType.ack,
            const AckPayload(
              serverTs: 1,
              accepted: false,
              code: 'QUOTA_EXCEEDED',
            ),
            ts: m.ts,
          ));

      await expectLater(
        session.push(_textPush(clientTs: 100)),
        throwsA(isA<PushClipException>()
            .having((e) => e.code, 'code', 'OFFLINE')),
      );

      await session.start();
      await _until(() => session.isOnline);
      await _until(() =>
          hub.created.single.sentOfType(MessageType.pushClip).length == 1);
      await _pump(3);

      expect(store.upserts, isEmpty,
          reason: 'hub rejected the drain — must not fake a landed record');
      expect(session.pendingQueueLength, 1);

      await session.stop();
    });
  });

  // -------------------------------------------------------------------------
  // Heartbeat (contract §2.3): 30s PING, drop after 3 misses
  // -------------------------------------------------------------------------

  // Real async with an injected fast Heartbeat (15ms interval, 3 misses):
  // the contract defaults (30s × 3) are the kernel's own tested territory;
  // here we verify the session wires PING/miss-budget → teardown → reconnect.
  group('heartbeat keep-alive', () {
    test('should drop and reconnect after 3 unanswered PINGs', () async {
      final (hub, session) = _session(
        heartbeat: Heartbeat(
          interval: const Duration(milliseconds: 25),
          maxMissed: 3,
        ),
        backoff: _instantBackoff(),
      );
      await session.start();
      await _until(() => session.isOnline);

      final wire = hub.created.single;
      await _until(() => wire.sentOfType(MessageType.ping).length >= 3);
      // Miss budget exhausted → connection declared dead → fresh transport.
      await _until(() => hub.created.length == 2);
      await _until(() => session.isOnline);
      await session.stop();
    });

    test('should stay online when the hub answers PING with PONG', () async {
      final (hub, session) = _session(
        behavior: FakeHubBehavior()
          ..standard()
          ..answerPings = true,
        heartbeat: Heartbeat(
          interval: const Duration(milliseconds: 25),
          maxMissed: 3,
        ),
      );
      await session.start();
      await _until(() => session.isOnline);

      // Survive far past the 3-miss window (~45ms): 150ms of answered PINGs.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(session.isOnline, isTrue);
      expect(
          hub.created.single.sentOfType(MessageType.ping).length, greaterThan(3),
          reason: 'keep-alive keeps PINGing while PONGs flow');
      expect(hub.created.length, 1, reason: 'PONG resets the miss counter');

      await session.stop();
    });
  });

  // -------------------------------------------------------------------------
  // #11: contract §5.1 ERROR frames + the never-sent broadcast frames
  // -------------------------------------------------------------------------

  group('inbound ERROR frames (contract §5.1)', () {
    test('a fatal ERROR tears the connection down and reconnects like a '
        'dead connection', () async {
      final (hub, session) = _session(backoff: _instantBackoff());
      final statuses = <ConnectionStatus>[];
      final statusSub = session.status.listen(statuses.add);
      await session.start();
      await _until(() => session.isOnline);
      expect(hub.created.length, 1);

      hub.created.single.emit(_env(
        MessageType.error,
        const ErrorPayload(
          code: 'PROTO_MISMATCH',
          reason: 'hub speaks v2',
          fatal: true,
        ),
      ));

      // fatal:true → the channel is unusable: teardown + fresh dial.
      await _until(() => hub.created.length == 2);
      await _until(() => session.isOnline);
      expect(statuses.last.state, ConnectionState.online);

      await statusSub.cancel();
      await session.stop();
    });

    test('a non-fatal ERROR keeps the session online and is relayed',
        () async {
      final (hub, session) = _session();
      final received = <MessageEnvelope>[];
      final sub = session.incoming.listen(received.add);
      await session.start();
      await _until(() => session.isOnline);
      await _pump();

      hub.created.single.emit(_env(
        MessageType.error,
        const ErrorPayload(
          code: 'SCHEMA_INVALID',
          reason: 'bad pin payload',
          fatal: false,
        ),
      ));
      await _pump();

      expect(session.isOnline, isTrue, reason: 'fatal:false logs and continues');
      expect(hub.created.length, 1, reason: 'no teardown on a non-fatal ERROR');
      expect(received.map((m) => m.type), contains(MessageType.error),
          reason: 'the frame still fans out for msg_id correlation');

      await sub.cancel();
      await session.stop();
    });

    test('an ERROR with a malformed payload is treated as non-fatal',
        () async {
      final (hub, session) = _session();
      await session.start();
      await _until(() => session.isOnline);

      hub.created.single.emit(_env(
        MessageType.error,
        const ErrorPayload(code: 'INTERNAL', reason: 'boom', fatal: false),
      ));
      await _pump();

      expect(session.isOnline, isTrue);
      expect(hub.created.length, 1);

      await session.stop();
    });
  });

  group('BROADCAST_PIN / BROADCAST_DELETE fall through (#11)', () {
    test('relay to the incoming stream unhandled — the LAN gateway never '
        'sends them (bridge.rs:151-162), so no invented handling', () async {
      final (hub, session) = _session();
      final received = <MessageEnvelope>[];
      final sub = session.incoming.listen(received.add);
      await session.start();
      await _until(() => session.isOnline);
      await _pump();

      hub.created.single.emit(_env(
        MessageType.broadcastPin,
        const BroadcastChangePayload(
          recordId: 'r1',
          serverTs: 10,
          byDevice: 'device-2',
        ),
      ));
      hub.created.single.emit(_env(
        MessageType.broadcastDelete,
        const BroadcastChangePayload(
          recordId: 'r2',
          serverTs: 11,
          byDevice: 'device-2',
        ),
      ));
      await _pump();

      expect(session.isOnline, isTrue);
      expect(received.map((m) => m.type),
          containsAll([MessageType.broadcastPin, MessageType.broadcastDelete]),
          reason: 'they fan out like any other unhandled frame');

      await sub.cancel();
      await session.stop();
    });
  });

  // -------------------------------------------------------------------------
  // AC-T37-W2: raw control-channel send + live transport surface
  // -------------------------------------------------------------------------

  group('AC-T37-W2 raw control-channel send (pin / download deps surface)', () {
    test('sendEnvelope delivers a PIN control envelope over the live channel',
        () async {
      final (hub, session) = _session();
      await session.start();
      await _until(() => session.isOnline);

      final pin =
          _env(MessageType.pin, PinPayload(recordId: 'abc', pinned: true));
      session.sendEnvelope(pin);
      expect(hub.created.last.sent, contains(pin));

      await session.stop();
    });

    test('sendEnvelope throws an OFFLINE error before authentication',
        () async {
      final (_, session) = _session();
      expect(
        () => session.sendEnvelope(
            _env(MessageType.pin, PinPayload(recordId: 'a', pinned: false))),
        throwsA(isA<PushClipException>()),
      );
    });

    test('sendEnvelope throws again after the channel tears down', () async {
      final (hub, session) = _session();
      await session.start();
      await _until(() => session.isOnline);
      await session.stop();

      expect(
        () => session.sendEnvelope(
            _env(MessageType.pin, PinPayload(recordId: 'a', pinned: false))),
        throwsA(isA<PushClipException>()),
      );
      expect(hub.created, isNotEmpty);
    });

    test('liveTransport exposes the authenticated transport, null while '
        'offline', () async {
      final (hub, session) = _session();
      expect(session.liveTransport, isNull);

      await session.start();
      await _until(() => session.isOnline);
      expect(session.liveTransport, same(hub.created.last));

      await session.stop();
      expect(session.liveTransport, isNull);
    });
  });

  group('cursor persistence fault isolation (2026-12-02)', () {
    test(
        'a failing localStore.setCursor on ACK does not leak an unhandled '
        'exception out of push()', () async {
      final store = FakeLocalStore()
        ..setCursorError = StateError('database_closed');
      final (hub, session) = _session(localStore: store);
      await session.start();
      await _until(() => session.isOnline);

      final uncaught = <Object>[];
      late PushClipResult result;
      await runZonedGuarded(() async {
        result = await session.push(_textPush(clientTs: 1000, text: 'hi'));
        await _pump();
      }, (error, _) {
        uncaught.add(error);
      });

      expect(result.accepted, isTrue);
      expect(uncaught, isEmpty,
          reason: 'fire-and-forget cursor persistence must catch and log, '
              'never escape as an unhandled exception');
      expect(hub.created, isNotEmpty);

      await session.stop();
    });
  });

  // -------------------------------------------------------------------------
  // Manual retry (retryNow): the settings card / detail drawer trigger.
  //
  // AC: parked offline (loop never started or user-paused) restarts the loop;
  // a running loop sleeping in a backoff window redials immediately with the
  // attempt counter reset; needsPairing / online are refused without dialing.
  // -------------------------------------------------------------------------

  group('manual retry (retryNow)', () {
    test('should dial and go online from the parked (never-started) offline '
        'state', () async {
      final (hub, session) = _session();
      // No start() — the LNP gate parked the loop at startup; the machine
      // sits in its initial offline state.
      expect(session.retryNow(), isTrue, reason: 'parked offline is retryable');
      await _until(() => session.isOnline);
      expect(hub.created, isNotEmpty, reason: 'retryNow dials immediately');
      expect(hub.created.single.connectCalls, 1);

      await session.stop();
    });

    test('should restart the loop after a user pause (stop → retryNow)',
        () async {
      final (hub, session) = _session(backoff: _instantBackoff());
      await session.start();
      await _until(() => session.isOnline);
      await session.stop();
      await _pump();
      expect(hub.created.single.status, TransportStatus.closed);
      expect(session.retryNow(), isTrue, reason: 'paused offline is retryable');
      await _until(() => session.isOnline);
      expect(hub.created.length, 2, reason: 'a fresh transport is dialed');

      await session.stop();
    });

    test('should cut the backoff wait short and reset the attempt counter',
        () {
      fakeAsync((async) {
        final statuses = <ConnectionStatus>[];
        final (hub, session) = _session(
          behavior: FakeHubBehavior()
            ..standard()
            ..connectThrows = true,
        );
        session.status.listen(statuses.add);

        session.start();
        var clockMs = 0;
        void elapseTo(int ms) {
          async.elapse(Duration(milliseconds: ms - clockMs));
          clockMs = ms;
          async.flushMicrotasks();
        }

        // Dial #1 fails → sleep in window 1 = nextDelay(0) ∈ [798, 1202]ms.
        elapseTo(5);
        expect(hub.created.length, 1);
        elapseTo(200);
        expect(hub.created.length, 1, reason: 'still inside the first window');

        // Manual retry 200ms into a ≥798ms window: the loop must wake now.
        final beforeRetry = statuses.length;
        expect(session.retryNow(), isTrue);
        elapseTo(202);
        expect(hub.created.length, 2,
            reason: 'manual retry cuts the backoff wait short');
        // retryNow emitted a countdown-less reconnecting snapshot. Assert on
        // the slice, not .last: the kicked dial has already failed and
        // re-scheduled a new countdown by the time the flush settles.
        expect(
            statuses.skip(beforeRetry).any((s) =>
                s.state == ConnectionState.reconnecting &&
                s.secondsToNextRetry == null),
            isTrue,
            reason: 'the retry dials now — the old countdown clears');

        // Dial #2 fails too. resume() reset the attempt counter, so the next
        // window is a fresh base draw ∈ [800, 1200]ms (deadline ≤ t=1402) —
        // not the doubled second tier (deadline ≥ t=202+1596=1798).
        elapseTo(999);
        expect(hub.created.length, 2,
            reason: 'the reset window has not elapsed yet (base, not tier 2)');
        elapseTo(1404);
        expect(hub.created.length, 3,
            reason: 'backoff restarts from base after a manual retry');
      });
    });

    test('should refuse and never dial once parked in needsPairing', () async {
      final (hub, session) = _session(
        behavior: FakeHubBehavior()
          ..standard()
          ..authFail = const AuthFailPayload(code: 'REVOKED', reason: 'nope'),
        backoff: _instantBackoff(),
      );
      final statuses = <ConnectionStatus>[];
      final statusSub = session.status.listen(statuses.add);
      await session.start();
      // .any, not .last: the broadcast listener lags one microtask behind and
      // an empty list must read as "not yet", never throw.
      await _until(
          () => statuses.any((s) => s.state == ConnectionState.needsPairing));
      final dialed = hub.created.length;

      expect(session.retryNow(), isFalse,
          reason: 'a revoked device must re-pair, not retry');
      await _pump();
      expect(hub.created.length, dialed,
          reason: 'refused retry never dials');
      expect(statuses.last.state, ConnectionState.needsPairing);

      await statusSub.cancel();
      await session.stop();
    });

    test('should be a no-op while online (no redial, channel stays up)',
        () async {
      final (hub, session) = _session(backoff: _instantBackoff());
      await session.start();
      await _until(() => session.isOnline);
      final wire = hub.created.single;

      expect(session.retryNow(), isFalse,
          reason: 'already online — nothing to retry');
      await _pump();
      expect(session.isOnline, isTrue);
      expect(hub.created.length, 1, reason: 'no extra transport was created');
      expect(wire.status, TransportStatus.connected,
          reason: 'the live channel is untouched');

      await session.stop();
    });
  });
}
