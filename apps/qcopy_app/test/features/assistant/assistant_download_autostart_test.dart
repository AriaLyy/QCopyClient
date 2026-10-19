// T-35 (AC-T35-1): BROWSING is trigger-only. Opening the chat / the file list
// never starts a transfer — only the list-row badge tap (or the notification
// [下载] deep link, which lands on this same page) calls the download service
// exactly once.
//
// The one exception is deliberate (2026-10, direct image display): the RECEIVE
// pipeline pulls a landed picture, because a broadcast carries only the blob's
// storage key and the user asked for the image, not a download row. That pull
// happens once, at landing, inside MobileBroadcastService / BroadcastHandler —
// no surface (page, provider, row) starts a transfer, which is what these
// page-load assertions pin.
//
// Structural note: the preview path (bubblePreviewProvider) only READS what is
// already local and waits for a download someone else started.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/instant_read_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/usecases/resume_clip_reader.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Minimal store fake (same shape as the T-31 page-test harness).
class _FakeLocalStore implements LocalStore {
  _FakeLocalStore([List<RecentItem> initial = const []]) : items = [...initial];

  List<RecentItem> items;

  @override
  Future<void> close() async {}

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<int> getCursor() async => 0;

  @override
  Future<List<RecentItem>> getRecent(int limit) async =>
      [...items]..sort((a, b) => b.serverTs.compareTo(a.serverTs));

  @override
  Future<void> setCursor(int value) async {}

  @override
  Future<void> upsert(RecentItem item) async => items.add(item);
}

/// Inert ResumeClipReader double: the composer's draft chain resolves the
/// instant-read graph at page build; these tests pin it so the page renders
/// without the Android clipboard seam (and never drafts mid-test).
class _InertReader implements ResumeClipReader {
  @override
  Future<ResumeReadResult> readDraft() async =>
      const ResumeReadResult(outcome: ResumeReadOutcome.emptyClipboard);
}

const fileLargeItem = RecentItem(
  dedupHash: 'f1',
  type: ClipItemType.fileLarge,
  payload: 'report.zip',
  serverTs: 100,
  clientTs: 100,
  sourceDevice: 'win-pc',
  sourceApp: 'watcher',
);

/// The case the chat-preview path (bubblePreviewProvider) added: an image
/// whose bytes are NOT on this device. Previewing it must still not pull.
final imageFileItem = RecentItem(
  dedupHash: 'im1',
  type: ClipItemType.fileLarge,
  payload:
      '{"filename":"screenshot.png","mime":"image/png","size":70,"storage_key":"im1"}',
  serverTs: 200,
  clientTs: 200,
  sourceDevice: 'win-pc',
  sourceApp: 'watcher',
);

Future<void> _pump(
  WidgetTester tester,
  FakeMobileDownloadService downloads, {
  List<RecentItem> items = const [fileLargeItem],
  DownloadCacheStore? cache,
}) {
  final store = _FakeLocalStore(items);
  final container = ProviderContainer(overrides: [
    syncLocalStoreProvider.overrideWithValue(store),
    mobileDownloadServiceProvider.overrideWithValue(downloads),
    resumeClipReaderProvider.overrideWithValue(_InertReader()),
    if (cache != null) downloadCacheStoreProvider.overrideWithValue(cache),
  ]);
  addTearDown(container.dispose);
  return tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AssistantPage(),
      ),
    ),
  );
}

void main() {
  group('AC-T35-1 trigger-only downloads (no auto-download)', () {
    testWidgets('browsing a file_large list makes zero download calls',
        (tester) async {
      final downloads = FakeMobileDownloadService();
      await _pump(tester, downloads);
      await tester.pump();
      await tester.pump();

      expect(find.text('report.zip'), findsOneWidget);
      expect(downloads.downloadedHashes, isEmpty);
    });

    testWidgets('browsing an image-shaped file_large makes zero calls',
        (tester) async {
      // The chat preview path (bubblePreviewProvider) reads local bytes for
      // image records — it must still never pull them.
      final dir = Directory.systemTemp.createTempSync('qcopy_autostart_img');
      addTearDown(() => dir.deleteSync(recursive: true));
      final downloads = FakeMobileDownloadService();
      await _pump(
        tester,
        downloads,
        items: [imageFileItem],
        cache: DownloadCacheStore(resolveBaseDir: () async => dir),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('screenshot.png'), findsOneWidget);
      expect(downloads.downloadedHashes, isEmpty);
    });

    testWidgets(
        'notification-style re-entry (fresh mount) makes zero '
        'download calls', (tester) async {
      final downloads = FakeMobileDownloadService();
      // First visit — browsing.
      await _pump(tester, downloads);
      await tester.pump();
      // A file-notification tap deep-links back onto a fresh page instance
      // (T-34 router pushNamed); loading it again must stay download-free.
      final second = FakeMobileDownloadService();
      await _pump(tester, second);
      await tester.pump();
      await tester.pump();

      expect(downloads.downloadedHashes, isEmpty);
      expect(second.downloadedHashes, isEmpty);
    });

    testWidgets('tapping the row download badge triggers exactly one call',
        (tester) async {
      final downloads = FakeMobileDownloadService();
      await _pump(tester, downloads);
      await tester.pump();
      await tester.pump();

      await tester.tap(find.text('Download'));
      await tester.pump();

      expect(downloads.downloadedHashes, ['f1']);
    });
  });

  group('AC-T35-1 real DI binding', () {
    test('the kernel-backed default binding stays silent until a tap',
        () async {
      final store = _FakeLocalStore(const [fileLargeItem]);
      final container = ProviderContainer(overrides: [
        syncLocalStoreProvider.overrideWithValue(store),
        resumeClipReaderProvider.overrideWithValue(_InertReader()),
      ]);
      addTearDown(container.dispose);

      var emissions = 0;
      container.listen(downloadStatesProvider, (_, __) => emissions++);
      // List load through the real provider graph — zero download attempts.
      await container.read(assistantNotifierProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(emissions, 0);

      // One tap = exactly one download attempt (which settles as a
      // retryable failure while the T-37 session wiring is unbound).
      await container
          .read(mobileDownloadServiceProvider)
          .download(fileLargeItem);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(emissions, greaterThan(0));
      final state = container.read(downloadStatesProvider).value;
      expect(state?['f1']?.status, DownloadStatus.failed);
      expect(state?['f1']?.errorCode, 'NETWORK_ERROR');
    });
  });
}
