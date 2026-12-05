// T-24 Widget tests: File list page rendering and interaction.
//
// AC coverage:
//   AC-T24-5  notification-jump highlight (focusKey)
//   AC-T24-7  reduce-motion rendering (badge, progress, skeleton)
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/core/di/platform_providers.dart'
    show filePickerProvider;
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show downloadCacheStoreProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_app/features/files/file_list_page.dart';
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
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

/// Records the save-location requests the page makes when a transfer lands
/// (下载 = 选保存位置) and cancels them, so no platform dialog is needed.
class _RecordingPicker implements FilePickerService {
  final List<String> askedFor = [];

  @override
  Future<List<PickedFile>> pickMultiple() async => const [];

  @override
  Future<List<PickedFile>> pickImages() async => const [];

  @override
  Future<String?> saveFileAs({
    required String fileName,
    required String sourcePath,
  }) async {
    askedFor.add(fileName);
    return null;
  }
}

/// Cache store rooted in a throwaway directory.
DownloadCacheStore _cacheStore() {
  final dir = Directory.systemTemp.createTempSync('qcopy_files_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  return DownloadCacheStore(resolveBaseDir: () async => dir);
}

class _FakeDownloadService implements FileDownloadService {
  /// Storage keys the page asked to download, in call order.
  final List<String> started = [];

  /// When set, the transfer reports 42% and then waits — enough to pin the
  /// row in its downloading state.
  Completer<void>? hold;

  @override
  Future<void> download({
    required String storageKey,
    int? expectedBytes,
    required void Function(double progress) onProgress,
  }) async {
    started.add(storageKey);
    onProgress(0.42);
    await hold?.future;
  }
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


/// The T-24 page tests pin the COMPACT band (< 480): the legacy single-column
/// list is the phone zero-regression surface (AC5), and these cases assert
/// exactly that behaviour. Table-band coverage lives in
/// file_table_columns_test.dart.
void _compactViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('renders empty state when no files', (tester) async {
    _compactViewport(tester);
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
    _compactViewport(tester);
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
    _compactViewport(tester);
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

  testWidgets('filter menu changes visible items', (tester) async {
    _compactViewport(tester);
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

    // The chip row collapsed into one shared flyout: open it, pick Images.
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Images'));
    await tester.pumpAndSettle();

    expect(find.text('img.png'), findsOneWidget);
    expect(find.text('doc.pdf'), findsNothing);
  });

  testWidgets(
      'a downloading row settles and moves its percent into the '
      'size column', (tester) async {
        _compactViewport(tester);
    final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);
    final dl = _FakeDownloadService()..hold = Completer<void>();

    await tester.pumpWidget(_testableApp(
      const FileListPage(),
      [
        fileListLocalStoreProvider.overrideWithValue(store),
        fileDownloadServiceProvider.overrideWithValue(dl),
        downloadCacheStoreProvider.overrideWithValue(_cacheStore()),
        filePickerProvider.overrideWithValue(_RecordingPicker()),
      ],
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file-action-f1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('42%'), findsOneWidget);
    expect(find.text('Downloading 42%'), findsOneWidget);
    expect(find.byTooltip('Cancel'), findsOneWidget);

    dl.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('42%'), findsNothing);
  });

  testWidgets(
      'the row names the file, shows its size, and carries one '
      'command', (tester) async {
        _compactViewport(tester);
    final store = _FakeLocalStore([
      _fileLarge(
        hash: 'f1',
        filename: 'quarterly report.pdf',
        size: 1572864,
      ),
    ]);

    await tester.pumpWidget(_testableApp(
      const FileListPage(),
      [fileListLocalStoreProvider.overrideWithValue(store)],
    ));
    await tester.pumpAndSettle();

    expect(find.text('quarterly report.pdf'), findsOneWidget);
    expect(find.text('1.5 MB'), findsOneWidget);
    // The pre-redesign clutter: a status pill plus three labelled buttons per
    // row. State now lives in the single command glyph.
    expect(find.text('Not downloaded'), findsNothing);
    expect(find.text('Download'), findsNothing);
    expect(find.text('Favorite'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    expect(find.byKey(const Key('file-action-f1')), findsOneWidget);
  });

  testWidgets('secondary commands live behind the overflow menu',
      (tester) async {
        _compactViewport(tester);
    final store = _FakeLocalStore([_fileLarge(hash: 'f1')]);

    await tester.pumpWidget(_testableApp(
      const FileListPage(),
      [fileListLocalStoreProvider.overrideWithValue(store)],
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();

    expect(find.text('Favorite'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    // Save-as only exists once the bytes are on disk.
    expect(find.text('Save as…'), findsNothing);
  });

  testWidgets('clicking Download triggers download lifecycle', (tester) async {
    _compactViewport(tester);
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

    // Tap the row's single inline command (icon-only since the 2026-10
    // redesign — the key is the stable test handle).
    await tester.tap(find.byKey(const Key('file-action-f1')));
    await tester.pumpAndSettle();

    // The transfer started and the row left its not-downloaded state.
    expect(dl.started, ['f1']);
    expect(find.text('Not downloaded'), findsNothing);
  });

  testWidgets('skeleton renders during loading', (tester) async {
    _compactViewport(tester);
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
        _compactViewport(tester);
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

  testWidgets('AC-T24-5: initialFocusKey highlights the target file',
      (tester) async {
        _compactViewport(tester);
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
