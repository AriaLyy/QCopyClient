// T-37 (AC-T37-W): the last wiring mile — the startup gate boots the real
// resident chain before routing.
//
//   * StartupGate paired branch — awaits the startup bootstrap, applies it
//     (slots + session + broadcast + lifecycle + share entry), then routes
//     to /assistant; unpaired routes to /pairing and activates nothing.
//   * connectionStatusOverrides() — the main shell installs it so the
//     kernel connection-status observable mirrors the live session.
//   * mobilePairingFlowProvider — the shared pairing flow persists the hub
//     address through the real trust store (W6 producer).
//
// Widget seams are faked; the gate, bootstrap, applier and providers under
// test are real.

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/android_keystore.dart';
import 'package:qcopy_app/core/di/app_startup.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/seams/share_progress_feedback.dart';
import 'package:qcopy_app/domain/seams/share_receiver.dart';
import 'package:qcopy_app/core/router/app.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_page.dart';
import 'package:qcopy_app/features/pairing/pairing_providers.dart';
import 'package:qcopy_app/core/router/startup_gate.dart';
import 'package:qcopy_sync/qcopy_sync.dart';
import 'package:qcopy_sync/data/connection/connection_state_machine.dart'
    as conn show ConnectionState;

const _serverChallengeHex =
    '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';

int _msgSeq = 0;

MessageEnvelope _env(MessageType type, MessagePayload payload) =>
    MessageEnvelope(
      proto: 'v1',
      type: type,
      msgId: 'msg-${_msgSeq++}',
      ts: DateTime.now().millisecondsSinceEpoch,
      payload: payload,
    );

// -- Platform doubles --------------------------------------------------------

class _InMemoryBackend implements SecureStorageBackend {
  final Map<String, String> data;

  _InMemoryBackend([Map<String, String>? initial]) : data = {...?initial};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

class _FakeKeystore implements KeyStoreInterface {
  @override
  Future<String> sign(List<int> challenge) async => 'sig=';

  @override
  Future<String> generateKeyPair() async => throw UnimplementedError();

  @override
  Future<String?> getPublicKey() async => throw UnimplementedError();
}

class _FakeFingerprintStore implements FingerprintStore {
  // TOFU first connection: null accepts any presented cert (CERT-A).
  @override
  Future<String?> getFingerprint() async => null;

  @override
  Future<void> setFingerprint(String fingerprint) async {}

  @override
  Future<void> close() async {}
}

class _FakeStore implements LocalStore {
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

class _NoopMdns implements MdnsInterface {
  @override
  Future<List<DiscoveredServer>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      const [];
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
    return const <SharedContent>[];
  }
}

/// Scripted hub wire: AUTH happy path + push ACK.
class _HubTransport implements Transport {
  final StreamController<MessageEnvelope> _incoming =
      StreamController<MessageEnvelope>.broadcast();

  final List<MessageEnvelope> sent = [];

