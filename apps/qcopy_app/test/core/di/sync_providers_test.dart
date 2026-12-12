// T-28 / M3: DI wiring tests for the sync session seam.
//
// Verifies (AC on di scope):
//   * syncSessionProvider composes a MobileSyncSession purely from the
//     overridden sub-seams (transport factory / keystore / fingerprint store
//     / local store / config) — no hidden construction paths.
//   * connectionStatusOverrides() replaces the kernel's placeholder
//     connectionStatusStreamProvider with the live session status stream.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

const _serverChallengeHex =
    '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';

int _msgSeq = 0;

MessageEnvelope _env(MessageType type, MessagePayload payload) {
  return MessageEnvelope(
    proto: 'v1',
    type: type,
    msgId: 'msg-${_msgSeq++}',
    ts: DateTime.now().millisecondsSinceEpoch,
    payload: payload,
  );
}

class _HubKeystore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => 'sig';

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

class _FpStore implements FingerprintStore {
  @override
  Future<String?> getFingerprint() async => null;

  @override
  Future<void> setFingerprint(String fingerprint) async {}

  @override
  Future<void> close() async {}
}

class _LocalStore implements LocalStore {
  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async => [];

  @override
  Future<void> upsert(RecentItem record) async {}

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<void> close() async {}
}

/// Minimal in-hub fake transport completing the AUTH happy path.
class _AuthOkTransport implements Transport {
  final StreamController<MessageEnvelope> _incoming =
      StreamController<MessageEnvelope>.broadcast();

  @override
  TransportStatus status = TransportStatus.idle;

  // Asynchronous delivery like a real frame: kernel StreamIterators
  // subscribe on first moveNext(), so same-tick add() would be dropped.
  void _emit(MessageEnvelope msg) => scheduleMicrotask(() {
        if (!_incoming.isClosed) _incoming.add(msg);
      });

  @override
  Future<void> connect(Uri uri) async {
    status = TransportStatus.connected;
  }

  @override
  Stream<MessageEnvelope> get incoming => _incoming.stream;

  @override
  void send(MessageEnvelope msg) {
    switch (msg.type) {
      case MessageType.auth:
        _emit(_env(
          MessageType.authChallenge,
          AuthChallengePayload(
            serverChallenge: _serverChallengeHex,
            serverCertPem: 'CERT',
            ts: DateTime.now().millisecondsSinceEpoch,
            nonce: 'n',
          ),
        ));
      case MessageType.authProof:
        _emit(_env(
          MessageType.authOk,
          AuthOkPayload(deviceId: 'd1', serverTs: 1),
        ));
      default:
        break;
    }
  }

  @override
  Future<void> close() async {
    status = TransportStatus.closed;
    await _incoming.close();
  }
}

List<Override> _fakeSeamOverrides() {
  return [
    syncSessionConfigProvider.overrideWithValue(
      const SyncSessionConfig(
        deviceId: 'd1',
        host: '192.168.1.10',
        port: 8443,
      ),
    ),
    syncTransportFactoryProvider
        .overrideWithValue(() => _AuthOkTransport()),
    fingerprintStoreProvider.overrideWithValue(_FpStore()),
    syncLocalStoreProvider.overrideWithValue(_LocalStore()),
    keystoreProvider.overrideWithValue(_HubKeystore()),
  ];
}

