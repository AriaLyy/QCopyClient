// T-37 (AC-T37-W): DI wiring tests for the startup applier + session slots.
//
// Seams under test:
//   * syncSessionConfigProvider / syncLocalStoreProvider — degrade with a
//     StateError while unloaded (the pre-wiring placeholder behaviour is
//     preserved for every consumer that resolves before pairing).
//   * StartupApplier — feeds the slots from a paired bootstrap result and
//     activates the resident service chain (session connect loop, broadcast
//     receive pipeline, share entry incl. the cold-start drain).
//   * Progressive degradation — an unpaired result activates nothing.
//   * Idempotence — a second apply never re-drains the cold-start share.
//
// The full-chain test runs the REAL providers (only the platform seams and
// the wire are faked): a paired bootstrap must end with an authenticated
// session, a resident broadcast pipeline that writes an inbound BROADCAST_CLIP
// to the (faked) clipboard, and exactly one cold-start share drained.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/di/app_startup.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/di/share_providers.dart';
import 'package:qcopy_mobile/di/sync_providers.dart';
import 'package:qcopy_mobile/domain/seams/share_progress_feedback.dart';
import 'package:qcopy_mobile/domain/seams/share_receiver.dart';
import 'package:qcopy_mobile/services/app_startup.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

const _serverChallengeHex =
    '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
const _signature = 'c2lnLWJhc2U2NC1zaWduYXR1cmU=';

int _msgSeq = 0;

MessageEnvelope _env(MessageType type, MessagePayload payload) =>
    MessageEnvelope(
      proto: 'v1',
      type: type,
      msgId: 'msg-${_msgSeq++}',
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: payload,
    );

Future<void> _pump([int rounds = 40]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 750 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(condition(), isTrue, reason: 'condition never became true');
}

// ---------------------------------------------------------------------------
// Fakes (platform seams + the wire only)
// ---------------------------------------------------------------------------

class _FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => _signature;

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

class _FakeFingerprintStore implements FingerprintStore {
  @override
  Future<String?> getFingerprint() async => null;

  @override
  Future<void> setFingerprint(String fingerprint) async {}

  @override
  Future<void> close() async {}
}

class _RecordingClipboard implements ClipboardInterface {
  final List<String> writes = [];

  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();

  @override
  void writeText(String text) => writes.add(text);

  @override
  Stream<int> get changeCount => const Stream<int>.empty();
}

class _FakeNotifications implements NotificationInterface {
  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  }) async {}

  @override
  Future<void> cancelAll() async {}
}

class _NoopFeedback implements ShareProgressFeedback {
  @override
  void showProgress(String title, double? fraction) {}

  @override
  void complete(String summary) {}

  @override
  void fail(String reason, {required void Function() onRetry}) {}
}

class _FakeReceiver implements ShareReceiver {
  int coldStartCalls = 0;

  @override
  Stream<SharedContent> get shared => const Stream<SharedContent>.empty();

  @override
  Future<List<SharedContent>> consumeColdStart() async {
    coldStartCalls++;
    return coldStartCalls == 1
        ? [const SharedText('boot share')]
        : const <SharedContent>[];
  }
}

/// Scripted hub wire: AUTH happy path + push ACK + PONG + test-controlled
/// inbound emission.
class _HubTransport implements Transport {
  final StreamController<MessageEnvelope> _incoming =
      StreamController<MessageEnvelope>.broadcast();

  final List<MessageEnvelope> sent = [];

  @override
  TransportStatus status = TransportStatus.idle;

