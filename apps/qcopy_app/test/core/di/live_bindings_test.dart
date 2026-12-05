// T-37 (AC-T37-W2 / AC-T37-W4): live-session provider bindings.
//
//   * pinChannelProvider — PIN control envelopes go through the REAL session
//     raw send (MobileSyncSession.sendEnvelope); offline toggles throw so
//     PinItem degrades to channelFailed (state unchanged).
//   * assistantResyncProvider — pull-to-refresh replays through the REAL
//     session resync (offline → unsuccessful result, never a throw).
//   * mobileDownloadDepsProvider — lazy-download collaborators resolve from
//     the live transport + session config; offline resolution throws (the
//     service maps that to a retryable NETWORK_ERROR).
//   * mobileDownloadCacheBaseDirProvider — A13 fixed sandbox root via
//     path_provider (fake platform in this test).
//
// The wire and platform seams are faked; the providers under test are real.

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

const _serverChallengeHex =
    '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
const _signature = 'c2lnLWJhc2U2NC1zaWduYXR1cmU=';

int _msgSeq = 0;

/// A reply passes the request's [ts]: the hub echoes it (protocol addendum
/// §1) and the kernel's push use case claims its reply by it.
MessageEnvelope _env(MessageType type, MessagePayload payload, {int? ts}) =>
    MessageEnvelope(
      proto: 'v1',
      type: type,
      msgId: 'msg-${_msgSeq++}',
      ts: ts ?? DateTime.now().millisecondsSinceEpoch,
      payload: payload,
    );

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 750 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(condition(), isTrue, reason: 'condition never became true');
}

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

