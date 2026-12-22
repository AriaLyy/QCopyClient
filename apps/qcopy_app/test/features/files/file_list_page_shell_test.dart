// T-24 shell band (2026-10, scheme E): the file page under the desktop /
// tablet shell, plus the two 2026-10 bug fixes on its open path.
//
// AC coverage:
//   需求 1  文件页桌面/平板移除顶部状态栏（AppBar 整条移除，tab 切换靠左 rail）
//   需求 3  文件列表重新设计：白底 + 名称/大小/时间三列（110px 右对齐）
//   需求 6  点击图片不再报「无法打开该文件」——图片分流到全屏查看器
//   需求 5  查看器翻页范围 = 当前列表筛选结果；点击的图片定位为起始页
//   AC5     手机（compact、无 shell scope）零回归对照
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_view/photo_view.dart';
import 'package:qcopy_app/core/di/platform_providers.dart'
    show clipboardProvider, filePickerProvider;
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/core/router/app.dart' show ShellRouteTracker;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/mobile_shell.dart' show MobileLargeTitle;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_nav_rail.dart';
import 'package:qcopy_app/core/shell/shell_scaffold.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer_overlay.dart';
import 'package:qcopy_app/core/theme/qcopy_file_palette.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/seams/file_opener.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/open_clip.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show
        bubblePreviewProvider,
        downloadCacheStoreProvider,
        mobileDownloadServiceProvider;
import 'package:qcopy_app/features/files/file_list_page.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/toggle_favorite.dart';
import 'package:qcopy_app/services/clip_ledger.dart';
import 'package:qcopy_app/services/outbox_sync.dart';
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/files/widgets/file_empty_states.dart';
import 'package:qcopy_app/features/files/widgets/file_grid_view.dart';
import 'package:qcopy_app/features/files/widgets/file_table.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_state_views.dart'
    show QCopyEmptyState;
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart'
    show QCopyKeyHint;
import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

// ---------------------------------------------------------------------------
// Fakes (same doubles the compact-band suite uses, plus the seams the image
// viewer and the open flow need)
// ---------------------------------------------------------------------------

class _FakeLocalStore implements LocalStore, FavoriteStore {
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
  @override
  Future<List<RecentItem>> getPendingFavorites() async =>
      [..._items]..sort((a, b) => b.serverTs.compareTo(a.serverTs));

  @override
  Future<List<String>> getPinnedKeys() async =>
      _items.where((i) => i.pinned).map((i) => i.dedupHash).toList();

  @override
  Future<RecentItem?> getRecentByKey(String dedupHash) async {
    for (final i in _items) {
      if (i.dedupHash == dedupHash) return i;
    }
    return null;
  }

  @override
  Future<List<RecentItem>> getRecentByKeys(Iterable<String> keys) async =>
      _items.where((i) => keys.contains(i.dedupHash)).toList();

  @override
  Future<void> setPinSync(String dedupHash, PinSync state) async {}

  @override
  Future<List<RecentItem>> getRecentWithFavorites({
    required int unpinnedLimit,
    int favoriteLimit = kFavoriteLoadLimit,
  }) async {
    final sorted = [..._items]
      ..sort((a, b) => b.serverTs.compareTo(a.serverTs));
    final favorites2 =
        sorted.where((i) => i.pinned).take(favoriteLimit).toList();
    final unpinned =
        sorted.where((i) => !i.pinned).take(unpinnedLimit).toList();
    return [...favorites2, ...unpinned];
  }
}

class _RecordingPicker implements FilePickerService {
  final List<String> askedFor = [];
  final List<String> askedFrom = [];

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
    askedFrom.add(sourcePath);
    return null;
  }
}

/// File-page download seam that actually lands the bytes in the cache store,
/// so the completed state — and every downstream `has()` / preview read —
/// behaves like the real engine's.
class _CacheWritingDownloadService implements FileDownloadService {
  _CacheWritingDownloadService(this.cache, {Uint8List? bytes})
      : _bytes = bytes ?? _png;

  final DownloadCacheStore cache;
  final Uint8List _bytes;
  final List<String> started = [];

  @override
  Future<void> download({
    required String storageKey,
    int? expectedBytes,
    required void Function(double progress) onProgress,
  }) async {
    started.add(storageKey);
    onProgress(0.42);
    await File(await cache.pathFor(storageKey))
        .writeAsBytes(_bytes, flush: true);
    onProgress(1.0);
  }
}

/// A download that stays in flight until the test moves it on — the seam for
/// seeing ONE transfer from two pages (AC-T17-4). Unlike
/// [_CacheWritingDownloadService] it lands no bytes: the test only reads the
/// shared progress, so the transfer never has to finish.
class _HoldingDownloadService implements FileDownloadService {
  /// Storage keys whose transfer was started, in start order.
  final List<String> started = [];

  final Map<String, void Function(double)> _sinks = {};

  @override
  Future<void> download({
    required String storageKey,
    int? expectedBytes,
    required void Function(double progress) onProgress,
  }) async {
    started.add(storageKey);
    _sinks[storageKey] = onProgress;
    // The first chunk lands at once, like a real transfer's first tick.
    onProgress(0.42);
    // Never completes inside the test: the transfer stays in flight so both
    // pages can be seen reading the same live progress.
    await Completer<void>().future;
  }

  /// Moves the in-flight transfer of [storageKey] on to [progress].
  void advanceTo(String storageKey, double progress) {
    _sinks[storageKey]!(progress);
  }
}

/// A never-online transport: ToggleFavorite is local-first (no frames),
/// and the outbox flush records how many rounds were requested (T-14).
class _OfflineTransport implements ControlTransport {
  @override
  bool get isOnline => false;

  @override
  Future<MessageEnvelope?> request(
    MessageEnvelope envelope, {
    required Duration timeout,
  }) async =>
      null;
}

/// Records flush requests; nothing leaves the device.
class _RecordingOutboxSync extends OutboxSync {
  _RecordingOutboxSync(LocalStore store)
      : super(
          localStore: store,
          ledger: ClipLedger(),
          transport: _OfflineTransport(),
          removeItem: RemoveItem(localStore: store, ledger: ClipLedger()),
        );

  int flushes = 0;

  @override
  Future<OutboxFlushReport> flush() async {
    flushes++;
    return const OutboxFlushReport();
  }
}

class _RecordingOpener implements FileOpener {
  final List<String> opened = [];

  @override
  Future<bool> open(String path) async {
    opened.add(path);
    return true;
  }
}

/// A real 40x80 PNG (portrait on purpose — a square test picture cannot see a
/// collapsed viewport).
final Uint8List _png = img.encodePng(img.Image(width: 40, height: 80));

const List<LocalizationsDelegate<Object>> _delegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

RecentItem _fileItem({
  required String hash,
  required String filename,
  required String mime,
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
    sourceDevice: 'win-pc',
    pinned: pinned,
  );
}

RecentItem _image(String hash, String filename, {int serverTs = 3000}) =>
    _fileItem(
      hash: hash,
      filename: filename,
      mime: 'image/png',
      size: 294912,
      serverTs: serverTs,
    );

/// A TEXT clip — 方案 B's sidebar makes text a first-class category, and the
/// clipboard seam is text-only, so 复制 is testable on it without file IO.
RecentItem _text(String hash, String body,
        {int serverTs = 3000, bool pinned = false}) =>
    RecentItem(
      dedupHash: hash,
      type: ClipItemType.text,
      payload: body,
      serverTs: serverTs,
      clientTs: serverTs,
      sourceDevice: 'win-pc',
      pinned: pinned,
    );

/// Records what the page wrote to the clipboard (the seam is text-only).
class _FakeClipboard implements ClipboardInterface {
  final List<String> written = [];

  @override
  ClipboardSnapshot read() => const ClipboardSnapshot();

  @override
  void writeText(String text) => written.add(text);

  @override
  Stream<int> get changeCount => const Stream<int>.empty();
}

DownloadCacheStore _cacheStore() {
  final dir = Directory.systemTemp.createTempSync('qcopy_shell_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  return DownloadCacheStore(resolveBaseDir: () async => dir);
}

ImagePreviewStore _previewStore() {
  final dir = Directory.systemTemp.createTempSync('qcopy_shell_preview');
  addTearDown(() => dir.deleteSync(recursive: true));
  return ImagePreviewStore(resolveBaseDir: () async => dir);
}

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

Widget _shellApp({
  required Widget child,
  required List<Override> overrides,
  QCopyShellMode? mode,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: QCopyTheme.lightTheme,
      localizationsDelegates: _delegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: mode == null
          ? child
          : QCopyShellScope(
              mode: mode,
              // Mirrors QCopyDesktopShell: the full-app image overlay is the
              // shell's top layer (需求 4), so a harness without it cannot see
              // the viewer at all on the rail bands.
              child: Stack(
                fit: StackFit.passthrough,
                children: [child, const ImageViewerOverlayLayer()],
              ),
            ),
    ),
  );
}