void main() {
  test('syncSessionProvider composes a MobileSyncSession from the seams',
      () async {
    final container = ProviderContainer(overrides: _fakeSeamOverrides());
    addTearDown(container.dispose);

    final session = container.read(syncSessionProvider);
    expect(session, isA<MobileSyncSession>());
    expect(session.isOnline, isFalse);

    await session.start();
    for (var i = 0; i < 30 && !session.isOnline; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(session.isOnline, isTrue);
    await session.stop();
  });

  test(
      'connectionStatusOverrides bridges the kernel placeholder provider to '
      'the live session status stream', () async {
    final container = ProviderContainer(
      overrides: [
        ..._fakeSeamOverrides(),
        ...connectionStatusOverrides(),
      ],
    );
    addTearDown(container.dispose);

    final statuses = <ConnectionStatus>[];
    final stream = container.read(connectionStatusStreamProvider);
    final sub = stream.listen(statuses.add);
    // Let the seeded offline snapshot land before any connection activity.
    for (var i = 0; i < 5 && statuses.isEmpty; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    final session = container.read(syncSessionProvider);
    await session.start();
    for (var i = 0; i < 30 && statuses.length < 2; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(statuses.first.state, ConnectionState.offline,
        reason: 'seeded snapshot replaces the kernel placeholder emission');
    expect(statuses.last.state, ConnectionState.online);

    await sub.cancel();
    await session.stop();
  });

  test('sessionEventsProvider exposes the session event stream', () async {
    final container = ProviderContainer(overrides: _fakeSeamOverrides());
    addTearDown(container.dispose);

    final events = <SessionEvent>[];
    // Listen to the AsyncValue (StreamProvider.stream is deprecated).
    final sub = container.listen<AsyncValue<SessionEvent>>(
      sessionEventsProvider,
      (_, next) => next.whenData(events.add),
    );

    final session = container.read(syncSessionProvider);
    session.recordRestUnauthorized();
    session.recordRestUnauthorized();
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(events, hasLength(1));
    expect(events.single, isA<SessionRevoked>());

    sub.close();
  });

  group('SyncSessionConfig REST endpoint (dual-port pairing record)', () {
    test('uses the REST address pairing stored', () {
      const config = SyncSessionConfig(
        deviceId: 'dev-1',
        host: '192.168.1.10',
        port: 9443,
        restHost: '192.168.1.10',
        restPort: 8443,
      );
      // The session dials 9443 while file upload/download must use 8443.
      expect(config.restEndpoint,
          (scheme: 'https', host: '192.168.1.10', port: 8443));
    });

    test('a scheme-bearing record resolves the recorded scheme', () {
      // Dev hubs serve plain HTTP; pairing persists the scheme so the file
      // path rebuilds the same endpoint shape.
      const config = SyncSessionConfig(
        deviceId: 'dev-1',
        host: '192.168.1.10',
        port: 9443,
        restHost: '192.168.1.10',
        restPort: 19444,
        restScheme: 'http',
      );
      expect(config.restEndpoint,
          (scheme: 'http', host: '192.168.1.10', port: 19444));
    });

    test('falls back to the contract REST default when no record exists', () {
      // A device paired before the REST record landed only has the gateway
      // address — guessing the documented 8443 beats dialing the raw-TCP
      // gateway with HTTP.
      const config = SyncSessionConfig(
        deviceId: 'dev-1',
        host: '192.168.1.10',
        port: 9443,
      );
      expect(config.restEndpoint,
          (scheme: 'https', host: '192.168.1.10', port: 8443));
    });

    test('a partial record still resolves the stored port', () {
      const config = SyncSessionConfig(
        deviceId: 'dev-1',
        host: 'hub.local',
        port: 9443,
        restPort: 8444,
      );
      expect(config.restEndpoint, (scheme: 'https', host: 'hub.local', port: 8444));
    });
  });

  test(
      'a stale syncSessionProvider rebuild returns the live session instead '
      'of a never-started replacement (2026-12-12 orphan regression)', () async {
    final container = ProviderContainer(overrides: _fakeSeamOverrides());
    addTearDown(container.dispose);

    final session = container.read(syncSessionProvider);
    await session.start();
    for (var i = 0; i < 30 && !session.isOnline; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(session.isOnline, isTrue);
    // The applier pins the instance as the wire owner on start success
    // (di/app_startup.dart, apply step 2 / _swapLiveSession step 4).
    container.read(liveSyncSessionProvider.notifier).state = session;

    // Any watched seam going stale mid-run must not hand back a fresh
    // never-started replacement: pushes and status consumers keep riding
    // the live instance while the original keeps its socket.
    container.invalidate(syncSessionProvider);
    final rebuilt = container.read(syncSessionProvider);
    expect(identical(rebuilt, session), isTrue,
        reason: 'rebuild must hand back the live session, not a fresh orphan');
    expect(rebuilt.isOnline, isTrue);
    await session.stop();
  });

  test(
      'with no live session slotted, an invalidation still rebuilds a fresh '
      'instance (the sanctioned re-pair swap relies on it)', () {
    final container = ProviderContainer(overrides: _fakeSeamOverrides());
    addTearDown(container.dispose);

    final first = container.read(syncSessionProvider);
    container.invalidate(syncSessionProvider);
    final second = container.read(syncSessionProvider);
    expect(identical(first, second), isFalse);
  });
}
