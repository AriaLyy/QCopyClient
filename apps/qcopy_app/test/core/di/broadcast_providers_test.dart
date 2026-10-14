// T-34 / M5: DI wiring tests for the broadcast receive pipeline.
//
// Verifies (AC on di scope):
//   * mobileBroadcastServiceProvider composes MobileBroadcastService purely
//     from the overridden seams (incoming stream / clipboard / notification
//     / permission checker) and starts it resident.
//   * The dedup guard is SHARED with the session push path: a hash marked
//     seen via dedupGuardProvider suppresses an inbound broadcast (BR-T02).
//   * Denied notifications feed missedFilesBannerProvider (A12).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/broadcast_providers.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/services/mobile_broadcast_service.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

class _FakeClipboard implements ClipboardInterface {
  final List<String> writes = [];

  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();

  @override
  void writeText(String text) => writes.add(text);

  @override
  Stream<int> get changeCount => const Stream.empty();
}

class _FakeNotification implements NotificationInterface {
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

int _seq = 0;

MessageEnvelope _textEnv(String text, String dedupHash) => MessageEnvelope(
      proto: 'v1',
      type: MessageType.broadcastClip,
      msgId: 'msg-${_seq++}',
      ts: 1700000000000,
      payload: BroadcastClipPayload(
        type: ClipType.text,
        body: ClipBody(text: text),
        sourceDevice: 'desktop-1',
        sourceApp: 'qcopy-desktop',
        clientTs: 1700000000000,
        serverTs: 1700000000001,
        recordId: 'rec-$_seq',
        dedupHash: dedupHash,
      ),
    );

MessageEnvelope _fileEnv(String filename, String dedupHash) => MessageEnvelope(
      proto: 'v1',
      type: MessageType.broadcastClip,
      msgId: 'msg-${_seq++}',
      ts: 1700000000000,
      payload: BroadcastClipPayload(
        type: ClipType.fileSmall,
        body: ClipBody(filename: filename, size: 10, dataB64: 'QQ=='),
        sourceDevice: 'desktop-1',
        sourceApp: 'qcopy-desktop',
        clientTs: 1700000000000,
        serverTs: 1700000000001,
        recordId: 'rec-$_seq',
        dedupHash: dedupHash,
      ),
    );

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 750 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(condition(), isTrue, reason: 'condition never became true');
}

void main() {
  // The service's foreground probe reads WidgetsBinding.lifecycleState; the
  // binding must exist even in plain (non-widget) tests.
  TestWidgetsFlutterBinding.ensureInitialized();

  late StreamController<MessageEnvelope> incoming;
  late _FakeClipboard clipboard;
  late _FakeNotification notification;
  bool notificationsEnabled = true;

  setUp(() {
    incoming = StreamController<MessageEnvelope>.broadcast();
    clipboard = _FakeClipboard();
    notification = _FakeNotification();
    notificationsEnabled = true;
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(overrides: [
      broadcastIncomingProvider.overrideWithValue(incoming.stream),
      clipboardProvider.overrideWithValue(clipboard),
      notificationProvider.overrideWithValue(notification),
      broadcastNotificationsEnabledProvider
          .overrideWithValue(() async => notificationsEnabled),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  test('the service composes from the seams and processes broadcasts',
      () async {
    final container = makeContainer();
    final service = container.read(mobileBroadcastServiceProvider);

    expect(service.outcomes, isNotNull);
    incoming.add(_textEnv('hello', 'hash-di-1'));
    await _until(() => clipboard.writes.isNotEmpty);
    expect(clipboard.writes, ['hello']);
  });

  test('the wiring owns the service lifecycle (one resident instance)',
      () async {
    final container = makeContainer();

    // Resolving twice yields the SAME started instance — the provider owns
    // the lifecycle; nothing else constructs or starts the pipeline.
    final service = container.read(mobileBroadcastServiceProvider);
    expect(container.read(mobileBroadcastServiceProvider), same(service));

    // And it is live: outcomes flow (started on construction).
    final received = <BroadcastOutcome>[];
    final sub = service.outcomes.listen(received.add);
    incoming.add(_textEnv('lifecycle', 'hash-life'));
    await _until(() => received.isNotEmpty);
    await sub.cancel();
    expect(received.single, isA<BroadcastTextWritten>());
  });

  test('the dedup guard is shared with the session push path (BR-T02)',
      () async {
    final container = makeContainer();
    container.read(mobileBroadcastServiceProvider);

    // What the push path (PushClipUseCase via syncSessionProvider) marks
    // seen must suppress the inbound echo of the same content.
    container.read(dedupGuardProvider).markSeen('hash-pushed');

    incoming.add(_textEnv('pushed from here', 'hash-pushed'));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(clipboard.writes, isEmpty,
        reason: 'the echo of our own push must not write the clipboard');
  });

  test('denied notifications feed the missed-files banner (A12)', () async {
    notificationsEnabled = false;
    final container = makeContainer();
    container.read(mobileBroadcastServiceProvider);

    incoming.add(_fileEnv('missed.zip', 'hash-deg'));
    await _until(() =>
        container.read(missedFilesBannerProvider).count > 0);

    final state = container.read(missedFilesBannerProvider);
    expect(state.count, 1);
    expect(state.entries.single.filename, 'missed.zip');
    expect(notification.calls, isEmpty);
  });

  test('notification labels default until the app shell installs localized '
      'ones', () {
    final container = makeContainer();

    final labels = container.read(broadcastLabelsProvider);

    expect(labels.fileTitle, isNotEmpty);
    expect(labels.fileTitle, BroadcastNotificationLabels.defaults().fileTitle);
  });

  // Desktop semantics (#19) are inherently host-dependent: the production
  // gate dispatches on the real Platform. Skipped on non-desktop hosts.
  group(
    'notification permission gate (desktop no-gate, #19)',
    () {
      test('desktop hosts are never gated — the mobile surface is untouched',
          () async {
        final container = ProviderContainer(overrides: [
          broadcastIncomingProvider.overrideWithValue(incoming.stream),
          clipboardProvider.overrideWithValue(clipboard),
          notificationProvider.overrideWithValue(notification),
          // The mobile-only permission surface is iOS-reserved on desktop —
          // reading it throws. The gate must answer without consulting it.
          mobileNotificationsProvider.overrideWith(
              (ref) => throw UnimplementedError('mobile-only surface')),
        ]);
        addTearDown(container.dispose);

        final check = container.read(broadcastNotificationsEnabledProvider);
        expect(await check(), isTrue,
            reason: 'desktop file receipts must not be permission-degraded');
      });

      test(
          'desktop: a file receipt notifies instead of degrading to the banner',
          () async {
        // PRODUCTION gate (broadcastNotificationsEnabledProvider NOT
        // overridden) over the desktop host: the receipt must surface as a
        // system notification, not the /assistant-only banner.
        final container = ProviderContainer(overrides: [
          broadcastIncomingProvider.overrideWithValue(incoming.stream),
          clipboardProvider.overrideWithValue(clipboard),
          notificationProvider.overrideWithValue(notification),
        ]);
        addTearDown(container.dispose);

        container.read(mobileBroadcastServiceProvider);
        incoming.add(_fileEnv('receipt.zip', 'hash-desk-gate'));
        await _until(() => notification.calls.isNotEmpty);

        expect(container.read(missedFilesBannerProvider).count, 0,
            reason:
                'desktop must not degrade receipts to the assistant banner');
        expect(notification.calls.single['body'], contains('receipt.zip'));
      });
    },
    skip: (Platform.isWindows || Platform.isMacOS)
        ? false
        : 'desktop-only semantics',
  );
}
