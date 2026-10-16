// T-35 (AC-T35-1): downloads are TRIGGER-ONLY. Receiving / browsing
// file_large items never starts a transfer — only the list-row badge tap
// (or the notification [下载] deep link, which lands on this same page)
// calls the download service exactly once.
//
// Structural note: the receive pipeline (MobileBroadcastService) and the
// notification tap router (T-34) hold no reference to the download service
// — a file notification's tap merely routes here — so the page-load
// assertions below cover the whole auto-download surface.
library;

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

Future<void> _pump(WidgetTester tester, FakeMobileDownloadService downloads) {
  final store = _FakeLocalStore(const [fileLargeItem]);
  final container = ProviderContainer(overrides: [
    syncLocalStoreProvider.overrideWithValue(store),
    mobileDownloadServiceProvider.overrideWithValue(downloads),
    resumeClipReaderProvider.overrideWithValue(_InertReader()),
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
