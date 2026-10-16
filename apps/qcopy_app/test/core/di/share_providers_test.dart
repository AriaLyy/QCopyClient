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
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations_en.dart';
import 'package:qcopy_app/l10n/generated/app_localizations_zh.dart';
import 'package:qcopy_app/presentation/shared/share_snackbar_feedback.dart';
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

  void emit(SharedContent content) => _controller.add(content);

  @override
  Stream<SharedContent> get shared => _controller.stream;

  @override
  Future<List<SharedContent>> consumeColdStart() async => [];

  Future<void> dispose() => _controller.close();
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
    syncLocalStoreProvider.overrideWithValue(_LocalStore()),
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

  test('a foreground share flows through the wired pipeline into the queue',
      () async {
    final receiver = _FakeReceiver();
    final foreground = _RecordingFeedback();
    final coldStart = _RecordingFeedback();
    final container = ProviderContainer(
      overrides: _shareOverrides(
        receiver: receiver,
        foreground: foreground,
        coldStart: coldStart,
      ),
    );
    addTearDown(container.dispose);

    final entry = container.read(shareEntryServiceProvider);
    final session = container.read(syncSessionProvider);
    entry.start();

    receiver.emit(const SharedText('shared from DI test'));
    await entry.idle;
    await entry.stop();
    await receiver.dispose();

    // Session is offline (never started) → push enqueues + throws OFFLINE →
    // the pipeline maps it to the queued completion.
    expect(session.pendingQueueLength, 1);
    expect(foreground.progressTitles, isNotEmpty);
    expect(foreground.completions, hasLength(1));
    expect(
      foreground.completions.single,
      AppLocalizationsZh().shareQueued,
    );
    expect(coldStart.completions, isEmpty);
  });
}
