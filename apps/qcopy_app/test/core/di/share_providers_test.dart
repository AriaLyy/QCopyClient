// T-29 / DI wiring tests for the share-entry pipeline.
//
// Verifies (AC on DI scope):
//   * shareFeedbackLabelsProvider maps the generated localizations into the
//     pure-Dart ShareFeedbackLabels, FOLLOWING the app locale (AC-T25-4):
//     the zh override yields the zh strings and switching the locale
//     provider to en flips the whole label set.
//   * shareEntryServiceProvider composes the whole pipeline (receiver →
//     ClipSendService → feedback) from the overridden seams, and a text share
//     lands in the (offline) session queue end to end.
//   * the platform branch in platform_providers resolves the real Android
//     ShareReceiverImpl (construction is pure — no channel calls).
library;

import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/platform/mobile/notification_share_feedback.dart';
import 'package:qcopy_app/platform/mobile/share_receiver_impl.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/seams/share_progress_feedback.dart';
import 'package:qcopy_app/domain/seams/share_receiver.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations_en.dart';
import 'package:qcopy_app/l10n/generated/app_localizations_zh.dart';
import 'package:qcopy_app/presentation/shared/share_snackbar_feedback.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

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
  /// Rows this (fake) store received — the share→ledger end-to-end gate
  /// asserts the shared content landed here.
  final upserts = <RecentItem>[];

  @override
  Future<int?> getCursor() async => 0;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async => [];

  @override
  Future<void> upsert(RecentItem record) async => upserts.add(record);

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<void> close() async {}
}

class _FakeHttp implements FileHttpTransfer {
  @override
  Future<FileUploadResponse> upload({
    required Uri endpoint,
    required List<int> bytes,
    required Map<String, String> headers,
    void Function(int sent, int total)? onSendProgress,
  }) async =>
      FileUploadResponse(storageKey: 'k', size: bytes.length);

  @override
  Future<RangeResponse> downloadRange({
    required Uri endpoint,
    required int start,
    required int? end,
    required Map<String, String> headers,
  }) async =>
      throw UnimplementedError();
}

class _FakeReceiver implements ShareReceiver {
  final StreamController<SharedContent> _controller =
      StreamController<SharedContent>.broadcast(sync: true);
  List<SharedContent> coldStartItems = [];

  void emit(SharedContent content) => _controller.add(content);

  @override
  Stream<SharedContent> get shared => _controller.stream;

  @override
  Future<List<SharedContent>> consumeColdStart() async => coldStartItems;

  Future<void> dispose() => _controller.close();
}

/// Minimal in-memory transport that completes AUTH_OK and ACKs PUSH_CLIP —
/// drives the REAL syncSessionProvider drain path in the cold-start DI test.
class _AcceptingTransport implements Transport {
  final _in = StreamController<MessageEnvelope>.broadcast();

  @override
  TransportStatus status = TransportStatus.idle;

  @override
  Stream<MessageEnvelope> get incoming => _in.stream;

  @override
  Future<void> connect(Uri uri) async {
    status = TransportStatus.connected;
  }

  @override
  void send(MessageEnvelope message) {
    if (message.type == MessageType.auth) {
      scheduleMicrotask(() {
        if (!_in.isClosed) {
          _in.add(MessageEnvelope(
            proto: 'v1',
            type: MessageType.authChallenge,
            msgId: 'c1',
            ts: message.ts,
            payload: AuthChallengePayload(
              serverChallenge:
                  '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff',
              serverCertPem: 'CERT-A',
              ts: DateTime.now().millisecondsSinceEpoch,
              nonce: 'n1',
            ),
          ));
        }
      });
    } else if (message.type == MessageType.authProof) {
      scheduleMicrotask(() {
        if (!_in.isClosed) {
          _in.add(MessageEnvelope(
            proto: 'v1',
            type: MessageType.authOk,
            msgId: 'ok1',
            ts: message.ts,
            payload: const AuthOkPayload(deviceId: 'd1', serverTs: 100),
          ));
        }
      });
    } else if (message.type == MessageType.pushClip) {
      scheduleMicrotask(() {
        if (!_in.isClosed) {
          _in.add(MessageEnvelope(
            proto: 'v1',
            type: MessageType.ack,
            msgId: 'a1',
            ts: message.ts,
            payload: const AckPayload(serverTs: 777, accepted: true),
          ));
        }
      });
    }
  }

  @override
  Future<void> close() async {
    status = TransportStatus.closed;
    await _in.close();
  }
}

class _MemoryPreviewStore extends ImagePreviewStore {
  _MemoryPreviewStore() : super(resolveBaseDir: () => throw UnimplementedError());

