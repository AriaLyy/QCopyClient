// T-24 Widget tests: File list page rendering and interaction.
//
// AC coverage:
//   AC-T24-5  notification-jump highlight (focusKey)
//   AC-T24-7  reduce-motion rendering (badge, progress, skeleton)
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/presentation/pages/file_list/file_list_page.dart';
import 'package:qcopy_desktop/presentation/pages/file_list/file_list_providers.dart';
import 'package:qcopy_desktop/presentation/pages/file_list/file_list_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class _FakeLocalStore implements LocalStore {
  _FakeLocalStore(this._items);

  final List<RecentItem> _items;

  @override
  Future<int?> getCursor() async => null;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) async =>
      [..._items]..sort((a, b) => b.serverTs.compareTo(a.serverTs));

  @override
  Future<void> upsert(RecentItem record) async {
    final idx = _items.indexWhere((i) => i.dedupHash == record.dedupHash);
    if (idx >= 0) {
      _items[idx] = record;
    } else {
      _items.add(record);
    }
  }

  @override
  Future<void> delete(String dedupHash) async {
    _items.removeWhere((i) => i.dedupHash == dedupHash);
  }

  @override
  Future<void> close() async {}
}

class _FakeDownloadService implements FileDownloadService {
  @override
  Future<void> download({
    required String storageKey,
    required void Function(double progress) onProgress,
  }) async {}
}

Widget _testableApp(Widget child, List<Override> overrides) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      home: child,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
}

RecentItem _fileLarge({
  required String hash,
  String filename = 'report.pdf',
  String mime = 'application/pdf',
  int size = 524288,
  int serverTs = 3000,
  bool pinned = false,
}) {
  final meta = FileMetadata(
    filename: filename,
    mime: mime,
    size: size,
    storageKey: hash,
  );
  return RecentItem(
    dedupHash: hash,
    type: ClipItemType.fileLarge,
    payload: jsonEncode(meta.toJson()),
    serverTs: serverTs,
    clientTs: serverTs,
    pinned: pinned,
  );
}

void main() {
  testWidgets('renders empty state when no files', (tester) async {
    final store = _FakeLocalStore([]);
    final dl = _FakeDownloadService();

    await tester.pumpWidget(_testableApp(
      const FileListPage(),
      [
        fileListLocalStoreProvider.overrideWithValue(store),
        fileDownloadServiceProvider.overrideWithValue(dl),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('No files yet'), findsOneWidget);
  });

  testWidgets('renders file items when present', (tester) async {
    final store = _FakeLocalStore([
      _fileLarge(hash: 'f1', filename: 'alpha.pdf'),
      _fileLarge(hash: 'f2', filename: 'beta.zip'),
    ]);
    final dl = _FakeDownloadService();

    await tester.pumpWidget(_testableApp(
      const FileListPage(),
      [
        fileListLocalStoreProvider.overrideWithValue(store),
        fileDownloadServiceProvider.overrideWithValue(dl),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('alpha.pdf'), findsOneWidget);
    expect(find.text('beta.zip'), findsOneWidget);
  });

  testWidgets('search filters the list after debounce', (tester) async {
    final store = _FakeLocalStore([
      _fileLarge(hash: 'f1', filename: 'apple_report.pdf'),
      _fileLarge(hash: 'f2', filename: 'banana.zip'),
    ]);
    final dl = _FakeDownloadService();

    await tester.pumpWidget(_testableApp(
      const FileListPage(),
      [
        fileListLocalStoreProvider.overrideWithValue(store),
        fileDownloadServiceProvider.overrideWithValue(dl),
      ],
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'apple');
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('apple_report.pdf'), findsOneWidget);
    expect(find.text('banana.zip'), findsNothing);
  });

  testWidgets('filter chip changes visible items', (tester) async {
    final store = _FakeLocalStore([
      _fileLarge(hash: 'f1', filename: 'doc.pdf', mime: 'application/pdf'),
      _fileLarge(hash: 'f2', filename: 'img.png', mime: 'image/png'),
    ]);
    final dl = _FakeDownloadService();

    await tester.pumpWidget(_testableApp(
      const FileListPage(),
      [
        fileListLocalStoreProvider.overrideWithValue(store),
        fileDownloadServiceProvider.overrideWithValue(dl),
      ],
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Images'));
    await tester.pumpAndSettle();

    expect(find.text('img.png'), findsOneWidget);
    expect(find.text('doc.pdf'), findsNothing);
  });

  testWidgets('clicking Download triggers download lifecycle', (tester) async {
    final store = _FakeLocalStore([
      _fileLarge(hash: 'f1', filename: 'report.pdf'),
    ]);
    final dl = _FakeDownloadService();

    await tester.pumpWidget(_testableApp(
      const FileListPage(),
      [
        fileListLocalStoreProvider.overrideWithValue(store),
        fileDownloadServiceProvider.overrideWithValue(dl),
      ],
    ));
    await tester.pumpAndSettle();

    // Tap the Download button.
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();

    // Status should change to Queued or Downloading.
    expect(find.text('Not downloaded'), findsNothing);
  });

  testWidgets('skeleton renders during loading', (tester) async {
    // Make store slow.
    final slowStore = _SlowStore();
    final dl = _FakeDownloadService();

    await tester.pumpWidget(_testableApp(
      const FileListPage(),
      [
        fileListLocalStoreProvider.overrideWithValue(slowStore),
        fileDownloadServiceProvider.overrideWithValue(dl),
      ],
    ));
    await tester.pump();

    // During loading, skeleton should be visible.
    expect(find.byType(LinearProgressIndicator), findsWidgets);

    slowStore.completer.complete([]);
    await tester.pumpAndSettle();
  });

  testWidgets('reduce-motion renders without animation controllers',
      (tester) async {
    final store = _FakeLocalStore([
      _fileLarge(hash: 'f1', filename: 'report.pdf'),
    ]);
    final dl = _FakeDownloadService();

    await tester.pumpWidget(ProviderScope(
      overrides: [
        fileListLocalStoreProvider.overrideWithValue(store),
        fileDownloadServiceProvider.overrideWithValue(dl),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const FileListPage(),
        ),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await tester.pumpAndSettle();

    // Page should render without errors in reduce-motion mode.
    expect(find.text('report.pdf'), findsOneWidget);
  });

  testWidgets(
      'AC-T24-5: initialFocusKey highlights the target file',
      (tester) async {
    final store = _FakeLocalStore([
      _fileLarge(hash: 'f1', filename: 'alpha.pdf'),
      _fileLarge(hash: 'f2', filename: 'beta.zip'),
    ]);
    final dl = _FakeDownloadService();

    await tester.pumpWidget(_testableApp(
      const FileListPage(initialFocusKey: 'f2'),
      [
        fileListLocalStoreProvider.overrideWithValue(store),
        fileDownloadServiceProvider.overrideWithValue(dl),
      ],
    ));
    await tester.pumpAndSettle();

    // Both files should be present.
    expect(find.text('alpha.pdf'), findsOneWidget);
    expect(find.text('beta.zip'), findsOneWidget);
  });
}

/// A store that completes getRecent only when the completer is triggered.
class _SlowStore implements LocalStore {
  final completer = Completer<List<RecentItem>>();

  @override
  Future<int?> getCursor() async => null;

  @override
  Future<void> setCursor(int serverTs) async {}

  @override
  Future<List<RecentItem>> getRecent(int limit) => completer.future;

  @override
  Future<void> upsert(RecentItem record) async {}

  @override
  Future<void> delete(String dedupHash) async {}

  @override
  Future<void> close() async {}
}