  void emit(MessageEnvelope msg) => scheduleMicrotask(() {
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
    sent.add(msg);
    switch (msg.type) {
      case MessageType.auth:
        emit(_env(
          MessageType.authChallenge,
          AuthChallengePayload(
            serverChallenge: _serverChallengeHex,
            serverCertPem: 'CERT-A',
            ts: DateTime.now().millisecondsSinceEpoch,
            nonce: 'nonce-1',
          ),
        ));
      case MessageType.authProof:
        emit(_env(
          MessageType.authOk,
          AuthOkPayload(deviceId: 'device-1', serverTs: 1),
        ));
      case MessageType.pushClip:
        emit(_env(
          MessageType.ack,
          AckPayload(serverTs: 2, accepted: true, storageKey: 'k'),
        ));
      case MessageType.ping:
        emit(_env(MessageType.pong, const PingPongPayload()));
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

ProviderContainer _wiredContainer({
  required _HubTransport hub,
  required _FakeReceiver receiver,
  required _RecordingClipboard clipboard,
}) {
  return ProviderContainer(overrides: [
    syncTransportFactoryProvider.overrideWithValue(() => hub),
    keystoreProvider.overrideWithValue(_FakeKeystore()),
    fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
    clipboardProvider.overrideWithValue(clipboard),
    notificationProvider.overrideWithValue(_FakeNotifications()),
    shareReceiverProvider.overrideWithValue(receiver),
    foregroundShareFeedbackProvider.overrideWithValue(_NoopFeedback()),
    coldStartShareFeedbackProvider.overrideWithValue(_NoopFeedback()),
  ]);
}

/// A coordinator stub returning the given result without touching storage.
const _pairedResult = AppStartupResult.paired(
  AppStartupCredentials(deviceId: 'device-1', host: '192.168.1.10', port: 8443),
  _StoreStub(),
);

/// LocalStore stand-in for the const paired fixture.
class _StoreStub implements LocalStore {
  const _StoreStub();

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AC-T37-W unloaded degradation (placeholder behaviour preserved)', () {
    test('syncSessionConfigProvider throws StateError before the bootstrap',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(syncSessionConfigProvider),
        throwsStateError,
      );
    });

    test('syncLocalStoreProvider throws StateError before the bootstrap', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(syncLocalStoreProvider),
        throwsStateError,
      );
    });
  });

  group('AC-T37-W StartupApplier', () {
    test('an unpaired result activates nothing (progressive degradation)',
        () async {
      final hub = _HubTransport();
      final receiver = _FakeReceiver();
      final clipboard = _RecordingClipboard();
      final container =
          _wiredContainer(hub: hub, receiver: receiver, clipboard: clipboard);
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read);
      await applier.apply(const AppStartupResult.unpaired());
      await _pump();

      expect(container.read(loadedSessionConfigProvider), isNull);
      expect(container.read(loadedLocalStoreProvider), isNull);
      expect(receiver.coldStartCalls, 0);
      expect(hub.status, TransportStatus.idle,
          reason: 'the session connect loop must never start unpaired');
    });

    test('a paired bootstrap activates the full resident chain', () async {
      final hub = _HubTransport();
      final receiver = _FakeReceiver();
      final clipboard = _RecordingClipboard();
      final container =
          _wiredContainer(hub: hub, receiver: receiver, clipboard: clipboard);
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read);
      await applier.apply(_pairedResult);

      // Slots: config + store visible through the session seams.
      expect(
        container.read(syncSessionConfigProvider).deviceId,
        'device-1',
      );
      expect(container.read(syncLocalStoreProvider), isA<LocalStore>());

      // Session: authenticated against the scripted hub.
      await _until(() => container.read(syncSessionProvider).isOnline);

      // Share entry: exactly one cold-start share drained and pushed.
      expect(receiver.coldStartCalls, 1);
      await _until(() => hub.sent
          .any((m) => m.type == MessageType.pushClip));

      // Broadcast pipeline: resident and writing inbound clips to the
      // clipboard.
      hub.emit(_env(
        MessageType.broadcastClip,
        BroadcastClipPayload(
          type: ClipType.text,
          body: const ClipBody(text: 'hello-broadcast'),
          sourceDevice: 'desktop-1',
          sourceApp: 'qcopy-desktop',
          clientTs: 1700000000000,
          serverTs: 1700000000001,
          recordId: 'rec-text',
        ),
      ));
      await _until(() => clipboard.writes.contains('hello-broadcast'));

      await container.read(syncSessionProvider).stop();
    });

    test('a second apply is a no-op (cold start drained exactly once)',
        () async {
      final hub = _HubTransport();
      final receiver = _FakeReceiver();
      final clipboard = _RecordingClipboard();
      final container =
          _wiredContainer(hub: hub, receiver: receiver, clipboard: clipboard);
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read);
      await applier.apply(_pairedResult);
      await applier.apply(_pairedResult);
      await _pump();

      expect(receiver.coldStartCalls, 1);
    });
  });
}