  final Map<String, List<int>> bytesByHash = {};

  @override
  Future<void> write(String dedupHash, List<int> bytes) async {
    bytesByHash[dedupHash] = bytes;
  }

  @override
  Future<List<int>?> read(String dedupHash) async => bytesByHash[dedupHash];
}

class _RecordingFeedback implements ShareProgressFeedback {
  final List<String> completions = [];
  final List<String> progressTitles = [];
  final List<(String, VoidCallback)> failures = [];

  @override
  void showProgress(String title, double? fraction) =>
      progressTitles.add(title);

  @override
  void complete(String summary) => completions.add(summary);

  @override
  void fail(String reason, {required VoidCallback onRetry}) =>
      failures.add((reason, onRetry));
}

List<Override> _shareOverrides({
  required _FakeReceiver receiver,
  required _RecordingFeedback foreground,
  required _RecordingFeedback coldStart,
  _LocalStore? store,
}) {
  return [
    syncSessionConfigProvider.overrideWithValue(
      const SyncSessionConfig(deviceId: 'd1', host: '192.168.1.10', port: 8443),
    ),
    syncTransportFactoryProvider.overrideWithValue(
      () => throw StateError('no transport needed here'),
    ),
    settingsLocaleProvider.overrideWith((ref) => const Locale('zh')),
    fingerprintStoreProvider.overrideWithValue(_FpStore()),
    syncLocalStoreProvider.overrideWithValue(store ?? _LocalStore()),
    keystoreProvider.overrideWithValue(_HubKeystore()),
    shareFileHttpProvider.overrideWithValue(_FakeHttp()),
    shareReceiverProvider.overrideWithValue(receiver),
    foregroundShareFeedbackProvider.overrideWithValue(foreground),
    coldStartShareFeedbackProvider.overrideWithValue(coldStart),
  ];
}

