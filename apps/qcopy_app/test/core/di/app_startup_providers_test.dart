// T-37 (AC-T37-W): DI wiring tests for the startup applier + session slots.
//
// Seams under test:
//   * syncSessionConfigProvider / syncLocalStoreProvider — degrade with a
//     StateError while unloaded (the pre-wiring placeholder behaviour is
//     preserved for every consumer that resolves before pairing).
//   * StartupApplier — feeds the slots from a paired bootstrap result and
//     activates the resident service chain (session connect loop, broadcast
//     receive pipeline, share entry incl. the cold-start drain).
//   * Progressive degradation — an unpaired result activates nothing
//     pairing-derived (session / receipts); the LOCAL desktop surfaces
//     (tray / hotkey) arm even unpaired so a hidden window stays reachable.
//   * Idempotence — a second apply never re-drains the cold-start share.
//
// The full-chain test runs the REAL providers (only the platform seams and
// the wire are faked): a paired bootstrap must end with an authenticated
// session, a resident broadcast pipeline that writes an inbound BROADCAST_CLIP
// to the (faked) clipboard, and exactly one cold-start share drained.

import 'package:qcopy_app/platform/secure_storage_backend.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/app_startup.dart';
import 'package:qcopy_app/core/di/desktop_outbound.dart'
    as desktop_outbound;
import 'package:qcopy_app/core/di/desktop_providers.dart' as desktop_di;
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/platform/discovery/local_network_access.dart';
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/domain/seams/share_progress_feedback.dart';
import 'package:qcopy_app/domain/seams/share_receiver.dart';
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart'
    show searchHotkeyAccelerator, searchHotkeySetting;
import 'package:qcopy_app/services/app_startup.dart';
import 'package:qcopy_app/services/broadcast_handler.dart';
import 'package:qcopy_app/services/search_hotkey.dart';
import 'package:qcopy_app/services/sync_session.dart'
    show MobileSyncSession, SessionEvent, SessionRevoked;
import 'package:qcopy_app/services/tray_l10n.dart';
import 'package:qcopy_app/services/window_preferences.dart';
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