class _FakeLocalStore implements LocalStore {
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

/// Scripted hub: AUTH happy path, push ACK, SYNC_BATCH answer, test-emission.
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
          ts: msg.ts,
        ));
      case MessageType.sync:
        emit(_env(
          MessageType.syncBatch,
          SyncBatchPayload(
            records: const [
              {
                'record_id': 'r1',
                'type': 'text',
              },
            ],
            hasMore: false,
            nextCursor: 5000,
          ),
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

class _LiveHarness {
  _LiveHarness() {
    container = ProviderContainer(overrides: [
      syncTransportFactoryProvider.overrideWithValue(() => hub),
      keystoreProvider.overrideWithValue(_FakeKeystore()),
      fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
    ]);
  }

  late final _HubTransport hub = _HubTransport();
  late final ProviderContainer container;

  /// Feeds the slots (mirrors StartupApplier step 1) without activating the
  /// share entry — these tests target the assistant/download seams only.
  void loadConfig() {
    container.read(loadedLocalStoreProvider.notifier).state = _FakeLocalStore();
    container.read(loadedSessionConfigProvider.notifier).state =
        const SyncSessionConfig(
      deviceId: 'device-1',
      host: '192.168.1.10',
      port: 8443,
    );
  }

  Future<void> dispose() async {
    await container.read(syncSessionProvider).stop();
    container.dispose();
  }
}

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AC-T37-W2 pinChannelProvider (live session raw send)', () {
    test('routes a PIN envelope through the authenticated channel', () async {
      final h = _LiveHarness()..loadConfig();
      addTearDown(h.dispose);
      await h.container.read(syncSessionProvider).start();
      await _until(() => h.container.read(syncSessionProvider).isOnline);

      final channel = h.container.read(pinChannelProvider);
      await channel.send(_env(
        MessageType.pin,
        PinPayload(recordId: 'rec-1', pinned: true),
      ));

      expect(
        h.hub.sent.where((m) => m.type == MessageType.pin),
        hasLength(1),
      );
    });

    test('throws offline while no channel is established', () async {
      final h = _LiveHarness()..loadConfig();
      addTearDown(h.dispose);

      final channel = h.container.read(pinChannelProvider);
      await expectLater(
        channel.send(_env(
          MessageType.pin,
          PinPayload(recordId: 'rec-1', pinned: true),
        )),
        throwsA(isA<PushClipException>()),
      );
      expect(
        h.hub.sent.where((m) => m.type == MessageType.pin),
        isEmpty,
      );
    });
  });

  group('AC-T37-W2 assistantResyncProvider (pull-to-refresh replay)', () {
    test('delegates to the live session resync (online → success)', () async {
      final h = _LiveHarness()..loadConfig();
      addTearDown(h.dispose);
      await h.container.read(syncSessionProvider).start();
      await _until(() => h.container.read(syncSessionProvider).isOnline);

      final resync = h.container.read(assistantResyncProvider);
      final result = await resync();

      expect(result.success, isTrue);
      expect(result.records, isNotEmpty);
    });

    test('offline resync returns an unsuccessful result, never throws',
        () async {
      final h = _LiveHarness()..loadConfig();
      addTearDown(h.dispose);

      final result = await h.container.read(assistantResyncProvider)();

      expect(result.success, isFalse);
    });
  });

  group('AC-T37-W4 mobileDownloadDepsProvider', () {
    test('resolves the live transport + REST collaborators when online',
        () async {
      final h = _LiveHarness()..loadConfig();
      addTearDown(h.dispose);
      await h.container.read(syncSessionProvider).start();
      await _until(() => h.container.read(syncSessionProvider).isOnline);

      final deps = h.container.read(mobileDownloadDepsProvider);

      expect(deps.transport, same(h.hub));
      expect(deps.signer, isA<RestSigner>());
      expect(deps.baseRestUri, Uri(scheme: 'https', host: '192.168.1.10', port: 8443));
      expect(deps.http, same(h.container.read(shareFileHttpProvider)));
    });

    test('throws while offline (retryable NETWORK_ERROR degradation)',
        () async {
      final h = _LiveHarness()..loadConfig();
      addTearDown(h.dispose);

      expect(
        () => h.container.read(mobileDownloadDepsProvider),
        throwsStateError,
      );
    });
  });

  group('AC-T37-W4 mobileDownloadCacheBaseDirProvider (A13 sandbox root)',
      () {
    test('resolves the app documents directory through path_provider',
        () async {
      final previous = PathProviderPlatform.instance;
      final fake =
          _FakePathProvider('/data/user/0/dev.qcopy.qcopy_mobile/files');
      PathProviderPlatform.instance = fake;
      addTearDown(() => PathProviderPlatform.instance = previous);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final dir = await container.read(mobileDownloadCacheBaseDirProvider)();

      expect(dir.path, '/data/user/0/dev.qcopy.qcopy_mobile/files');
    });
  });

  group('connectionDetailProvider (T-37 derivation)', () {
    test('unpaired — config slot empty → every fact unknown', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final detail = container.read(connectionDetailProvider);

      expect(detail.hubAddress, isNull);
      expect(detail.deviceId, isNull);
      expect(detail.queuedCount, isNull);
    });

    test('paired — hub host:port + device id + live queue depth', () {
      final h = _LiveHarness()..loadConfig();
      addTearDown(h.dispose);

      final detail = h.container.read(connectionDetailProvider);

      expect(detail.hubAddress, '192.168.1.10:8443');
      expect(detail.deviceId, 'device-1');
      expect(detail.queuedCount, 0);
    });

    test('paired but local store missing → config facts, no queue count', () {
      final container = ProviderContainer(overrides: [
        keystoreProvider.overrideWithValue(_FakeKeystore()),
        fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
      ]);
      addTearDown(container.dispose);
      container.read(loadedSessionConfigProvider.notifier).state =
          const SyncSessionConfig(
        deviceId: 'device-1',
        host: '192.168.1.10',
        port: 8443,
      );

      final detail = container.read(connectionDetailProvider);

      expect(detail.hubAddress, '192.168.1.10:8443');
      expect(detail.deviceId, 'device-1');
      expect(detail.queuedCount, isNull);
    });
  });
}