void main() {
  test('shareFeedbackLabelsProvider maps the generated zh strings '
      '(zh override)', () {
    final container = ProviderContainer(overrides: [
      settingsLocaleProvider.overrideWith((ref) => const Locale('zh')),
    ]);
    addTearDown(container.dispose);

    final l10n = AppLocalizationsZh();
    final labels = container.read(shareFeedbackLabelsProvider);

    expect(labels.sending, l10n.shareSending);
    expect(labels.sent, l10n.shareSent);
    expect(labels.duplicate, l10n.shareDuplicate);
    expect(labels.queued, l10n.shareQueued);
    expect(labels.deduped, l10n.shareDeduped);
    expect(labels.failed, l10n.shareFailed);
    expect(labels.syncedItems(3), l10n.shareSyncedItems(3));
    expect(labels.retryLabel, l10n.shareRetryAction);
  });

  test('shareFeedbackLabelsProvider follows the locale override — switching '
      'the provider to en flips the label set (AC-T25-4)', () {
    final container = ProviderContainer(overrides: [
      settingsLocaleProvider.overrideWith((ref) => const Locale('zh')),
    ]);
    addTearDown(container.dispose);

    final zh = AppLocalizationsZh();
    final zhLabels = container.read(shareFeedbackLabelsProvider);
    expect(zhLabels.sent, zh.shareSent);
    expect(zhLabels.queued, zh.shareQueued);
    expect(zhLabels.retryLabel, zh.shareRetryAction);
    expect(zhLabels.syncedItems(2), zh.shareSyncedItems(2));

    container.read(settingsLocaleProvider.notifier).state =
        const Locale('en');
    final en = AppLocalizationsEn();
    final enLabels = container.read(shareFeedbackLabelsProvider);
    expect(enLabels.sent, en.shareSent);
    expect(enLabels.sent, isNot(zh.shareSent));
    expect(enLabels.queued, en.shareQueued);
    expect(enLabels.retryLabel, en.shareRetryAction);
    expect(enLabels.syncedItems(2), en.shareSyncedItems(2));
  });

  test('feedback providers resolve their presentations (pure construction)',
      () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(foregroundShareFeedbackProvider),
      isA<SnackBarShareFeedback>(),
    );
    expect(
      container.read(coldStartShareFeedbackProvider),
      isA<NotificationShareFeedback>(),
    );
  });

  test('the Android shareReceiverProvider branch resolves ShareReceiverImpl',
      () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(shareReceiverProvider), isA<ShareReceiverImpl>());
  });

  test('a foreground share flows through the wired pipeline and lands a '
      'record', () async {
    final receiver = _FakeReceiver();
    final foreground = _RecordingFeedback();
    final coldStart = _RecordingFeedback();
    final store = _LocalStore();
    final container = ProviderContainer(
      overrides: _shareOverrides(
        receiver: receiver,
        foreground: foreground,
        coldStart: coldStart,
        store: store,
      )..add(
          // Accepting push fn in place of the offline session: the share
          // takes the REAL wired pipeline (receiver → ClipSendService →
          // feedback) all the way to the hub-ACK path.
          sessionPushProvider.overrideWithValue((payload) async {
            return PushClipResult(
              accepted: true,
              duplicate: false,
              serverTs: 7,
              storageKey: payload.body.storageKey,
            );
          }),
        ),
    );
    addTearDown(container.dispose);
    // The ledger reads its cache through the bootstrap slot (production: the
    // applier fills it before the share entry arms) — fill it here so the
    // wired pipeline's own-send record has a real store behind it.
    container.read(loadedLocalStoreProvider.notifier).state = store;

    final entry = container.read(shareEntryServiceProvider);
    entry.start();

    receiver.emit(const SharedText('shared from DI test'));
    await entry.idle;
    await entry.stop();
    await receiver.dispose();

    expect(foreground.progressTitles, isNotEmpty);
    expect(foreground.completions, hasLength(1));
    expect(
      foreground.completions.single,
      AppLocalizationsZh().shareSent,
    );
    expect(coldStart.completions, isEmpty);
    // 2026-12 分享链路发送记录: the hub never echoes own pushes back
    // (BR-M04) and the share entry has no mirror of its own — the funnel's
    // ledger record is what puts the shared content in this device's
    // chat/recent list instead of waiting for a manual resync.
    expect(store.upserts, hasLength(1));
    expect(store.upserts.single.type, ClipItemType.text);
    expect(store.upserts.single.serverTs, 7);
    expect(store.upserts.single.sourceDevice, kLocalUnpairedDeviceId,
        reason: 'loadedSessionConfigProvider is still null in this graph — '
            'the unpaired marker is what isOwnClip classifies as own');
  });

  // 2026-12 冷启动「发送到Qcopy」端到端门控: app cold-starts on an image share
  // while the session is still offline → parks in offlineQueue (no premature
  // ledger write, keeping phantom-mark immunity) → session connects and drains
  // → image row lands in LocalStore + ClipLedger.stream AND preview bytes are
  // cached under the same dedupHash.
  test(
      'a cold-start image share queued before connect lands in the ledger '
      'once the wired session drains', () async {
    final receiver = _FakeReceiver()
      ..coldStartItems = const [
        SharedImage(uri: '/cache/shot.png', bytes: [137, 80, 78, 71]),
      ];
    final foreground = _RecordingFeedback();
    final coldStart = _RecordingFeedback();
    final store = _LocalStore();
    final previews = _MemoryPreviewStore();
    final container = ProviderContainer(
      overrides: _shareOverrides(
        receiver: receiver,
        foreground: foreground,
        coldStart: coldStart,
        store: store,
      )..addAll([
          syncTransportFactoryProvider
              .overrideWithValue(() => _AcceptingTransport()),
          imagePreviewStoreProvider.overrideWithValue(previews),
        ]),
    );
    addTearDown(container.dispose);
    container.read(loadedLocalStoreProvider.notifier).state = store;
    container.read(loadedSessionConfigProvider.notifier).state =
        const SyncSessionConfig(deviceId: 'd1', host: '192.168.1.10', port: 8443);

    final live = <ClipLanded>[];
    final ledgerSub = container.read(clipLedgerProvider).stream.listen(live.add);
    addTearDown(ledgerSub.cancel);

    final entry = container.read(shareEntryServiceProvider);
    final session = container.read(syncSessionProvider);

    // 1. Cold-start share arrives BEFORE session finishes AUTH_OK → queued.
    await entry.handleColdStart();
    expect(session.pendingQueueLength, 1);
    expect(store.upserts, isEmpty);
    expect(previews.bytesByHash, hasLength(1),
        reason: 'image bytes cached before push');

    // 2. Session comes online and drains the queued image.
    await session.start();
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (store.upserts.isEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await session.stop();
    await receiver.dispose();

    expect(session.pendingQueueLength, 0);
    expect(store.upserts, hasLength(1));
    expect(store.upserts.single.type, ClipItemType.fileSmall);
    expect(isImageShapedClip(store.upserts.single), isTrue);
    expect(store.upserts.single.serverTs, 777);
    expect(store.upserts.single.sourceDevice, 'd1');
    expect(previews.bytesByHash.containsKey(store.upserts.single.dedupHash),
        isTrue,
        reason: 'bubble preview lookup uses the exact landed dedupHash');
    expect(live, hasLength(1));
  });
}