/// Waits until [read] produces a value satisfying [ok].
///
/// The ACK → cursor write crosses into sqflite's background IO — real async
/// work whose latency moves with machine load, so a fixed _pump() round count
/// flaked (2026-12-10: getCursor() read null under load with everything else
/// green). Wait on the persisted value instead.
Future<void> _untilValue<T>(
  Future<T> Function() read,
  bool Function(T value) ok,
) async {
  for (var i = 0; i < 750; i++) {
    if (ok(await read())) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(ok(await read()), isTrue, reason: 'value never reached expectation');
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

/// NotificationInterface double that records every notifyFile call (the
/// desktop broadcast handler's receipt surface).
class _RecordingNotifications implements NotificationInterface {
  final List<Map<String, Object?>> calls = [];

  @override
  Future<void> notifyFile({
    required String title,
    required String body,
    String? storageKey,
  }) async {
    calls.add({'title': title, 'body': body, 'storageKey': storageKey});
  }

  @override
  Future<void> cancelAll() async {}
}

/// TrayInterface double: records the rendered surfaces, touches no channels.
class _FakeTray implements TrayInterface {
  final List<TrayState> states = [];
  final List<String> tooltips = [];
  final List<List<TrayMenuItem>> menus = [];

  @override
  Future<void> init() async {}

  @override
  Future<void> setState(TrayState state) async => states.add(state);

  @override
  Future<void> setTooltip(String tooltip) async => tooltips.add(tooltip);

  @override
  Future<void> setMenu(List<TrayMenuItem> items) async => menus.add(items);

  @override
  void setMenuActionHandler(void Function(String action)? handler) {}

  @override
  Future<void> dispose() async {}
}

/// A tray whose `init()` never completes — the shape of the 2026-12 field
/// report, where the tray step stalled without throwing.
class _StuckTray extends _FakeTray {
  @override
  Future<void> init() async => Completer<void>().future;
}

/// Preferences double carrying only the persisted search shortcut — it is all
/// the startup arm reads off it, and real file IO deadlocks the test zone.
class _SearchPrefs extends WindowPreferences {
  _SearchPrefs(this.search) : super(resolveBaseDir: _noIo);

  static Future<Directory> _noIo() async =>
      throw UnsupportedError('memory prefs do no IO');

  final String? search;

  @override
  Future<String?> loadSearchHotkey() async => search;

  @override
  Future<void> saveSearchHotkey(String? accelerator) async {}
}

/// HotkeyInterface double: records registrations, keeps triggers callable.
class _FakeHotkey implements HotkeyInterface {
  final List<String> registered = [];
  final Map<String, void Function()> _triggers = {};

  /// Fires the callback of [accelerator], defaulting to the FIRST
  /// registration — the popup hotkey the startup path arms first.
  void trigger([String? accelerator]) =>
      (_triggers[accelerator] ??
          (registered.isEmpty ? null : _triggers[registered.first]))
          ?.call();

  @override
  Future<void> register(
      String accelerator, HotkeyTriggerCallback onTrigger) async {
    registered.add(accelerator);
    _triggers[accelerator] = onTrigger;
  }

  @override
  Future<void> unregisterAll() async {
    registered.clear();
    _triggers.clear();
  }
}

/// Scripted seams for [desktop_di.desktopBroadcastHandlerProvider].
class _DesktopReceipts {
  final incoming = StreamController<MessageEnvelope>.broadcast();
  final clipboard = _RecordingClipboard();
  final notification = _RecordingNotifications();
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
  StreamController<MessageEnvelope> _incoming =
      StreamController<MessageEnvelope>.broadcast();

  final List<MessageEnvelope> sent = [];

  @override
  TransportStatus status = TransportStatus.idle;

  void emit(MessageEnvelope msg) => scheduleMicrotask(() {
        if (!_incoming.isClosed) _incoming.add(msg);
      });

  @override
  Future<void> connect(Uri uri) async {
    // The session treats transports as one-shot and dials a fresh one per
    // attempt; this shared scripted hub must therefore accept re-dials after
    // a close — the re-pair re-arm stops the OLD session (whose teardown
    // seals the shared incoming stream) and starts the rebuilt session on
    // the same factory.
    if (_incoming.isClosed) {
      _incoming = StreamController<MessageEnvelope>.broadcast();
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
  SecureStorageBackend? backend,
  _FakeTray? tray,
  _FakeHotkey? hotkey,
  SearchHotkeyController? searchHotkey,
  _DesktopReceipts? desktopReceipts,
  Future<LocalStore> Function()? openLocalStore,
  LocalNetworkAccess? lanAccess,
}) {
  final desktopSurfaces = desktopReceipts ?? _DesktopReceipts();
  return ProviderContainer(overrides: [
    syncTransportFactoryProvider.overrideWithValue(() => hub),
    keystoreProvider.overrideWithValue(_FakeKeystore()),
    fingerprintStoreProvider.overrideWithValue(_FakeFingerprintStore()),
    clipboardProvider.overrideWithValue(clipboard),
    // The unpaired local-first arm opens the store through this seam; the
    // stub keeps the test off the real sqlite path unless overridden.
    localStoreOpenerProvider.overrideWith(
      (ref) => openLocalStore ?? () async => _StoreStub(),
    ),
    notificationProvider.overrideWithValue(_FakeNotifications()),
    shareReceiverProvider.overrideWithValue(receiver),
    foregroundShareFeedbackProvider.overrideWithValue(_NoopFeedback()),
    coldStartShareFeedbackProvider.overrideWithValue(_NoopFeedback()),
    // Desktop resident-surface seams (steps 3b-3e): fakes keep the applier's
    // desktop arm off the platform channels in every test below. The l10n
    // bundle is fixture-loaded so the real tray controller stays
    // host-locale-independent.
    desktop_di.trayL10nProvider.overrideWith((ref) => TrayL10n.fixtures()),
    desktop_di.trayProvider.overrideWithValue(tray ?? _FakeTray()),
    desktop_di.hotkeyProvider.overrideWithValue(hotkey ?? _FakeHotkey()),
    if (searchHotkey != null)
      desktop_di.searchHotkeyControllerProvider.overrideWithValue(searchHotkey),
    desktop_di.desktopBroadcastHandlerProvider.overrideWith((ref) {
      final handler = BroadcastHandler(
        incoming: desktopSurfaces.incoming.stream,
        clipboard: desktopSurfaces.clipboard,
        notification: desktopSurfaces.notification,
        dedupGuard: DedupGuard(),
        hasher: const Sha256Hasher(),
      );
      ref.onDispose(handler.stop);
      return handler;
    }),
    if (backend != null) secureStorageBackendProvider.overrideWithValue(backend),
    if (lanAccess != null) localNetworkAccessProvider.overrideWithValue(lanAccess),
  ]);
}

/// Scriptable [LocalNetworkAccess] for the startup LAN gate tests.
///
/// [statuses] is the queue [status] answers from (last one repeats);
/// [requestGrants] decides what a [request] call grants afterwards.
class _ScriptedLanAccess implements LocalNetworkAccess {
  _ScriptedLanAccess(List<LanAccess> statuses, {this.requestGrants = false})
      : _statuses = statuses;

  final List<LanAccess> _statuses;
  bool requestGrants;
  bool requested = false;

  @override
  String get id => 'scripted';

  @override
  Future<LanAccess> status() async {
    if (_statuses.length > 1) return _statuses.removeAt(0);
    return _statuses.single;
  }

  @override
  Future<LanAccess> request() async {
    requested = true;
    if (requestGrants) {
      _statuses
        ..clear()
        ..add(LanAccess.granted);
      return LanAccess.granted;
    }
    return _statuses.single;
  }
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
    test(
        'an unpaired result arms the desktop local-first chain, session '
        'stays silent (桌面端允许未配对)', () async {
      final hub = _HubTransport();
      final receiver = _FakeReceiver();
      final clipboard = _RecordingClipboard();
      final tray = _FakeTray();
      final hotkey = _FakeHotkey();
      final receipts = _DesktopReceipts();
      final container = _wiredContainer(
        hub: hub,
        receiver: receiver,
        clipboard: clipboard,
        tray: tray,
        hotkey: hotkey,
        desktopReceipts: receipts,
      );
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read);
      await applier.apply(const AppStartupResult.unpaired());
      await _pump();

      // Local-first arm: the store opened and the watcher is capturing —
      // copies land in the local history + shared offline queue and upload
      // once pairing completes.
      expect(container.read(loadedLocalStoreProvider), isA<LocalStore>());
      expect(
          container
              .read(desktop_outbound.desktopClipboardWatcherProvider)
              .isRunning,
          isTrue,
          reason: 'unpaired captures must land in the local-first chain');
      // The pairing-derived chain stays silent.
      expect(container.read(loadedSessionConfigProvider), isNull);
      expect(receiver.coldStartCalls, 0);
      expect(hub.status, TransportStatus.idle,
          reason: 'the session connect loop must never start unpaired');
      // Tray + hotkey are LOCAL surfaces (restore / quit / summon): they arm
      // unpaired too, or a hidden window is an unreachable ghost process —
      // exactly the 「点 X 后找不回应用」 symptom (2026-11 user report).
      expect(tray.states, isNotEmpty, reason: 'tray must arm even unpaired');
      expect(tray.states.first, TrayState.offline);
      expect(hotkey.registered, isNotEmpty,
          reason: 'the summon hotkey must arm even unpaired');
      expect(
          container.read(desktop_di.desktopBroadcastHandlerProvider).isRunning,
          isFalse,
          reason: 'desktop receipts must stay unarmed unpaired');
    });

    test('mobile apply parks the session on ACCESS_LOCAL_NETWORK (2026-12-06 '
        'Android 17 field case)', () async {
      // Field case: an enforcing device reports the permission NOT granted
      // while the app believed itself allowed — the old code started the
      // connect loop anyway and it spun on connect timeouts forever. The
      // gate must ask once and only start the loop on a grant; a refusal
      // leaves the transport idle (nothing to reconnect against).
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final hub = _HubTransport();
      final lan = _ScriptedLanAccess([LanAccess.denied]);
      final container = _wiredContainer(
        hub: hub,
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        lanAccess: lan,
      );
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read, isDesktopHost: false);
      await applier.apply(_pairedResult);
      await _pump();

      expect(lan.requested, isTrue, reason: 'a denied-but-askable gate asks');
      expect(hub.status, TransportStatus.idle,
          reason: 'no LAN permission — the connect loop must not dial');
      expect(container.read(syncSessionProvider).isOnline, isFalse);
    });

    test('mobile apply recovers in-place when the LAN prompt is granted',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final hub = _HubTransport();
      final lan = _ScriptedLanAccess([LanAccess.denied], requestGrants: true);
      final container = _wiredContainer(
        hub: hub,
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        lanAccess: lan,
      );
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read, isDesktopHost: false);
      await applier.apply(_pairedResult);

      await _until(() => container.read(syncSessionProvider).isOnline);
      expect(lan.requested, isTrue);
    });

    test('a granted LAN arm starts the loop without prompting', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final hub = _HubTransport();
      final lan = _ScriptedLanAccess([LanAccess.granted]);
      final container = _wiredContainer(
        hub: hub,
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        lanAccess: lan,
      );
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read, isDesktopHost: false);
      await applier.apply(_pairedResult);

      await _until(() => container.read(syncSessionProvider).isOnline);
      expect(lan.requested, isFalse,
          reason: 'status granted — request() must never fire');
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

  group('rearmAfterPairing (2026-11-28 re-pair fix)', () {
    /// Writes fresh pairing trust into the backend the way the guide does.
    Future<void> writeTrust(
      _InMemorySecureBackend backend, {
      String deviceId = 'device-2',
      String hubAddress = '192.168.1.99:9443',
      String? restAddress = 'http://192.168.1.99:8080',
    }) async {
      await backend.write('qcopy.device_id', deviceId);
      await backend.write('qcopy.hub_address', hubAddress);
      await backend.write('qcopy.server_cert_pem', _kCertPem);
      if (restAddress != null) {
        await backend.write('qcopy.hub_rest_address', restAddress);
      }
    }

    test(
        'an already-live chain swaps the session over to the fresh trust '
        'material (设置页重新配对)', () async {
      final backend = _InMemorySecureBackend();
      final container = _wiredContainer(
        hub: _HubTransport(),
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        backend: backend,
      );
      addTearDown(container.dispose);

      // First activation, exactly as the startup gate does it.
      final applier = StartupApplier(read: container.read);
      await applier.apply(_pairedResult);
      await _until(() => container.read(syncSessionProvider).isOnline);

      // The guide just persisted NEW trust material: a re-issued device id on
      // a different hub endpoint. The IP-literal REST record keeps the test
      // off real sockets (only non-IP hosts dial-resolve).
      await writeTrust(backend);

      await applier.rearmAfterPairing();

      // Config slot swapped to the fresh material.
      final config = container.read(syncSessionConfigProvider);
      expect(config.deviceId, 'device-2');
      expect(config.host, '192.168.1.99');
      expect(config.port, 9443);
      expect(config.restEndpoint.scheme, 'http');
      expect(config.restEndpoint.port, 8080);
      // The TLS pin slot took the freshly persisted certificate.
      expect(container.read(loadedTlsPinningProvider), isNotNull);
      // The rebuilt session dials and authenticates against the scripted hub.
      await _until(() => container.read(syncSessionProvider).isOnline);
    });

    test('missing/unparsable trust material keeps the live session as-is',
        () async {
      final backend = _InMemorySecureBackend();
      final container = _wiredContainer(
        hub: _HubTransport(),
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        backend: backend,
      );
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read);
      await applier.apply(_pairedResult);
      await _until(() => container.read(syncSessionProvider).isOnline);
      final sessionBefore = container.read(syncSessionProvider);

      // Nothing persisted by the guide (or an unparsable address) — the
      // conservative no-op must not stop or rebuild the working session.
      await backend.write('qcopy.hub_address', 'not-a-host-port');

      await applier.rearmAfterPairing();

      final config = container.read(syncSessionConfigProvider);
      expect(config.deviceId, 'device-1');
      expect(config.host, '192.168.1.10');
      expect(container.read(syncSessionProvider), same(sessionBefore));
      expect(container.read(syncSessionProvider).isOnline, isTrue);
    });

    test(
        'a never-activated chain runs the full first activation (field case: '
        'the gate never re-ran after the first pairing)', () async {
      final backend = _InMemorySecureBackend();
      final container = _wiredContainer(
        hub: _HubTransport(),
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        backend: backend,
      );
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read);
      // The unpaired local-first arm ran at boot; the gate never re-applied
      // after pairing (the field log's silent-pop branch).
      await applier.apply(const AppStartupResult.unpaired());
      expect(container.read(loadedSessionConfigProvider), isNull);

      await writeTrust(backend);
      await applier.rearmAfterPairing();
      await _pump();

      expect(container.read(startupActivatedProvider), isTrue);
      expect(container.read(syncSessionConfigProvider).deviceId, 'device-2');
      await _until(() => container.read(syncSessionProvider).isOnline);
    });

    /// Pairs the container, then has the hub KICK the live session — the
    /// gateway's reaction to 加入黑名单. Returns the parked session.
    Future<MobileSyncSession> kickedSession(
      ProviderContainer container,
      StartupApplier applier,
      _HubTransport hub,
    ) async {
      await applier.apply(_pairedResult);
      await _until(() => container.read(syncSessionProvider).isOnline);
      final live = container.read(syncSessionProvider);

      hub.emit(_env(MessageType.kicked, const KickedPayload(reason: 'revoked')));
      await _until(() => !live.isOnline);
      return live;
    }

    test(
        'rearmSession revives a KICKED session from UNCHANGED trust — the '
        'unblacklist → 重试连接 contract (2026-11-29)', () async {
      // A blacklist never touches what the device persisted: same device id,
      // same hub. Once the admin lifts it, nothing needs re-pairing — only
      // the parked session has to go.
      final backend = _InMemorySecureBackend();
      await backend.write('qcopy.device_id', 'device-1');
      await backend.write('qcopy.hub_address', '192.168.1.10:8443');
      final hub = _HubTransport();
      final container = _wiredContainer(
        hub: hub,
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        backend: backend,
      );
      addTearDown(container.dispose);
      final applier = StartupApplier(read: container.read, isDesktopHost: false);

      final parked = await kickedSession(container, applier, hub);
      // The parked session cannot restart itself: start() is refused while
      // the machine sits in needsPairing.
      await parked.start();
      expect(parked.isOnline, isFalse);

      await applier.rearmSession();
      await _pump();

      expect(container.read(syncSessionProvider), isNot(same(parked)),
          reason: 'a machine parked in needsPairing has no way back — the '
              'session must be rebuilt');
      expect(container.read(syncSessionConfigProvider).deviceId, 'device-1',
          reason: 'the same identity comes back; no re-pair happened');
      expect(await backend.read('qcopy.device_id'), 'device-1',
          reason: 'a retry must never clear the persisted trust');
      await _until(() => container.read(syncSessionProvider).isOnline);
    });

    test(
        'rebuilding the session replays the last SessionRevoked inside a '
        'loading state (why the router ignores loading replays)', () async {
      // Characterisation of Riverpod 2.6.1: a StreamProvider that rebuilds
      // after a dependency change hands its listeners the PREVIOUS value in
      // the new loading state. The app shell routes on this stream, so the
      // replay is what bounced a re-armed device back to /revoked. If this
      // ever fails, the loading guard in revokedRedirectFor is obsolete.
      final backend = _InMemorySecureBackend();
      await backend.write('qcopy.device_id', 'device-1');
      await backend.write('qcopy.hub_address', '192.168.1.10:8443');
      final hub = _HubTransport();
      final container = _wiredContainer(
        hub: hub,
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        backend: backend,
      );
      addTearDown(container.dispose);
      final applier = StartupApplier(read: container.read, isDesktopHost: false);

      final seen = <AsyncValue<SessionEvent>>[];
      final subscription = container.listen(
        sessionEventsProvider,
        (_, next) => seen.add(next),
      );
      addTearDown(subscription.close);

      await kickedSession(container, applier, hub);
      await _pump();
      // The kick itself is a real verdict.
      expect(
        seen.any((s) => !s.isLoading && s.valueOrNull is SessionRevoked),
        isTrue,
        reason: 'precondition: the KICKED verdict reached the stream',
      );

      await applier.rearmAfterPairing();
      await _pump();

      expect(
        seen.any((s) => s.isLoading && s.valueOrNull is SessionRevoked),
        isTrue,
        reason: 'the rebuild replays the stale verdict while loading',
      );
    });
  });

  group('AC-T37-W7 StartupApplier loads the TLS pinning slot', () {
    Future<ProviderContainer> appliedWithCert(String? pem) async {
      final backend = _InMemorySecureBackend();
      if (pem != null) {
        await backend.write('qcopy.server_cert_pem', pem);
      }
      final container = _wiredContainer(
        hub: _HubTransport(),
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        backend: backend,
      );
      final applier = StartupApplier(read: container.read);
      await applier.apply(_pairedResult);
      await _pump();
      return container;
    }

    test('a stored certificate populates the pinning slot', () async {
      final container = await appliedWithCert(_kCertPem);
      addTearDown(container.dispose);

      expect(container.read(loadedTlsPinningProvider), isNotNull);
    });

    test('a corrupt stored certificate degrades to no pinning', () async {
      final container = await appliedWithCert('garbage-not-a-pem');
      addTearDown(container.dispose);

      expect(container.read(loadedTlsPinningProvider), isNull);
    });

    test('a paired device without a stored certificate keeps no pinning',
        () async {
      final container = await appliedWithCert(null);
      addTearDown(container.dispose);

      expect(container.read(loadedTlsPinningProvider), isNull);
    });
  });

  // The applier's desktop arm emits on the app-global windowIntentBus; the
  // provider no longer closes it on container dispose, so group order is
  // free — this group only asserts against its own subscriptions.
  group('AC-#6/#19 StartupApplier desktop arm (tray / hotkey / receipts)', () {
    test('a paired result on a desktop host arms tray, hotkey and receipts',
        () async {
      final tray = _FakeTray();
      final hotkey = _FakeHotkey();
      final receipts = _DesktopReceipts();
      final container = _wiredContainer(
        hub: _HubTransport(),
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        tray: tray,
        hotkey: hotkey,
        desktopReceipts: receipts,
      );
      addTearDown(container.dispose);

      final applier = StartupApplier(read: container.read, isDesktopHost: true);
      await applier.apply(_pairedResult);
      await _pump();

      // Tray (D-F04): started and rendered the initial offline surface.
      expect(tray.states, isNotEmpty);
      expect(tray.states.first, TrayState.offline);

      // Hotkey (D-F02): the popup accelerator is registered system-wide —
      // the persisted one once 设置 → 快捷键 lands a choice — and the
      // reserved settings accelerator rides the same registration lifetime.
      expect(
        hotkey.registered,
        [
          Platform.isWindows ? 'ctrl+k' : 'cmd+k',
          Platform.isWindows ? 'ctrl+comma' : 'cmd+comma',
        ],
      );

      // ...and its trigger publishes the history-popup intent on the shared
      // bus — the same dispatch path the tray menu uses (window_shell.dart
      // filters and routes it against the root navigator).
      final intents = <WindowIntent>[];
      final sub = windowIntentBus.stream.listen(intents.add);
      hotkey.trigger();
      await _pump(2);
      await sub.cancel();
      expect(intents, hasLength(1));
      expect(intents.single.route, WindowRoutes.history);
      expect(intents.single.kind, WindowKind.popup);

      // Desktop receipts (#19): the BROADCAST_CLIP pipeline is armed and a
      // file arrival raises a system notification (never the banner path).
      expect(
          container.read(desktop_di.desktopBroadcastHandlerProvider).isRunning,
          isTrue);
      receipts.incoming.add(MessageEnvelope(
        proto: 'v1',
        type: MessageType.broadcastClip,
        msgId: 'msg-desktop-1',
        ts: 1700000000000,
        payload: BroadcastClipPayload(
          type: ClipType.fileSmall,
          body: const ClipBody(
              filename: 'arrival.zip', size: 10, dataB64: 'QQ=='),
          sourceDevice: 'desktop-1',
          sourceApp: 'qcopy-desktop',
          clientTs: 1700000000000,
          serverTs: 1700000000001,
          recordId: 'rec-desktop-1',
          dedupHash: 'hash-desktop-1',
        ),
      ));
      await _until(() => receipts.notification.calls.isNotEmpty);
      expect(receipts.notification.calls.single['body'], 'arrival.zip');
    });

    test('a paired result off desktop arms none of the desktop surfaces',
        () async {
      final tray = _FakeTray();
      final hotkey = _FakeHotkey();
      final receipts = _DesktopReceipts();
      final container = _wiredContainer(
        hub: _HubTransport(),
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        tray: tray,
        hotkey: hotkey,
        desktopReceipts: receipts,
      );
      addTearDown(container.dispose);

      final applier =
          StartupApplier(read: container.read, isDesktopHost: false);
      await applier.apply(_pairedResult);
      await _pump();

      expect(tray.states, isEmpty, reason: 'tray must stay unarmed off desktop');
      expect(hotkey.registered, isEmpty,
          reason: 'hotkey must stay unarmed off desktop');
      expect(
          container.read(desktop_di.desktopBroadcastHandlerProvider).isRunning,
          isFalse,
          reason: 'desktop receipts must stay unarmed off desktop');
      // The rest of the resident chain still ran (slots + session).
      expect(container.read(loadedSessionConfigProvider), isNotNull);
      await container.read(syncSessionProvider).stop();
    });

    // 2026-12 用户报告「快捷键不生效」(installed build; 2 of 3 fresh-start
    // paired sessions): the TRAY step of the desktop arm never completed —
    // silently, no error line — and because the hotkey was armed strictly
    // AFTER `await tray.start()`, neither the popup nor the settings hotkey
    // was ever registered (probed: Ctrl+K / Ctrl+, unowned while the process
    // ran). Tray and hotkey are independent resident services: a tray that
    // never comes up must not take the hotkey down with it.
    test('a tray that never finishes starting leaves the hotkey armed',
        () async {
      final hotkey = _FakeHotkey();
      final container = _wiredContainer(
        hub: _HubTransport(),
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        tray: _StuckTray(),
        hotkey: hotkey,
      );
      addTearDown(container.dispose);

      final applier =
          StartupApplier(read: container.read, isDesktopHost: true);
      await applier.apply(_pairedResult);
      await _pump();

      expect(
        hotkey.registered,
        [
          Platform.isWindows ? 'ctrl+k' : 'cmd+k',
          Platform.isWindows ? 'ctrl+comma' : 'cmd+comma',
        ],
        reason: 'the hotkey must not wait on the tray',
      );
      await container.read(syncSessionProvider).stop();
    });

    // 2026-12 (用户: 「搜索框角标的 Ctrl K 不生效」→ 设置里可改): the in-app
    // search shortcut is user-configurable, so startup must publish the
    // persisted choice — the shell's key listener and every search chip read
    // searchHotkeySetting, and until arm() runs they all still spell the
    // default while the user's own combo does nothing.
    test('startup publishes the persisted in-app search shortcut', () async {
      final hotkey = _FakeHotkey();
      final container = _wiredContainer(
        hub: _HubTransport(),
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        hotkey: hotkey,
        searchHotkey:
            SearchHotkeyController(prefs: _SearchPrefs('ctrl+shift+g')),
      );
      addTearDown(container.dispose);
      // Process-wide notifier: leave the default for the next test.
      addTearDown(() => searchHotkeySetting.value = searchHotkeyAccelerator);

      final applier =
          StartupApplier(read: container.read, isDesktopHost: true);
      await applier.apply(_pairedResult);
      await _pump();

      expect(searchHotkeySetting.value, 'ctrl+shift+g',
          reason: 'the persisted choice must be live before the first frame');
      // In-app: publishing it registers nothing with the OS — only the popup
      // and settings accelerators are.
      expect(hotkey.registered, [
        Platform.isWindows ? 'ctrl+k' : 'cmd+k',
        Platform.isWindows ? 'ctrl+comma' : 'cmd+comma',
      ]);
      await container.read(syncSessionProvider).stop();
    });
  });

  group('unpaired → paired SqfliteLocalStore continuity (2026-12-02 database_closed)',
      () {
    test(
        'coordinator bootstrap after unpaired local-first reuses the live '
        'SqfliteLocalStore without closing the shared Database', () async {
      final dir = Directory.systemTemp.createTempSync('qcopy_startup_db_');
      final dbPath = '${dir.path}${Platform.pathSeparator}qcopy_sync.db';

      var openCalls = 0;
      final backend = _InMemorySecureBackend();
      final hub = _HubTransport();
      final container = _wiredContainer(
        hub: hub,
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        backend: backend,
        openLocalStore: () async {
          openCalls++;
          return SqfliteLocalStore.open(dbPath: dbPath);
        },
      );
      addTearDown(() async {
        final store = container.read(loadedLocalStoreProvider);
        container.dispose();
        await store?.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      // 1. Desktop starts unpaired → local-first arm opens qcopy_sync.db.
      final applier = StartupApplier(read: container.read, isDesktopHost: true);
      await applier.apply(const AppStartupResult.unpaired());
      expect(openCalls, 1);

      // 2. Pairing finishes and writes trust material → coordinator bootstraps
      //    and StartupApplier applies the paired result.
      await backend.write('qcopy.device_id', 'device-1');
      await backend.write('qcopy.hub_address', '192.168.1.10:9443');
      await backend.write('qcopy.hub_rest_address', 'http://192.168.1.10:19444');

      final paired =
          await container.read(appStartupCoordinatorProvider).bootstrap();
      expect(paired.paired, isTrue);
      await applier.apply(paired);

      // Wait for the cold-start share drain & ACK cursor advance (serverTs=2)
      // to settle on the real SQLite handle.
      await _until(() => container.read(syncSessionProvider).isOnline);
      await _until(
          () => hub.sent.any((m) => m.type == MessageType.pushClip));

      // 3. The live LocalStore must stay open for subsequent cursor / mirror
      //    writes (previously fresh.close() closed sqflite's singleInstance DB
      //    and every write crashed with DatabaseException(error database_closed)).
      expect(openCalls, 1,
          reason: 'bootstrap must reuse the already-open local store slot');
      final store = container.read(syncLocalStoreProvider);
      await _untilValue(() => store.getCursor(), (v) => v == 2);
      expect(await store.getCursor(), 2,
          reason: 'session ACK cursor advance must persist into the live DB');
      await store.setCursor(1796214951997);
      expect(await store.getCursor(), 1796214951997);

      await container.read(syncSessionProvider).stop();
    });

    test(
        'apply() with a second SqfliteLocalStore wrapper on the same file does '
        'not close the shared singleInstance Database', () async {
      final dir = Directory.systemTemp.createTempSync('qcopy_startup_dup_');
      final dbPath = '${dir.path}${Platform.pathSeparator}qcopy_sync.db';

      final hub = _HubTransport();
      final container = _wiredContainer(
        hub: hub,
        receiver: _FakeReceiver(),
        clipboard: _RecordingClipboard(),
        backend: _InMemorySecureBackend(),
        openLocalStore: () => SqfliteLocalStore.open(dbPath: dbPath),
      );
      addTearDown(() async {
        final store = container.read(loadedLocalStoreProvider);
        container.dispose();
        await store?.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final applier = StartupApplier(read: container.read, isDesktopHost: true);
      await applier.apply(const AppStartupResult.unpaired());

      // Simulate a caller that opened a second wrapper against the same path.
      final duplicateWrapper = await SqfliteLocalStore.open(dbPath: dbPath);
      await applier.apply(
        AppStartupResult.paired(
          const AppStartupCredentials(
            deviceId: 'device-1',
            host: '192.168.1.10',
            port: 9443,
            restHost: '192.168.1.10',
            restPort: 19444,
            restScheme: 'http',
          ),
          duplicateWrapper,
        ),
      );

      await _until(() => container.read(syncSessionProvider).isOnline);
      await _until(
          () => hub.sent.any((m) => m.type == MessageType.pushClip));

      final store = container.read(syncLocalStoreProvider);
      await _untilValue(() => store.getCursor(), (v) => v == 2);
      expect(await store.getCursor(), 2);
      await store.setCursor(424242);
      expect(await store.getCursor(), 424242);

      await container.read(syncSessionProvider).stop();
    });
  });
}

/// Self-signed test fixture (CN=qcopy-hub-test) — a parseable PEM, the same
/// certificate the pinned-transport tests use.
const String _kCertPem = '''
-----BEGIN CERTIFICATE-----
MIIDEzCCAfugAwIBAgIUE9SET4vKYTQ4eHd+mwRw+OKV1M4wDQYJKoZIhvcNAQEL
BQAwGTEXMBUGA1UEAwwOcWNvcHktaHViLXRlc3QwHhcNMjYwODI3MDI1MjQ3WhcN
MzYwODI0MDI1MjQ3WjAZMRcwFQYDVQQDDA5xY29weS1odWItdGVzdDCCASIwDQYJ
KoZIhvcNAQEBBQADggEPADCCAQoCggEBANSEEtBWL29wUp3pLWbyzAv6NtxZ5ujj
An4eEVb8TZVH/9Pp95PBUGhxbz968GEYNvXXyhGQ8vKz1hVZr6S08Vx452PIfF3f
3oRXSNL6l2jBFZI9+zVGO3a50e6/OS7jRtfObmlC44KqRdOjTpacVbLFHTQ0BIyy
OCk4rf4w/T8MFoa+G07VvMuI5kuEdyKF+UXAXLUrZQViYb0tHBCHsh2w8r8/joUi
JK70e0tWMnhtE4VNa3N+Xsw5oSU0+zoH9LsRZKBdNCkqG+u4GtRrP7RNU3xww6IC
PRyc70++rSj/JPo4G0zEnT19GNJp21wgf0rsE0EL0ZqFGRAPymY0FAsCAwEAAaNT
MFEwHQYDVR0OBBYEFA9huxPZPXm6h4gkJNUhYBFdh93SMB8GA1UdIwQYMBaAFA9h
uxPZPXm6h4gkJNUhYBFdh93SMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQEL
BQADggEBAHsDwXeJpb2YP2r2dtQMu+osCrlb2B+wCjNK3xNov1uNHFzgZHWZ6INz
7AQw2Tm4JPng2yoDRVtVuQ1HuTN3neolbrEfwH/JmWE/2GFPMmCss4a4ADWHDFyy
dmQGclcj7wqYjUxbJ6ERtek5ObqZElGHay5Fd+PiJEpO+T3m5YXj9/LcziQMwfUI
QtPxWL5/NpqMpf+5diGljt35ChI85qRz0g8Sl08sgy0RsGx2ZEVmmsHrWbz6haFN
f8cKSEsWFoBXN02NBqjevNqTg6i2MvfB+sO8Xqpz1+roh3dk67Ro0IGGk/xeVSMB
TpNI4keVUEeqs43vbfa7/h4P17EnH3k=
-----END CERTIFICATE-----
''';

/// In-memory secure-storage backend double (the flutter_secure_storage
/// plugin is absent on the host VM).
class _InMemorySecureBackend implements SecureStorageBackend {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}