/// The REAL shell (rail + page + full-app overlay layer) — the only harness
/// that can prove the picture preview covers the rail (需求 4 / F 预览②).
Widget _wholeShellApp({
  required Widget child,
  required List<Override> overrides,
  required GlobalKey<NavigatorState> navigatorKey,
  required ShellRouteTracker tracker,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      navigatorKey: navigatorKey,
      theme: QCopyTheme.lightTheme,
      localizationsDelegates: _delegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: [tracker],
      builder: (context, navigation) => QCopyDesktopShell(
        routeListenable: tracker,
        topRouteName: () => tracker.topRouteName,
        navigatorKey: navigatorKey,
        child: navigation ?? const SizedBox.shrink(),
      ),
      home: child,
    ),
  );
}

/// Pumps the REAL shell (rail + navigator) carrying BOTH list routes — /files
/// and /favorites — and lands on /files, where the real gate lands.
///
/// This is the harness for moving between the 文件 tab and 已收藏 the way a
/// user does, a tap on the rail entry (AC-T17-4 / AC-T17-5): every switch
/// mounts a FRESH page over the one shared list state.
Future<({GlobalKey<NavigatorState> navigatorKey, ShellRouteTracker tracker})>
    _pumpTabShell(
  WidgetTester tester, {
  required List<Override> overrides,
}) async {
  _desktopViewport(tester);
  final navigatorKey = GlobalKey<NavigatorState>();
  final tracker = ShellRouteTracker();
  addTearDown(tracker.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        theme: QCopyTheme.lightTheme,
        localizationsDelegates: _delegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorObservers: [tracker],
        // /files as the FIRST route of the stack — the rail's
        // pushNamedAndRemoveUntil keeps the first route and swaps the rest.
        onGenerateInitialRoutes: (initialRoute) => [
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: Routes.files),
            builder: (_) => const FileListPage(),
          ),
        ],
        routes: {
          Routes.files: (_) => const FileListPage(),
          Routes.favorites: (_) =>
              const FileListPage(category: FileCategoryNav.favorite),
        },
        builder: (context, navigation) => QCopyDesktopShell(
          routeListenable: tracker,
          topRouteName: () => tracker.topRouteName,
          navigatorKey: navigatorKey,
          child: navigation ?? const SizedBox.shrink(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tracker.topRouteName, Routes.files,
      reason: 'the harness must land on /files');
  return (navigatorKey: navigatorKey, tracker: tracker);
}

/// Rail + page side by side with the files route pinned as the top route —
/// the harness for the 文件 tab's category sub-items (2026-10: the file
/// page's sidebar column moved into the rail).
Widget _railPageApp({
  required Widget child,
  required List<Override> overrides,
}) {
  final routeListenable = ValueNotifier<String?>(Routes.files);
  addTearDown(routeListenable.dispose);
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: QCopyTheme.lightTheme,
      localizationsDelegates: _delegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: QCopyShellScope(
        mode: QCopyShellMode.desktop,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShellNavRail(
              mode: QCopyShellMode.desktop,
              routeListenable: routeListenable,
              topRouteName: () => Routes.files,
              navigatorKey: GlobalKey<NavigatorState>(),
              width: QCopyShellDimens.railDesktopWidth,
            ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
}

List<Override> _baseOverrides({
  required LocalStore store,
  required DownloadCacheStore cache,
  FileDownloadService? download,
  _RecordingOpener? opener,
  _RecordingPicker? picker,
  Uint8List? viewerBytes,
  _FakeClipboard? clipboard,
}) {
  final openRecorder = opener ?? _RecordingOpener();
  final openDir = Directory.systemTemp.createTempSync('qcopy_shell_open');
  addTearDown(() => openDir.deleteSync(recursive: true));
  return [
    fileListLocalStoreProvider.overrideWithValue(store),
    clipboardProvider.overrideWithValue(clipboard ?? _FakeClipboard()),
    fileDownloadServiceProvider
        .overrideWithValue(download ?? _CacheWritingDownloadService(cache)),
    downloadCacheStoreProvider.overrideWithValue(cache),
    imagePreviewStoreProvider.overrideWithValue(_previewStore()),
    mobileDownloadServiceProvider
        .overrideWithValue(FakeMobileDownloadService()),
    filePickerProvider.overrideWithValue(picker ?? _RecordingPicker()),
    fileOpenerProvider.overrideWithValue(openRecorder),
    openClipProvider.overrideWithValue(
      OpenClip(opener: openRecorder, resolveBaseDir: () async => openDir),
    ),
    // The viewer's byte loader reads the download cache — real file IO that
    // fake async never delivers. Tests that assert the picture itself on
    // screen inject memory bytes here; the provider's own store/caching
    // behaviour is covered by bubble_preview_provider_test.
    if (viewerBytes != null)
      bubblePreviewProvider.overrideWith((ref, item) async => viewerBytes),
  ];
}

void _desktopViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void _tabletViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void _phoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// The name the docked detail pane is showing (it renders the filename
/// twice: the header and the 名称 meta row).
bool paneShows(WidgetTester tester, String name) => find
    .descendant(
      of: find.byKey(const Key('file_preview_pane')),
      matching: find.text(name),
    )
    .evaluate()
    .isNotEmpty;

/// What the page's search box shows (its controller's text).
String _searchText(WidgetTester tester) =>
    tester
        .widget<TextField>(find.descendant(
          of: find.byKey(const Key('file_list_toolbar')),
          matching: find.byType(TextField),
        ))
        .controller
        ?.text ??
    '';

/// Whether the row of [hash] renders [text] — the table's size cell shows a
/// live transfer as `NN%` instead of the file size.
bool _rowShowsText(WidgetTester tester, String hash, String text) => find
    .descendant(
      of: find.byKey(Key('file_row_$hash')),
      matching: find.text(text),
    )
    .evaluate()
    .isNotEmpty;

/// The rendered row order inside the table alone — unlike [rowNames] this
/// never picks up the docked detail pane, which repeats the selected clip.
List<String> _tableRows(WidgetTester tester, List<String> candidates) {
  final rows = <(double, String)>[];
  for (final name in candidates) {
    final found = find.descendant(
      of: find.byKey(const Key('file_table_rows')),
      matching: find.text(name),
    );
    if (found.evaluate().isEmpty) continue;
    rows.add((tester.getTopLeft(found.first).dy, name));
  }
  rows.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final row in rows) row.$2];
}

/// Unfavorites the row of [hash] the way a user does on the desktop page:
/// select the row, then 取消收藏 in the detail pane's overflow menu.
Future<void> _unfavoriteViaPane(WidgetTester tester, String hash) async {
  await tester.tap(find.byKey(Key('file_row_$hash')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('file_preview_more')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('file_preview_pin')));
  await tester.pumpAndSettle();
}

/// The rendered row order (the table's name cells, top to bottom).
List<String> rowNames(WidgetTester tester, List<String> candidates) {
  final rows = <(double, String)>[];
  for (final name in candidates) {
    final found = find.text(name);
    if (found.evaluate().isEmpty) continue;
    rows.add((tester.getTopLeft(found.first).dy, name));
  }
  // NUMERIC sort on y — a lexicographic one would put row 10 above row 2.
  rows.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final row in rows) row.$2];
}