  @override
  TransportStatus status = TransportStatus.idle;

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
    sent.add(msg);
    switch (msg.type) {
      case MessageType.auth:
        _emit(_env(
          MessageType.authChallenge,
          AuthChallengePayload(
            serverChallenge: _serverChallengeHex,
            serverCertPem: 'CERT-A',
            ts: DateTime.now().millisecondsSinceEpoch,
            nonce: 'nonce-1',
          ),
        ));
      case MessageType.authProof:
        _emit(_env(
          MessageType.authOk,
          AuthOkPayload(deviceId: 'device-1', serverTs: 1),
        ));
      case MessageType.pushClip:
        _emit(_env(
          MessageType.ack,
          AckPayload(serverTs: 2, accepted: true, storageKey: 'k'),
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

/// Pumps bounded steps until [condition] holds (never pumpAndSettle — the
/// resident chain keeps timers alive by design).
Future<bool> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxSteps = 100,
}) async {
  for (var i = 0; i < maxSteps; i++) {
    await tester.pump(const Duration(milliseconds: 30));
    if (condition()) return true;
  }
  return condition();
}

Widget _app({
  required List<Override> overrides,
}) {
  return ProviderScope(
    overrides: overrides,
    child: const QCopyApp(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AC-T37-W StartupGate boots the resident chain before routing', () {
    testWidgets('paired device: bootstrap applies, session AUTHs, lands on '
        '/assistant, drains the cold start once', (tester) async {
      final hub = _HubTransport();
      final receiver = _FakeReceiver();
      final clipboard = _RecordingClipboard();

      await tester.pumpWidget(_app(overrides: [
        needsPairingProvider.overrideWith((ref) async => false),
        secureStorageBackendProvider.overrideWithValue(_InMemoryBackend({
          'qcopy.device_id': 'device-1',
          'qcopy.hub_address': '192.168.1.10:8443',
        })),
        localStoreOpenerProvider.overrideWithValue(() async => _FakeStore()),
        syncTransportFactoryProvider.overrideWithValue(() => hub),
        keystoreProvider.overrideWithValue(_FakeKeystore()),
        fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
        clipboardProvider.overrideWithValue(clipboard),
        notificationProvider.overrideWithValue(_FakeNotifications()),
        shareReceiverProvider.overrideWithValue(receiver),
        foregroundShareFeedbackProvider.overrideWithValue(_NoopFeedback()),
        coldStartShareFeedbackProvider.overrideWithValue(_NoopFeedback()),
        // The REST-endpoint self-heal must not touch real mDNS in tests.
        mdnsProvider.overrideWith((ref) => _NoopMdns()),
      ]));

      final reached = await _pumpUntil(
        tester,
        () => hub.sent.any((m) => m.type == MessageType.auth),
      );
      expect(reached, isTrue, reason: 'the session never authenticated');
      await _pumpUntil(
          tester, () => find.byType(AssistantPage).evaluate().isNotEmpty);

      expect(find.byType(AssistantPage), findsOneWidget);
      expect(find.byType(PairingGuidePage), findsNothing);

      final ctx = tester.element(find.byType(QCopyApp));
      final container = ProviderScope.containerOf(ctx);
      expect(container.read(startupAppliedProvider), isTrue);
      expect(container.read(loadedSessionConfigProvider)?.host, '192.168.1.10');
      expect(receiver.coldStartCalls, 1);
      await container.read(syncSessionProvider).stop();
    });

    testWidgets('unpaired device: routes to the pairing guide and activates nothing',
        (tester) async {
      final hub = _HubTransport();
      final receiver = _FakeReceiver();

      await tester.pumpWidget(_app(overrides: [
        needsPairingProvider.overrideWith((ref) async => true),
        secureStorageBackendProvider
            .overrideWithValue(_InMemoryBackend(const {})),
        syncTransportFactoryProvider.overrideWithValue(() => hub),
        shareReceiverProvider.overrideWithValue(receiver),
        // The guide's auto-discovery must not leave the real mDNS plugin's
        // timeout timer pending in the test binding.
        mdnsProvider.overrideWith((ref) => _NoopMdns()),
      ]));
      await _pumpUntil(
          tester, () => find.byType(PairingGuidePage).evaluate().isNotEmpty);
      // Give any (wrongly started) chain a chance to show itself.
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(PairingGuidePage), findsOneWidget);
      expect(hub.sent, isEmpty);
      expect(receiver.coldStartCalls, 0);

      final ctx = tester.element(find.byType(QCopyApp));
      final container = ProviderScope.containerOf(ctx);
      expect(container.read(loadedSessionConfigProvider), isNull);
    });

    testWidgets('a failed bootstrap degrades to /assistant without a crash',
        (tester) async {
      final hub = _HubTransport();

      await tester.pumpWidget(_app(overrides: [
        needsPairingProvider.overrideWith((ref) async => false),
        secureStorageBackendProvider.overrideWithValue(_InMemoryBackend({
          'qcopy.device_id': 'device-1',
          'qcopy.hub_address': '192.168.1.10:8443',
        })),
        localStoreOpenerProvider.overrideWithValue(
          () async => throw StateError('sqlite missing'),
        ),
        syncTransportFactoryProvider.overrideWithValue(() => hub),
        shareReceiverProvider.overrideWithValue(_FakeReceiver()),
      ]));
      await _pumpUntil(
          tester, () => find.byType(AssistantPage).evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(AssistantPage), findsOneWidget);
      expect(hub.sent, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('AC-T37-W connectionStatusOverrides (main shell wiring)', () {
    test('mirrors the live session status into the kernel observable',
        () async {
      final hub = _HubTransport();
      final container = ProviderContainer(overrides: [
        ...connectionStatusOverrides(),
        syncTransportFactoryProvider.overrideWithValue(() => hub),
        keystoreProvider.overrideWithValue(_FakeKeystore()),
        fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
      ]);
      addTearDown(container.dispose);

      container.read(loadedLocalStoreProvider.notifier).state = _FakeStore();
      container.read(loadedSessionConfigProvider.notifier).state =
          const SyncSessionConfig(
        deviceId: 'device-1',
        host: '192.168.1.10',
        port: 8443,
      );

      final statuses = <ConnectionStatus>[];
      // The override exposes the LIVE session stream — subscribe directly.
      container
          .read(connectionStatusStreamProvider)
          .listen(statuses.add);

      await container.read(syncSessionProvider).start();
      for (var i = 0;
          i < 500 && !container.read(syncSessionProvider).isOnline;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(container.read(syncSessionProvider).isOnline, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        statuses.any((s) => s.state == conn.ConnectionState.online),
        isTrue,
      );
      await container.read(syncSessionProvider).stop();
    });
  });

  group('AC-T37-W mobilePairingFlowProvider persists the hub address', () {
    test('the shared flow writes device id + hub address into the trust store',
        () async {
      final backend = _InMemoryBackend();
      final container = ProviderContainer(overrides: [
        secureStorageBackendProvider.overrideWithValue(backend),
        pairingServiceProvider.overrideWithValue(
          PairingService(
            transport: _PairingTransportDouble(),
            spake2: _Spake2Double(),
            keystore: _KeystoreDouble(),
            fingerprintStore: _FingerprintDouble(),
            random: _RandomDouble(),
          ),
        ),
        pairingClockProvider.overrideWithValue(
          () => DateTime.utc(1970, 1, 1, 0, 0, 59),
        ),
      ]);
      addTearDown(container.dispose);

      final flow = container.read(mobilePairingFlowProvider);
      await flow.submitQr(
        'qcopy://pair?host=192.168.1.10&port=8443&pairing_id=pid-1'
        '&totp_secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ'
        '&fp=a1b2c3d4e5f6a7b8&ttl=300&proto=v1',
      );
      await flow.confirmFingerprint();
      await Future<void>.delayed(Duration.zero);

      expect(backend.data['qcopy.device_id'], 'dev-0001');
      // The QR carries the REST pairing port; the session dials the LAN
      // gateway, so that is what gets persisted (contract v1.2.1 §7).
      expect(backend.data['qcopy.hub_address'], '192.168.1.10:9443');
    });
  });
}

// -- Pairing doubles (kernel contracts, no network) --------------------------

class _Spake2SessionDouble implements Spake2Session {
  @override
  List<int> publicKey() => List<int>.filled(32, 7);

  @override
  List<int> finish(List<int> peerPublicKey) => List<int>.filled(32, 9);
}

class _Spake2Double implements Spake2Client {
  @override
  Spake2Session start({required String password, required String pairingId}) =>
      _Spake2SessionDouble();
}

class _PairingTransportDouble implements PairingTransport {
  @override
  void setEndpoint(String host, int port) {}
  @override
  Future<PairingCompleteResponse> complete(
          PairingCompleteRequest request) async =>
      const PairingCompleteResponse(
        deviceId: 'dev-0001',
        serverCertPem: 'cert-pem',
        serverSignature: 'sig',
        pairedAt: 0,
      );

  @override
  Future<PairingHelloResponse> hello(PairingHelloRequest request) async =>
      const PairingHelloResponse(
        serverId: 'srv-0001',
        serverFingerprint: 'a1b2c3d4e5f6a7b8',
        protoVersion: 'v1',
        serverPubkeySpake2Base64: 'AAAA',
      );
}

class _KeystoreDouble implements KeyStoreInterface {
  @override
  Future<String> generateKeyPair() async => 'generated-pubkey';

  @override
  Future<String> sign(List<int> challenge) async => 'signature';

  @override
  Future<String?> getPublicKey() async => 'generated-pubkey';
}

class _FingerprintDouble implements FingerprintStore {
  @override
  Future<String?> getFingerprint() async => null;

  @override
  Future<void> setFingerprint(String fingerprint) async {}

  @override
  Future<void> close() async {}
}

class _RandomDouble implements Random {
  @override
  int nextInt(int max) => 7;

  @override
  double nextDouble() => 0.5;

  @override
  bool nextBool() => true;
}