/// Two async hops clear before a picture is on screen in the viewer: the
/// loader future and photo_view's decode — each needs real event-loop time.
Future<void> _drainViewer(WidgetTester tester) async {
  for (var round = 0; round < 4; round++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  // =========================================================================
  // 需求 1 — desktop / tablet drop the file page's top status bar
  // =========================================================================

  testWidgets('the desktop shell drops the AppBar and the page header',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
          _fileItem(hash: 'f2', filename: 'beta.zip', mime: 'application/zip'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(AppBar), findsNothing,
        reason: '需求 1: the whole AppBar (title + close) is gone on desktop');
    expect(find.byIcon(Icons.close), findsNothing);
    expect(find.byKey(const Key('file_list_subtitle')), findsNothing,
        reason: 'the 「N · 下载中 M」 header leaves with it');

    // The list starts directly under the toolbar — no chrome above it.
    final tableTop = tester.getTopLeft(find.byType(FileTable)).dy;
    final searchTop = tester.getTopLeft(find.byType(TextField)).dy;
    expect(searchTop, lessThan(tableTop));
    expect(tableTop, lessThan(100),
        reason: 'only the search+filter toolbar sits above the table');
  });

  testWidgets('the tablet shell drops the AppBar too', (tester) async {
    _tabletViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.tablet,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(FileTable), findsOneWidget);
  });

  testWidgets('the phone band keeps the AppBar (AC5 zero regression)',
      (tester) async {
    _phoneViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Files'), findsOneWidget);
  });

  // =========================================================================
  // 需求 3 — white surface + 名称/大小/时间 three columns
  // =========================================================================

  testWidgets('the shell surface is transparent (glass sheet beneath)',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    // 液态玻璃 B: the shell band page is transparent — the aurora and the
    // full-bleed glass sheet beneath ARE the design surface.
    expect(scaffold.backgroundColor, Colors.transparent);
    expect(scaffold.backgroundColor,
        isNot(QCopyTheme.lightTheme.scaffoldBackgroundColor),
        reason: '…not the phone band window grey');
  });

  testWidgets('the table renders 名称/类型/大小/时间, 110px numeric columns',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(
            hash: 'f1',
            filename: 'alpha.pdf',
            mime: 'application/pdf',
            size: 524288,
            serverTs: DateTime.now().millisecondsSinceEpoch - 1000,
          ),
          // A distinct size so the '512.0 KB' finder stays unambiguous.
          _fileItem(
              hash: 'f2',
              filename: 'beta.zip',
              mime: 'application/zip',
              size: 9728),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    expect(find.text(l10n.fileColumnName), findsOneWidget);
    expect(find.text(l10n.fileColumnType), findsOneWidget,
        reason: '方案 B: the 类型 column is back');
    expect(find.text(l10n.fileColumnSize), findsOneWidget);
    expect(find.text(l10n.fileColumnTime), findsOneWidget);
    expect(find.text(l10n.fileColumnSource), findsNothing,
        reason: '需求 3: the 来源 column is still gone (it lives in the pane)');
    // The type glyph carries the hue: pdf → 文档图标，zip → 压缩包.
    expect(find.byIcon(Icons.description_outlined), findsOneWidget);
    expect(find.byIcon(Icons.folder_zip_outlined), findsOneWidget);

    // Both numeric columns are hard 110px boxes.
    final sizeBox = tester.getSize(
      find
          .ancestor(of: find.text('512.0 KB'), matching: find.byType(SizedBox))
          .first,
    );
    expect(sizeBox.width, 110.0);
    final timeBox = tester.getSize(
      find
          .ancestor(of: find.text('just now'), matching: find.byType(SizedBox))
          .first,
    );
    expect(timeBox.width, 110.0);

    // The name column flexes: from the label's left edge to the size
    // column's left edge spans more than one hard 110px cell.
    final nameLeft = tester.getTopLeft(find.text('alpha.pdf')).dx;
    final sizeLeft = tester.getTopLeft(find.text('512.0 KB')).dx;
    expect(sizeLeft - nameLeft, greaterThan(110.0));

    // Right-aligned numeric cells.
    final sizeText = tester.widget<Text>(find.text('512.0 KB'));
    expect(sizeText.textAlign, TextAlign.end);
  });

  testWidgets('the selected row carries the 2px bar and the light-blue fill',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
          _fileItem(hash: 'f2', filename: 'beta.zip', mime: 'application/zip'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file_row_f2')));
    await tester.pumpAndSettle();

    final row = find.byKey(const Key('file_row_f2'));
    final decoration =
        tester.widget<Container>(row).decoration as BoxDecoration;
    expect(decoration.color, QCopyGlassColors.washLight,
        reason: '液态玻璃 B: the selected row fills with the glass wash');

    final bars = tester
        .widgetList<SizedBox>(find.descendant(
          of: row,
          matching: find.byType(SizedBox),
        ))
        .where((box) => box.width == QCopyFilePalette.selectionBarWidth);
    expect(bars, isNotEmpty,
        reason: '方案 B: a 2px leading selection bar marks the row');
  });

  testWidgets('the tablet band FLOATS the detail pane over the list column',
      (tester) async {
    _tabletViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.tablet,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    final listBefore = tester.getRect(find.byType(FileTable));

    await tester.tap(find.byKey(const Key('file_row_f1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('file_preview_pane')), findsOneWidget);
    // 液态玻璃 B: the pane is a glass float pinned right:16 / top:12 /
    // bottom:54 — no scrim, and the list keeps every pixel it had (the
    // reserved column is padding, not a docked sibling).
    expect(find.byKey(const Key('file_preview_scrim')), findsNothing);
    expect(tester.getRect(find.byType(FileTable)).width,
        closeTo(listBefore.width, 1));
    // 2026-11 width ladder unchanged: this viewport still gets the compact
    // 240 column, now as the float's width.
    expect(
      tester.getRect(find.byKey(const Key('file_preview_pane'))).width,
      closeTo(QCopyFilePalette.previewPaneCompactWidth, 1),
    );
  });

  testWidgets(
      'tapping a row maps the preview content to THAT row '
      '(click↔preview consistency)', (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
          _fileItem(hash: 'f2', filename: 'beta.zip', mime: 'application/zip'),
          _fileItem(hash: 'f3', filename: 'gamma.txt', mime: 'text/plain'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    Future<void> expectPreviewShows(String filename, Key row) async {
      await tester.tap(find.byKey(row));
      await tester.pumpAndSettle();
      final inPane = find.descendant(
        of: find.byKey(const Key('file_preview_pane')),
        matching: find.text(filename),
      );
      // The filename can legitimately appear twice (header + facts).
      expect(inPane, findsWidgets,
          reason: 'tapping $row must preview "$filename"');
    }

    await expectPreviewShows('gamma.txt', const Key('file_row_f3'));
    await expectPreviewShows('beta.zip', const Key('file_row_f2'));
    await expectPreviewShows('alpha.pdf', const Key('file_row_f1'));
  });

  // =========================================================================
  // 需求 6 — tapping a picture opens the viewer, not the open-failed snackbar
  // =========================================================================

  testWidgets(
      'a tap on a picture selects it and opens the docked detail pane '
      '(desktop)', (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _image('img1', 'one.png', serverTs: 1000),
          _image('img2', 'two.png', serverTs: 2000),
          _image('img3', 'three.png', serverTs: 3000),
          _fileItem(hash: 'doc', filename: 'doc.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
        viewerBytes: _png,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    // 方案 B: ONE tap selects — the row highlights and the docked pane shows
    // the item. No viewer, no scrim, no 「无法打开该文件」.
    await tester.tap(find.byKey(const Key('file_row_img2')));
    await tester.pumpAndSettle();

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    expect(find.text(l10n.openFailedSnackbar), findsNothing);
    expect(find.byType(ImageViewerPage), findsNothing);
    expect(find.byKey(const Key('file_preview_pane')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('file_preview_pane')),
        matching: find.text(l10n.filePreviewCopy),
      ),
      findsOneWidget,
      reason: '方案 B: the pane offers 复制 as its primary action',
    );
  });

  testWidgets('a DOUBLE tap on a picture opens the fullscreen viewer on it',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _image('img1', 'one.png', serverTs: 1000),
          _image('img2', 'two.png', serverTs: 2000),
          _image('img3', 'three.png', serverTs: 3000),
          _fileItem(hash: 'doc', filename: 'doc.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
        viewerBytes: _png,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    // Two taps inside the double-tap window: select, then open.
    await tester.tap(find.byKey(const Key('file_row_img2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('file_row_img2')));
    await tester.pump();
    await _drainViewer(tester);

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    expect(find.text(l10n.openFailedSnackbar), findsNothing);
    expect(find.byType(ImageViewerPage), findsOneWidget);
    // 需求 5: the tapped picture is the starting page; the gallery spans the
    // whole (unfiltered) list of pictures, newest first.
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets(
      'a picture that is not local yet opens the viewer with a 补拉 entry',
      (tester) async {
    _phoneViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _image('img1', 'one.png', serverTs: 1000),
          _image('img2', 'two.png', serverTs: 2000),
        ]),
        cache: cache,
        viewerBytes: _png,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    // Compact band: the first tap on a not-downloaded row starts the
    // transfer (unchanged); the row's own download lands the bytes.
    // Both taps run inside a real-async window — the transfer's cache write
    // (and later the viewer's loader read) is real file IO, and fake async
    // never delivers IO.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('img1')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    // The row is `downloaded` now: the second tap opens the fullscreen viewer.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('img1')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    // One frame to mount the viewer route — do NOT settle here: photo_view's
    // loading spinner's indeterminate ticker defeats pumpAndSettle until the
    // (real-async) decode lands, which _drainViewer provides.
    await tester.pump();
    // photo_view still needs its decode pass before the picture shows.
    await _drainViewer(tester);

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    expect(find.text(l10n.openFailedSnackbar), findsNothing);
    expect(find.byType(ImageViewerPage), findsOneWidget);
    // The gallery orders newest-first (the list's serverTs DESC): the tapped
    // one.png is the gallery's SECOND page — 需求 5 定位到被点的图。
    expect(find.text('2 / 2'), findsOneWidget);
    // The bytes the download wrote are on screen as a real picture.
    expect(find.byType(PhotoView), findsOneWidget);
  });

  testWidgets('a search filter narrows the viewer gallery to the result',
      (tester) async {
    _phoneViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _image('img1', 'one.png', serverTs: 1000),
          _image('img2', 'two.png', serverTs: 2000),
          _image('img3', 'three.png', serverTs: 3000),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'two');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('three.png'), findsNothing);

    // Compact rows need the transfer's cache bytes before the second tap can
    // open the viewer — real file IO runs inside a real-async window.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('img2')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('img2')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(find.byType(ImageViewerPage), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget,
        reason: '需求 5: paging spans the FILTERED result only');
  });

  // =========================================================================
  // 需求 6 (non-image half) — a cached file opens; an uncached one downloads
  // first and then opens by itself.
  // =========================================================================

  testWidgets('an uncached document downloads first, then opens itself',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    final opener = _RecordingOpener();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'doc', filename: 'doc.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
        opener: opener,
        // The blob must MATCH the claimed document type: 2026-12 magic-byte
        // sniffing prefers real content over a lying name (a PNG payload
        // named doc.pdf now legitimately lands as doc.pdf.png), so this
        // document's download writes PDF bytes to keep the name intact.
        download: _CacheWritingDownloadService(
          cache,
          bytes: Uint8List.fromList(utf8.encode('%PDF-1.4\nfake-document')),
        ),
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file_row_doc')));
    await tester.pumpAndSettle();
    // 打开 runs inside a real-async window: the miss → transfer → wait →
    // open chain performs real file IO, and fake async never delivers IO.
    // By the time the window closes the blob is cached and the automatic
    // open has fired — the intermediate 「not yet open」 moment is inside
    // the window and not observable from the fake frame clock.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('file_preview_open')));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle();

    // No viewer for a document; the download landed and the open fired.
    expect(find.byType(ImageViewerPage), findsNothing);
    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    expect(find.text(l10n.openFailedSnackbar), findsNothing);
    expect(opener.opened, hasLength(1));
    expect(opener.opened.single.endsWith('doc.pdf'), isTrue);
  });

  // =========================================================================
  // 2026-10-26 — 文本剪贴没有 blob：打开 / 另存为 必须走 payload，
  // 而不是那条注定失败的下载链（点了没反应 + 假「下载失败」状态）。
  // =========================================================================

  testWidgets('打开 on a text clip writes the body out and opens it',
      (tester) async {
    const body = 'hello 世界\nsecond line';
    _desktopViewport(tester);
    final cache = _cacheStore();
    final opener = _RecordingOpener();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([_text('t1', body)]),
        cache: cache,
        opener: opener,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file_row_t1')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('file_preview_open')));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle();

    // The first body line is the basename; the .txt suffix is what lets the
    // OS resolve a text editor.
    expect(opener.opened, hasLength(1));
    expect(opener.opened.single, endsWith('hello 世界.txt'));
    expect(File(opener.opened.single).readAsStringSync(), body);
  });

  testWidgets('另存为 on a text clip offers a short name and a real source',
      (tester) async {
    const body = 'play 事件:播放同目录事件音频(audio_event_play.mp3)\n备注';
    _desktopViewport(tester);
    final cache = _cacheStore();
    final picker = _RecordingPicker();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([_text('t1', body)]),
        cache: cache,
        picker: picker,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file_row_t1')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('file_preview_download')));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle();

    // A text clip's display label IS its body — the dialog must be offered a
    // name, not the whole snippet.
    expect(picker.askedFor, hasLength(1));
    final offered = picker.askedFor.single;
    expect(offered, endsWith('.txt'));
    expect(offered, contains('play 事件'));
    expect(offered, isNot(contains('\n')));
    expect(offered.length, lessThan(80));
    // The source the copy reads from exists and carries the body — the cache
    // path this flow used to hand over never did.
    // The source the copy reads from exists and carries the body — the cache
    // path this flow used to hand over never did. Sync reads only: an awaited
    // IO future never completes inside the fake-async zone.
    final source = File(picker.askedFrom.single);
    expect(source.existsSync(), isTrue);
    expect(source.readAsStringSync(), body);
  });

  // =========================================================================
  // 方案 B (2026-11) — 详情/预览栏是常驻右栏，不是覆盖式弹窗
  //
  // 侧栏（分类）+ 列表 + 右栏（详情）三段并排：列表宽度不再随选中变化，也
  // 不再有整窗蒙层（蒙层只在双击打开全屏查看器时出现，那是查看器自己的层）。
  // =========================================================================

  testWidgets('the workbench is 侧栏 · 列表 · 右栏, and no scrim is involved',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    final navigatorKey = GlobalKey<NavigatorState>();
    final tracker = ShellRouteTracker();
    addTearDown(tracker.dispose);
    await tester.pumpWidget(_wholeShellApp(
      navigatorKey: navigatorKey,
      tracker: tracker,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _image('img1', 'one.png', serverTs: 1000),
          _image('img2', 'two.png', serverTs: 2000),
        ]),
        cache: cache,
        viewerBytes: _png,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    // The rail is mounted (the real shell) — the page sits beside it.
    expect(find.byKey(const Key('shell_brand_row')), findsOneWidget);
    expect(find.byKey(const Key('file_category_sidebar')), findsNothing,
        reason: '2026-10: the category column moved into the rail');
    final listBefore = tester.getRect(find.byType(FileTable));

    await tester.tap(find.byKey(const Key('file_row_img2')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('file_preview_pane')), findsOneWidget);
    expect(find.byKey(const Key('file_preview_scrim')), findsNothing,
        reason: '方案 B: the pane is docked — nothing is dimmed');
    expect(find.byKey(const Key('shell_rail_scrim')), findsNothing);
    expect(tester.getRect(find.byType(FileTable)).width,
        closeTo(listBefore.width, 1),
        reason: '方案 B: the list keeps its width when a row is selected');
    expect(
      tester.getRect(find.byKey(const Key('file_preview_pane'))).width,
      closeTo(QCopyFilePalette.previewPaneWidth, 1),
      reason: '方案 B: the detail column is ~240px, not half the page',
    );

    // The toolbar stays live above the list (no scrim to block it).
    final search = tester.getRect(find.byType(TextField).first);
    expect(search.top, lessThan(listBefore.top));

    // 关闭右栏 = 取消选中。
    await tester.tap(find.byKey(const Key('file_preview_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('file_preview_pane')), findsNothing);
    expect(find.byKey(const Key('file_preview_empty')), findsOneWidget);
  });

  testWidgets('a document docks the same detail pane', (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();
    final body = tester.getRect(find.byType(FileTable));

    await tester.tap(find.byKey(const Key('file_row_f1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('file_preview_pane')), findsOneWidget);
    expect(find.byKey(const Key('file_preview_scrim')), findsNothing);
    expect(
        tester.getRect(find.byType(FileTable)).width, closeTo(body.width, 1));
    expect(
      tester.getRect(find.byKey(const Key('file_preview_pane'))).width,
      closeTo(QCopyFilePalette.previewPaneWidth, 1),
    );
  });

  // =========================================================================
  // 2026-11 — 预览栏加宽到 480，图片可在栏内左右翻页
  // =========================================================================

  testWidgets('the detail pane docks at the 480 column on a wide page',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file_row_f1')));
    await tester.pumpAndSettle();

    final pane = tester.getRect(find.byKey(const Key('file_preview_pane')));
    expect(pane.width, closeTo(480, 1),
        reason: '2026-11: the pane doubled from 240 to 480');
    // The list still keeps a usable width next to it.
    expect(tester.getRect(find.byType(FileTable)).width,
        greaterThanOrEqualTo(QCopyFilePalette.previewPaneMinListWidth));
  });

  testWidgets('a picture pages inside the pane; the ends hide their chevron',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _image('i1', 'one.png', serverTs: 1000),
          _image('i2', 'two.png', serverTs: 2000),
          _image('i3', 'three.png', serverTs: 3000),
          _text('t1', 'a note', serverTs: 2500),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    // Newest first: the picture run is i3 → i2 → i1 (the text clip is not
    // part of it, so it never becomes a page stop).
    Future<void> select(String hash) async {
      await tester.tap(find.byKey(Key('file_row_$hash')));
      await tester.pumpAndSettle();
    }

    await select('i3');
    expect(find.byKey(const Key('file_preview_prev')), findsNothing,
        reason: '第一张：左按钮隐藏');
    expect(find.byKey(const Key('file_preview_next')), findsOneWidget);

    await select('i2');
    expect(find.byKey(const Key('file_preview_prev')), findsOneWidget);
    expect(find.byKey(const Key('file_preview_next')), findsOneWidget);

    await select('i1');
    expect(find.byKey(const Key('file_preview_prev')), findsOneWidget);
    expect(find.byKey(const Key('file_preview_next')), findsNothing,
        reason: '最后一张：右按钮隐藏');

    // A text clip is not a picture — no paging chrome at all.
    await select('t1');
    expect(find.byKey(const Key('file_preview_prev')), findsNothing);
    expect(find.byKey(const Key('file_preview_next')), findsNothing);
  });

  testWidgets('the pane chevrons step through the filtered pictures',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _image('i1', 'one.png', serverTs: 1000),
          _image('i2', 'two.png', serverTs: 2000),
          _image('i3', 'three.png', serverTs: 3000),
          _text('t1', 'a note', serverTs: 2500),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file_row_i3')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file_preview_next')));
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'two.png'), isTrue,
        reason: '下一张跳过文本剪贴，落在图片序列里的下一条');

    await tester.tap(find.byKey(const Key('file_preview_next')));
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'one.png'), isTrue);
    expect(find.byKey(const Key('file_preview_next')), findsNothing,
        reason: '走到最后一张后右按钮收起');

    await tester.tap(find.byKey(const Key('file_preview_prev')));
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'two.png'), isTrue);
  });

  testWidgets('a text clip previews its body in the detail pane',
      (tester) async {
    const body = '移除 initState 的 setAudioContext 后, 非 mixin 的播放器 '
        'getter 的延迟重建副作用会在后台事件中凭空跑起来';
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _text('t1', body, serverTs: 2000),
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file_row_f1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('file_preview_text')), findsNothing,
        reason: 'a file clip keeps the type block — it has no local body');

    await tester.tap(find.byKey(const Key('file_row_t1')));
    await tester.pumpAndSettle();
    final preview = find.descendant(
      of: find.byKey(const Key('file_preview_pane')),
      matching: find.byType(SelectableText),
    );
    expect(preview, findsOneWidget,
        reason: '2026-11: the text body reads in the preview area, not just '
            'the truncated row label');
    expect(tester.widget<SelectableText>(preview).data, body);
  });

  // =========================================================================
  // F 预览① — the file panel's toolbar is ONE row: search (flex) + filter
  // =========================================================================

  testWidgets('the desktop toolbar keeps search and filter on one row',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    final search = tester.getRect(find.byType(TextField).first);
    final filter = tester.getRect(find.text(l10n.fileListFilterAll));

    expect(filter.center.dy, closeTo(search.center.dy, 2),
        reason: 'F 预览①: 搜索与筛选同一行（.tools 单行）');
    expect(filter.left, greaterThan(search.right), reason: 'F 预览①: 筛选在搜索框右侧');
    // F 预览①: the toolbar field carries the same shortcut caps as the rail —
    // and they sit INSIDE the field box (the old filled chip had no height of
    // its own, so the decorator's 48px suffix box dropped it below the border).
    final hint = find.descendant(
      of: find.byKey(const Key('file_list_toolbar')),
      matching: find.byType(QCopyKeyHint),
    );
    expect(hint, findsOneWidget, reason: 'F 预览①: .fsearch 尾部有 ⌘K / Ctrl K 键帽');
    expect(QCopyKeyHint.searchShortcutKeys.length, 2,
        reason: 'one cap for the modifier, one for K');
    final hintRect = tester.getRect(hint);
    expect(hintRect.bottom, lessThanOrEqualTo(search.bottom),
        reason: '键帽不得溢出输入框下沿');
    expect(hintRect.top, greaterThanOrEqualTo(search.top),
        reason: '键帽不得溢出输入框上沿');
    // One toolbar row only — the table header starts right below it.
    expect(tester.getTopLeft(find.byType(FileTable)).dy, lessThan(80),
        reason: 'F 预览①: 工具条只有一行，表格紧跟其下');
  });

  testWidgets('the phone band keeps the stacked search + filter (AC5)',
      (tester) async {
    _phoneViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    final search = tester.getRect(find.byType(TextField).first);
    final filter = tester.getRect(find.text(l10n.fileListFilterAll));

    expect(filter.top, greaterThanOrEqualTo(search.bottom),
        reason: 'AC5: 手机档维持搜索在上、筛选在下的旧版式');
    expect(find.byType(QCopyKeyHint), findsNothing,
        reason: 'AC5: the desktop-only shortcut caps stay off the phone band');
  });

  // =========================================================================
  // 方案 B / 2026-10 — rail 文件子分类 / 排序 / 视图切换 / 状态栏
  // =========================================================================

  testWidgets('the rail 文件 tab lists the four categories with their counts',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_railPageApp(
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'a.pdf', mime: 'application/pdf'),
          _fileItem(hash: 'f2', filename: 'b.zip', mime: 'application/zip'),
          _image('i1', 'c.png', serverTs: 2000),
          _text('t1', 'hello there', serverTs: 1500),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    // The page renders no sidebar column of its own any more.
    expect(find.byKey(const Key('file_category_sidebar')), findsNothing);
    expect(find.byKey(const Key('shell_file_categories')), findsOneWidget,
        reason: '2026-10: the categories are sub-items of the rail 文件 tab');
    for (final label in [
      l10n.fileNavAll,
      l10n.fileNavImage,
      l10n.fileNavText,
      l10n.fileNavFile,
    ]) {
      expect(
        find.descendant(
          of: find.byKey(const Key('shell_file_categories')),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: '2026-10: $label is one rail sub-item',
      );
    }
    // 2026-12 用户指令「将已收藏提到和文件同级别的菜单位置」: 已收藏 is a
    // rail tab of its own now — it no longer lives in this sub-tree.
    expect(find.byKey(const Key('file_nav_favorite')), findsNothing);
    expect(find.byKey(const Key('shell_nav_favorites')), findsOneWidget);

    // Counts: 全部 4 · 图片 1 · 文本 1 · 文件 3.
    expect(
      find.descendant(
        of: find.byKey(const Key('file_nav_all')),
        matching: find.text('4'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('file_nav_image')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('file_nav_file')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );

    // The rail keeps its own device facts at the bottom (pairing card +
    // sync line) — the old sidebar device card is gone with the column.
    expect(find.byKey(const Key('file_sidebar_device_card')), findsNothing);
    expect(find.byKey(const Key('shell_sync_status')), findsOneWidget);

    // Picking 图片 narrows the list to the picture.
    await tester.tap(find.byKey(const Key('file_nav_image')));
    await tester.pumpAndSettle();
    expect(rowNames(tester, ['a.pdf', 'b.zip', 'c.png', 'hello there']),
        ['c.png']);
  });

  // 2026-12 用户指令「将已收藏提到和文件同级别的菜单位置」: /favorites is a
  // destination of its own. It renders the SAME page with the slice fixed to
  // 已收藏 — text / image / file clips alike — and shares the list state
  // (sort, view, search, downloads) with the 文件 tab, so nothing is keyed
  // twice and nothing diverges between the two.
  testWidgets('the favorites route shows only the favorited clips',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    final store = _FakeLocalStore([
      _fileItem(
        hash: 'f1',
        filename: 'a.pdf',
        mime: 'application/pdf',
        pinned: true,
      ),
      _fileItem(hash: 'f2', filename: 'b.zip', mime: 'application/zip'),
      _image('i1', 'c.png', serverTs: 2000),
      _text('t1', 'hello there', serverTs: 1500, pinned: true),
    ]);
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(store: store, cache: cache),
      child: const FileListPage(category: FileCategoryNav.favorite),
    ));
    await tester.pumpAndSettle();

    expect(
      rowNames(tester, ['a.pdf', 'b.zip', 'c.png', 'hello there']),
      ['a.pdf', 'hello there'],
    );

    // The slice is a property of the ROUTE, never of the shared state: the
    // 文件 tab must not inherit it when the user switches back.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FileListPage)),
    );
    expect(
      container.read(fileListNotifierProvider).valueOrNull?.category,
      FileCategoryNav.all,
    );
  });

  testWidgets(
      'the favorites route with nothing favorited shows the favorites empty '
      'state — not 清除筛选', (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'a.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(category: FileCategoryNav.favorite),
    ));
    await tester.pumpAndSettle();

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    expect(find.byType(QCopyEmptyState), findsOneWidget);
    expect(find.text(l10n.emptyPinnedTitle), findsOneWidget);
    expect(find.byType(FileListNoResults), findsNothing,
        reason: 'no search or filter is active — there is nothing to clear');
  });

  // AC-T17-4 (PRD §8 E20): both routes render ONE list state, so a file's
  // transfer is the same fact on both pages — same status, same number — and
  // a transfer started on either page is on the other at once, no refresh.
  testWidgets('download_progress_is_shared_between_files_and_favorites_pages',
      (tester) async {
    final cache = _cacheStore();
    final download = _HoldingDownloadService();
    await _pumpTabShell(
      tester,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(
            hash: 'doc',
            filename: 'report.pdf',
            mime: 'application/pdf',
            serverTs: 3000,
            pinned: true,
          ),
          _fileItem(
            hash: 'zip',
            filename: 'bundle.zip',
            mime: 'application/zip',
            serverTs: 2000,
            pinned: true,
          ),
        ]),
        cache: cache,
        download: download,
      ),
    );
    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    final favoritesTab = find.byKey(const Key('shell_nav_favorites'));
    final filesTab = find.byKey(const Key('shell_nav_files'));

    // 文件: the favorited report is not local yet …
    await tester.tap(find.byKey(const Key('file_row_doc')));
    await tester.pumpAndSettle();
    expect(paneShows(tester, l10n.fileListStatusNotDownloaded), isTrue);

    // … and 「另存为」 on a blob that is not local starts its transfer.
    await tester.tap(find.byKey(const Key('file_preview_download')));
    await tester.pumpAndSettle();
    expect(download.started, ['doc']);
    expect(_rowShowsText(tester, 'doc', '42%'), isTrue,
        reason: '文件 shows the live transfer');
    expect(paneShows(tester, l10n.fileListStatusDownloading(42)), isTrue);

    // 已收藏: the very same transfer, the very same number, straight after
    // the switch — the fresh page reads the shared state and nothing else.
    await tester.tap(favoritesTab);
    await tester.pumpAndSettle();
    expect(_rowShowsText(tester, 'doc', '42%'), isTrue,
        reason: 'AC-T17-4: 一页开始下载，另一页立即可见');
    await tester.tap(find.byKey(const Key('file_row_doc')));
    await tester.pumpAndSettle();
    expect(paneShows(tester, l10n.fileListStatusDownloading(42)), isTrue,
        reason: 'AC-T17-4: 两页显示一致的下载状态与进度');

    // The transfer moves on while the user is on 已收藏 — seen at once.
    download.advanceTo('doc', 0.75);
    await tester.pump();
    expect(_rowShowsText(tester, 'doc', '75%'), isTrue);
    expect(paneShows(tester, l10n.fileListStatusDownloading(75)), isTrue);

    // 文件 reads the same number the moment the user switches back …
    await tester.tap(filesTab);
    await tester.pumpAndSettle();
    expect(_rowShowsText(tester, 'doc', '75%'), isTrue);

    // … and it holds the other way round too: a transfer started on 已收藏
    // is on 文件 at once.
    await tester.tap(favoritesTab);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('file_row_zip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('file_preview_download')));
    await tester.pumpAndSettle();
    expect(download.started, ['doc', 'zip']);
    await tester.tap(filesTab);
    await tester.pumpAndSettle();
    expect(_rowShowsText(tester, 'zip', '42%'), isTrue,
        reason: 'AC-T17-4: started on 已收藏, visible on 文件');
    expect(_rowShowsText(tester, 'doc', '75%'), isTrue);
  });

  // AC-T17-5 (PRD §8 E21): the search term rides the SHARED list state, not
  // the page that happened to be on screen when it was typed. Switching to
  // 文件 mounts a fresh page: its search box must show the term the list is
  // still filtered by — a list narrowed by a term nobody can see is the bug.
  testWidgets('favorites_page_shares_search_with_the_files_page',
      (tester) async {
    final cache = _cacheStore();
    final h = await _pumpTabShell(
      tester,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(
            hash: 'f1',
            filename: 'alpha.pdf',
            mime: 'application/pdf',
            serverTs: 4000,
          ),
          _fileItem(
            hash: 'f2',
            filename: 'hello.zip',
            mime: 'application/zip',
            serverTs: 3000,
          ),
          _text('t1', 'hello there', serverTs: 2000, pinned: true),
          _text('t2', 'goodbye', serverTs: 1000),
        ]),
        cache: cache,
      ),
    );
    const names = ['alpha.pdf', 'hello.zip', 'hello there', 'goodbye'];
    expect(rowNames(tester, names), names,
        reason: 'precondition: 文件 lists everything');
    expect(_searchText(tester), isEmpty);

    // 已收藏 → search there.
    await tester.tap(find.byKey(const Key('shell_nav_favorites')));
    await tester.pumpAndSettle();
    expect(h.tracker.topRouteName, Routes.favorites);
    expect(rowNames(tester, names), ['hello there']);

    await tester.enterText(find.byType(TextField).first, 'hello');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(_searchText(tester), 'hello');
    expect(rowNames(tester, names), ['hello there'],
        reason: 'the one favorited clip that matches the term');

    // 文件: a FRESH page over the same list state.
    await tester.tap(find.byKey(const Key('shell_nav_files')));
    await tester.pumpAndSettle();
    expect(h.tracker.topRouteName, Routes.files);

    // The term stayed in the shared list state …
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FileListPage)),
    );
    expect(
      container.read(fileListNotifierProvider).valueOrNull?.query,
      'hello',
      reason: 'AC-T17-5: 搜索词随列表状态保留',
    );
    // … the 文件 page's search box shows it …
    expect(
      _searchText(tester),
      'hello',
      reason: 'AC-T17-5: 文件页的搜索框回填该词 — an empty box over a '
          'narrowed list is exactly the bug',
    );
    // … and the rows are what that VISIBLE term matches.
    expect(rowNames(tester, names), ['hello.zip', 'hello there']);
  });

  // AC-T17-2, second half: unfavoriting ON the favorites page. The page is a
  // live view of the pinned slice, so the row leaves the moment the flag
  // flips — the row count follows, and the last one lands on the favorites
  // empty state. Nothing is deleted: 文件 still lists every clip.
  testWidgets('unfavoriting on the favorites page removes the row at once',
      (tester) async {
    final cache = _cacheStore();
    final store = _FakeLocalStore([
      _fileItem(
        hash: 'f1',
        filename: 'a.pdf',
        mime: 'application/pdf',
        serverTs: 4000,
        pinned: true,
      ),
      _fileItem(
        hash: 'i1',
        filename: 'c.png',
        mime: 'image/png',
        serverTs: 3000,
        pinned: true,
      ),
      _text('t1', 'hello there', serverTs: 2000, pinned: true),
      _fileItem(
        hash: 'f2',
        filename: 'b.zip',
        mime: 'application/zip',
        serverTs: 1000,
      ),
    ]);
    final h = await _pumpTabShell(
      tester,
      overrides: [
        ..._baseOverrides(store: store, cache: cache),
        fileListToggleFavoriteProvider.overrideWithValue(
          ToggleFavorite(localStore: store, ledger: ClipLedger()),
        ),
        outboxSyncProvider.overrideWithValue(
          _RecordingOutboxSync(store),
        ),
      ],
    );
    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    const names = ['a.pdf', 'c.png', 'hello there', 'b.zip'];
    expect(_tableRows(tester, names), names,
        reason: 'precondition: 文件 lists all four clips');

    // 已收藏: the three favorited clips, and only those.
    await tester.tap(find.byKey(const Key('shell_nav_favorites')));
    await tester.pumpAndSettle();
    expect(h.tracker.topRouteName, Routes.favorites);
    expect(_tableRows(tester, names), ['a.pdf', 'c.png', 'hello there']);
    expect(find.text(l10n.fileStatusBarTotal(3)), findsOneWidget);

    // 取消收藏 one of them. (The docked detail pane keeps showing the clip
    // that was just unfavorited — the selection is not validated against
    // the visible slice. Not asserted here: see the T-17 report.)
    await _unfavoriteViaPane(tester, 't1');

    expect(_tableRows(tester, names), ['a.pdf', 'c.png'],
        reason: 'AC-T17-2: 该条立即离开页面');
    expect(
      find.descendant(
        of: find.byKey(const Key('file_status_bar')),
        matching: find.textContaining(l10n.fileStatusBarTotal(2)),
      ),
      findsOneWidget,
      reason: 'AC-T17-2: 计数变为 2',
    );

    // The other two follow; the last one lands on the favorites empty state.
    await _unfavoriteViaPane(tester, 'f1');
    await _unfavoriteViaPane(tester, 'i1');
    expect(find.byType(QCopyEmptyState), findsOneWidget);
    expect(find.text(l10n.emptyPinnedTitle), findsOneWidget);
    expect(find.byKey(const Key('file_status_bar')), findsNothing,
        reason: 'nothing is left to count');

    // Nothing was deleted — 文件 still lists all four.
    await tester.tap(find.byKey(const Key('shell_nav_files')));
    await tester.pumpAndSettle();
    expect(h.tracker.topRouteName, Routes.files);
    expect(_tableRows(tester, names), names);
  });

  /// AC-T15-5 / E19: the LAST favorite leaving lands on the favorites
  /// empty state in place — no navigation away, no error.
  testWidgets(
    'unfavoriting_the_last_item_shows_the_empty_state',
    (tester) async {
      final cache = _cacheStore();
      final store = _FakeLocalStore([
        _text('only', 'the last favorite', serverTs: 5000, pinned: true),
        _fileItem(
          hash: 'f9',
          filename: 'plain.zip',
          mime: 'application/zip',
          serverTs: 1000,
        ),
      ]);
      final h = await _pumpTabShell(
        tester,
        overrides: [
          ..._baseOverrides(store: store, cache: cache),
          fileListToggleFavoriteProvider.overrideWithValue(
            ToggleFavorite(localStore: store, ledger: ClipLedger()),
          ),
          outboxSyncProvider.overrideWithValue(
            _RecordingOutboxSync(store),
          ),
        ],
      );
      final l10n =
          AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
      const names = ['the last favorite', 'plain.zip'];
      expect(_tableRows(tester, names), names);

      await tester.tap(find.byKey(const Key('shell_nav_favorites')));
      await tester.pumpAndSettle();
      expect(_tableRows(tester, names), ['the last favorite']);

      await _unfavoriteViaPane(tester, 'only');

      expect(find.byType(QCopyEmptyState), findsOneWidget);
      expect(find.text(l10n.emptyPinnedTitle), findsOneWidget);
      expect(h.tracker.topRouteName, Routes.favorites,
          reason: 'E19: the page stays put');
      // 文件 keeps its rows.
      await tester.tap(find.byKey(const Key('shell_nav_files')));
      await tester.pumpAndSettle();
      expect(_tableRows(tester, names), names);
    },
  );

  /// P2-1: at the favorite load limit the header shows the cap hint.
  testWidgets(
    'favorite_cap_hint_shows_at_the_limit',
    (tester) async {
      final cache = _cacheStore();
      final store = _FakeLocalStore([
        for (var i = 0; i < kFavoriteLoadLimit; i++)
          _fileItem(
            hash: 'fav$i',
            filename: 'fav-$i.pdf',
            mime: 'application/pdf',
            serverTs: 10000 + i,
            pinned: true,
          ),
      ]);
      final h = await _pumpTabShell(
        tester,
        overrides: [
          ..._baseOverrides(store: store, cache: cache),
        ],
      );
      final l10n =
          AppLocalizations.of(tester.element(find.byType(FileListPage)))!;

      await tester.tap(find.byKey(const Key('shell_nav_favorites')));
      await tester.pumpAndSettle();

      expect(find.byTooltip(l10n.favoriteCapHint), findsOneWidget,
          reason: 'P2-1: 收藏达到上限时，分组头旁出现提示');
      expect(h.tracker.topRouteName, Routes.favorites);
    },
  );

  testWidgets('the sort flyout reorders the rows', (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(
            hash: 'old',
            filename: 'old.bin',
            mime: 'application/octet-stream',
            serverTs: 1000,
          ),
          _fileItem(
            hash: 'new',
            filename: 'new.bin',
            mime: 'application/octet-stream',
            serverTs: 3000,
          ),
          _fileItem(
            hash: 'big',
            filename: 'big.bin',
            mime: 'application/octet-stream',
            serverTs: 2000,
            size: 5 * 1024 * 1024,
          ),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    final names = ['old.bin', 'new.bin', 'big.bin'];
    expect(rowNames(tester, names), ['new.bin', 'big.bin', 'old.bin'],
        reason: 'default: newest first');

    // 最旧优先 — the anchor carries the active label, so tapping it opens
    // the flyout and the item below it is the pick.
    await tester.tap(find.text(l10n.fileSortNewest));
    await tester.pumpAndSettle();
    expect(find.text(l10n.fileSortOldest), findsOneWidget);
    await tester.tap(find.text(l10n.fileSortOldest));
    await tester.pumpAndSettle();
    expect(rowNames(tester, names), ['old.bin', 'big.bin', 'new.bin']);

    // 按大小（大 → 小）
    await tester.tap(find.text(l10n.fileSortOldest));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.fileSortSize));
    await tester.pumpAndSettle();
    expect(rowNames(tester, names), ['big.bin', 'new.bin', 'old.bin']);
  });

  testWidgets('the view toggle swaps the table for the thumbnail grid',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'a.pdf', mime: 'application/pdf'),
          _fileItem(hash: 'f2', filename: 'b.zip', mime: 'application/zip'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(FileTable), findsOneWidget);
    expect(find.byType(FileGridView), findsNothing);

    await tester.tap(find.byKey(const Key('file_toolbar_view_toggle')));
    await tester.pumpAndSettle();

    expect(find.byType(FileGridView), findsOneWidget);
    expect(find.byType(FileTable), findsNothing);
    expect(find.byKey(const Key('file_tile_f1')), findsOneWidget);
    expect(find.byKey(const Key('file_tile_f2')), findsOneWidget);
  });

  testWidgets('the status bar counts the rows and the selection',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'a.pdf', mime: 'application/pdf'),
          _fileItem(hash: 'f2', filename: 'b.zip', mime: 'application/zip'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    final l10n =
        AppLocalizations.of(tester.element(find.byType(FileListPage)))!;
    final summary = find.byKey(const Key('file_status_bar_summary'));
    expect(find.text(l10n.fileStatusBarTotal(2)), findsOneWidget);

    await tester.tap(find.byKey(const Key('file_row_f1')));
    await tester.pumpAndSettle();

    final text = tester.widget<Text>(summary).data!;
    // 524288 B → '512.0 KB'; the wording itself is the l10n contract.
    expect(text, startsWith(l10n.fileStatusBarTotal(2)));
    expect(text, contains(l10n.fileStatusBarSelected(1, '512.0 KB')));
  });

  // =========================================================================
  // 方案 B — 键盘导航（← → ↑ ↓ / Enter）
  // =========================================================================

  testWidgets('↑↓ walk the rows and the detail pane follows', (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(
              hash: 'f1',
              filename: 'one.pdf',
              mime: 'application/pdf',
              serverTs: 1000),
          _fileItem(
              hash: 'f2',
              filename: 'two.zip',
              mime: 'application/pdf',
              serverTs: 2000),
          _fileItem(
            hash: 'f3',
            filename: 'three.png',
            mime: 'application/pdf',
            serverTs: 3000,
          ),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    // Newest first: three → two → one.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'three.png'), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'two.zip'), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'three.png'), isTrue);

    // 到头停在边界，不循环：再按 ↑ 仍然停在第一行。
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'three.png'), isTrue);

    // ← / → also step one row in the list view.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'two.zip'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'three.png'), isTrue);

    // 末尾同样不循环。
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'one.pdf'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'one.pdf'), isTrue);
  });

  testWidgets('Enter copies the selected item to the clipboard',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    final clipboard = _FakeClipboard();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _text('t1', 'clipboard payload', serverTs: 1000),
          _fileItem(hash: 'f1', filename: 'a.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
        clipboard: clipboard,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    // Walk to the text row (newest first: a.pdf, then the text clip)...
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'clipboard payload'), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(clipboard.written, ['clipboard payload']);
  });

  testWidgets('the grid moves by one card (← →) and by one row (↑ ↓)',
      (tester) async {
    _desktopViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.desktop,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(
              hash: 'f1',
              filename: 'one.pdf',
              mime: 'application/pdf',
              serverTs: 1000),
          _fileItem(
              hash: 'f2',
              filename: 'two.pdf',
              mime: 'application/pdf',
              serverTs: 2000),
          _fileItem(
              hash: 'f3',
              filename: 'three.pdf',
              mime: 'application/pdf',
              serverTs: 3000),
          _fileItem(
              hash: 'f4',
              filename: 'four.pdf',
              mime: 'application/pdf',
              serverTs: 4000),
        ]),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('file_toolbar_view_toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(FileGridView), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'four.pdf'), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'three.pdf'), isTrue);

    // ↑ from index 1 steps back to index 0 (a negative step clamps).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'four.pdf'), isTrue);

    // ↓ steps a whole row (3 columns at this width): 0 → 3.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(paneShows(tester, 'one.pdf'), isTrue);
  });

  // =========================================================================
  // FR-3 (2026-12) — the mobile glass shell's phone files page (kit `.flist`)
  // =========================================================================

  Finder mobileRow(String hash) => find.byKey(ValueKey('mobile_file_$hash'));

  /// The three clips of the mobile files tests: a document, an image and a
  /// favourited archive.
  List<RecentItem> mobileClips() => [
        _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        _image('i1', 'shot.png', serverTs: 2000),
        _fileItem(
          hash: 'p1',
          filename: 'pin.zip',
          mime: 'application/zip',
          pinned: true,
        ),
      ];

  testWidgets(
      'mobile shell: ONE scroller — large title, chip strip, `.mrow` rows, '
      'no in-page search field', (tester) async {
    _phoneViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.mobile,
      overrides: _baseOverrides(
        store: _FakeLocalStore(mobileClips()),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    // The page scroller spans the WHOLE window — the shell chrome floats
    // over it (kit `.pages`).
    expect(
      tester.getRect(find.byKey(const Key('file_list_mobile_scroll'))),
      const Rect.fromLTWH(0, 0, 400, 900),
    );
    // kit `.frame.mobile .pages>*{padding:66px 16px …}`: the large title
    // (own 4px inset) sits 66 down and 20 in.
    final title = tester.getRect(find.byType(MobileLargeTitle));
    expect(title.top, QCopyGlassDimens.mobileContentTop);
    expect(title.left, QCopyGlassDimens.mobileContentSide);
    expect(
      find.descendant(
        of: find.byType(MobileLargeTitle),
        matching: find.text('Files'),
      ),
      findsOneWidget,
    );
    // The kit's phone files page has NO search field — the shell's search
    // circle is the global search.
    expect(find.byType(TextField), findsNothing);

    // The chip strip: 「全部 N」 + one chip per filter value.
    for (final label in ['All 3', 'Documents', 'Images', 'Archives', 'Other']) {
      expect(find.byKey(ValueKey('glass_chip_$label')), findsOneWidget,
          reason: 'chip 「$label」');
    }
    expect(
      find.byKey(const ValueKey('glass_chip_All 3')),
      findsOneWidget,
      reason: 'the 「全部」 chip carries the total (kit `全部内容 146`)',
    );

    // Every clip is a `.mrow`: 64 tall, inset with the page's 16px.
    for (final hash in ['f1', 'i1', 'p1']) {
      final rect = tester.getRect(mobileRow(hash));
      expect(rect.height, QCopyGlassDimens.mobileRowHeight, reason: hash);
      expect(rect.left, QCopyGlassDimens.mobileContentSide, reason: hash);
      expect(rect.right, 400 - QCopyGlassDimens.mobileContentSide,
          reason: hash);
    }
    // 文件 keeps its 已收藏 / 近期 section heads.
    expect(find.byKey(const Key('file_list_pinned_header')), findsOneWidget);
    expect(find.byKey(const Key('file_list_recent_header')), findsOneWidget);
    // Only the favourited clip wears the star.
    expect(
      find.descendant(of: mobileRow('p1'), matching: find.byIcon(Icons.star)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: mobileRow('f1'), matching: find.byIcon(Icons.star)),
      findsNothing,
    );
  });

  testWidgets('mobile shell: a chip narrows the rows and takes the selection',
      (tester) async {
    _phoneViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.mobile,
      overrides: _baseOverrides(
        store: _FakeLocalStore(mobileClips()),
        cache: cache,
      ),
      child: const FileListPage(),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('glass_chip_Images')));
    await tester.pumpAndSettle();

    expect(mobileRow('i1'), findsOneWidget);
    expect(mobileRow('f1'), findsNothing, reason: 'a document is filtered out');
    // The chip row is the FR-8 shared selection surface: the tapped chip is
    // the SELECTED semantics node (InkWell nests its own Semantics inside,
    // so the chip's node is found by its label).
    final semantics = tester.widgetList<Semantics>(
      find.ancestor(
        of: find.byKey(const ValueKey('glass_chip_Images')),
        matching: find.byType(Semantics),
      ),
    );
    final chip = semantics.firstWhere((s) => s.properties.label == 'Images');
    expect(chip.properties.selected, isTrue);
    expect(chip.properties.button, isTrue);
  });

  testWidgets('mobile shell: the favourites route is a flat starred list',
      (tester) async {
    _phoneViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.mobile,
      overrides: _baseOverrides(
        store: _FakeLocalStore(mobileClips()),
        cache: cache,
      ),
      child: const FileListPage(category: FileCategoryNav.favorite),
    ));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(MobileLargeTitle),
        matching: find.text('Favorites'),
      ),
      findsOneWidget,
    );
    // Kit `FAVS`: every row is a favourite — no section heads.
    expect(find.byKey(const Key('file_list_pinned_header')), findsNothing);
    expect(find.byKey(const Key('file_list_recent_header')), findsNothing);
    expect(mobileRow('p1'), findsOneWidget);
    expect(mobileRow('f1'), findsNothing);
    expect(
      find.descendant(of: mobileRow('p1'), matching: find.byIcon(Icons.star)),
      findsOneWidget,
    );
  });

  testWidgets(
      'mobile shell: while the store loads, the page frame is already there '
      'with `.mrow` placeholders in place of the rows', (tester) async {
    _phoneViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.mobile,
      overrides: _baseOverrides(
        store: _FakeLocalStore(mobileClips()),
        cache: cache,
      ),
      child: const FileListPage(),
    ));

    // First frame — the store read is still in flight.
    expect(find.byKey(const Key('file_list_mobile_skeleton')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MobileLargeTitle),
        matching: find.text('Files'),
      ),
      findsOneWidget,
      reason: 'the large title does not wait for the rows',
    );
    expect(
      find.byKey(const ValueKey('glass_chip_All')),
      findsOneWidget,
      reason: 'bare 「全部」 label while the count is unknown',
    );
    expect(find.byKey(const ValueKey('glass_chip_Images')), findsOneWidget);
    // The placeholder list is a lazy sliver: the rows the viewport shows
    // are built (here ~11 of the 14), the rest materialise on scroll.
    for (var i = 0; i < 8; i++) {
      expect(find.byKey(ValueKey('mobile_file_skeleton_$i')), findsOneWidget,
          reason: 'placeholder row $i');
    }
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(mobileRow('f1'), findsNothing);

    // Loaded: the placeholders give way to the real rows on the same frame.
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('file_list_mobile_skeleton')), findsNothing);
    expect(mobileRow('f1'), findsOneWidget);
    expect(find.byKey(const ValueKey('glass_chip_All 3')), findsOneWidget);
  });

  testWidgets(
      'mobile shell: empty favourites keeps the large title above the state',
      (tester) async {
    _phoneViewport(tester);
    final cache = _cacheStore();
    await tester.pumpWidget(_shellApp(
      mode: QCopyShellMode.mobile,
      overrides: _baseOverrides(
        store: _FakeLocalStore([
          _fileItem(hash: 'f1', filename: 'alpha.pdf', mime: 'application/pdf'),
        ]),
        cache: cache,
      ),
      child: const FileListPage(category: FileCategoryNav.favorite),
    ));
    await tester.pumpAndSettle();

    final title = tester.getRect(find.byType(MobileLargeTitle));
    final state = tester.getRect(find.text('No favorites yet'));
    expect(title.top, QCopyGlassDimens.mobileContentTop);
    expect(state.top, greaterThan(title.bottom));
  });
}
