// 方案 B (2026-11): Desktop file page — 「专业紧凑列表」.
//
// Layout (desktop / tablet bands, rail mounted):
//   ┌──────────────────────────────┬───────────────┐
//   │ 工具条（搜索/筛选/排序/视图） │ 详情 / 预览栏 │
//   │ 名称 | 类型 | 大小 | 时间     │ 缩略图（浅底）│
//   │ …                            │ 元信息        │
//   │                              │ 复制 / 打开   │
//   ├──────────────────────────────┤               │
//   │ 状态栏：N 项 · 已选 M 项      │               │
//   └──────────────────────────────┴───────────────┘
//
// The content categories (全部内容 / 图片 / 文本 / 文件) are the shell
// rail's sub-items under the 文件 tab — see ShellFileCategories; the page
// renders no sidebar column of its own any more. 已收藏 is a rail tab of its
// own (2026-12): the /favorites route mounts this same page with
// [FileListPage.category] fixed, so both routes share one list state.
//
// The phone band (compact, no shell rail) keeps the legacy single-column
// list verbatim — zero regression (AC5).
//
// Keyboard (方案 B):
//   ↑ ↓ ← →  move the cursor between rows (grid: ← → by one, ↑ ↓ by a row;
//            list: every arrow steps one row); the cursor stops at the ends,
//            never wraps; the selection scrolls itself into view.
//   Enter    复制 to the clipboard (the pane's primary action).
//   ⌘/Ctrl F focus search · Esc clear search / close · ⌘P pin · ⌘⌫ delete.
// Every other key is left IGNORED so the shell's own shortcuts keep working.
// ⌘/Ctrl F is the page's own take on the search shortcut: the page's focus
// node handles it BEFORE the shell sees it, so this field wins over the
// shell's search panel while the file list is on screen.
library;

import 'dart:async';
import 'dart:convert' show utf8;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart'
    show imagePreviewStoreProvider, openClipProvider, StoreUnavailableError;
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/shell/shell_scrim.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/open_clip.dart' show OpenClip;
import 'package:qcopy_app/platform/mobile/kernel_mobile_download_service.dart'
    show downloadStorageKeyOf;
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show
        ClipImageCopyStatus,
        bubblePreviewProvider,
        copyClipImageToPasteboard,
        downloadCacheStoreProvider,
        mobileDownloadServiceProvider,
        previewBytesProvider;
import 'package:qcopy_app/features/files/widgets/file_status_badge.dart';
import 'package:qcopy_app/features/files/widgets/file_grid_view.dart';
import 'package:qcopy_app/features/files/widgets/file_preview_pane.dart';
import 'package:qcopy_app/features/files/widgets/file_row_meta.dart';
import 'package:qcopy_app/features/files/widgets/file_status_bar.dart';
import 'package:qcopy_app/features/files/widgets/file_table.dart';
import 'package:qcopy_app/features/files/widgets/file_toolbar.dart';
import 'package:qcopy_app/features/files/widgets/mobile_file_row.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_chips.dart';
import 'package:qcopy_app/presentation/shared/widgets/glass_skeleton.dart'
    show GlassSkeletonPulse;
import 'package:qcopy_app/core/shell/mobile_shell.dart' show MobileLargeTitle;
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/files/widgets/file_empty_states.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_unpaired_state.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_file_palette.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_item_actions.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer.dart';
import 'package:qcopy_app/presentation/shared/widgets/image_viewer_overlay.dart'
    show showAppImageViewer;
import 'package:qcopy_app/presentation/shared/widgets/qcopy_context_menu.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_filter_menu.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_item_row.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_section_header.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_state_views.dart'
    show QCopyEmptyState;
import 'package:qcopy_sync/qcopy_sync.dart';

/// Window width (UI §7.6.1: 720 x 560).
const double kFileListWindowWidth = 720;

/// Window height (UI §7.6.1).
const double kFileListWindowHeight = 560;

/// How long the "Deleted · Undo" snackbar stays up (functional, not motion).
const Duration _kDeletedToastDuration = Duration(seconds: 3);

/// Two taps on the same row inside this window count as a double tap (open).
const Duration _kDoubleTapWindow = Duration(milliseconds: 350);

/// The file list page (T-24 / 方案 B).
///
/// Wrap in a desktop window. [onClose] is called on ⌘W / close button.
/// [initialFocusKey] sets the notification-jump target (UI §7.6.1 entry 2).
/// [category] fixes the slice the route shows (the /favorites route).
class FileListPage extends ConsumerStatefulWidget {
  /// Creates the file list page.
  const FileListPage({
    super.key,
    this.onClose,
    this.initialFocusKey,
    this.category,
  });

  /// Called when the user dismisses the window.
  final VoidCallback? onClose;

  /// Dedup hash of the file to scroll to and highlight on open
  /// (notification jump-to, UI §7.6.1 entry 2 / AC-T24-5).
  final String? initialFocusKey;

  /// The slice this route is fixed to; null follows the rail's 文件
  /// sub-items (the notifier's own `category`).
  ///
  /// The /favorites route passes [FileCategoryNav.favorite]: the page then
  /// renders the favorited clips only — text / image / file alike — whatever
  /// the shared list state's category is. The choice is never written back
  /// (see [_view]), so switching to the 文件 tab cannot inherit it, while
  /// sort / view / search / downloads stay the one shared state either way.
  final FileCategoryNav? category;

  @override
  ConsumerState<FileListPage> createState() => _FileListPageState();
}

class _FileListPageState extends ConsumerState<FileListPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _scrollController = ScrollController();

  /// Set once the search box has been seeded from the shared list state
  /// (AC-T17-5) — see [_seedSearchBox].
  bool _searchSeeded = false;

  /// Stable key per row / tile — [Scrollable.ensureVisible] needs the row's
  /// own context when the keyboard moves the cursor.
  final Map<String, GlobalKey> _rowKeys = <String, GlobalKey>{};

  /// Double-tap detection (a row tap selects instantly; a second tap inside
  /// [_kDoubleTapWindow] opens the item).
  String? _lastTapHash;
  DateTime? _lastTapAt;

  /// Width the middle pane was last laid out at — the grid's column count
  /// (and therefore ↑/↓'s step) comes from it.
  double _listWidth = 0;

  /// Hashes whose completion already opened the save dialog (once each).
  final Set<String> _saveAsOffered = <String>{};

  /// 「打开」落在未缓存文件上的等待者（需求 6）：下载到终态时由 build 里的
  /// ref.listen 结算并自动打开一次；dispose 时全部放行，页面销毁不挂 future。
  final Map<String, Completer<bool>> _openWaiters = <String, Completer<bool>>{};

  /// `ref` is already dead by [dispose], and a leftover rail scrim must still
  /// be released — so the controller is captured while alive.
  /// (The page never *watches* it, which is what makes a dispose write legal.)
  StateController<ShellScrim?>? _scrim;

  late final AnimationController _enterController;
  late final Animation<double> _fadeAnimation;

  /// -1 until the keyboard or a tap actually moves the cursor — painting row
  /// 0 as selected on open just looked like a stuck highlight.
  int _cursorIndex = -1;
  bool _animationsInitialized = false;
  String? _highlightKey;

  // -- Lifecycle ----------------------------------------------------------

  @override
  void initState() {
    super.initState();
    _highlightKey = widget.initialFocusKey;

    _scrim = ref.read(shellScrimProvider.notifier);
    _enterController = AnimationController(
      vsync: this,
      duration: QCopyMotion.normal,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _enterController,
      curve: QCopyMotion.easeOut,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_animationsInitialized) {
      _animationsInitialized = true;
      if (_disableAnimations) {
        _enterController.value = 1.0;
      } else {
        _enterController.forward();
      }
    }
  }

  @override
  void dispose() {
    for (final waiter in _openWaiters.values) {
      if (!waiter.isCompleted) waiter.complete(false);
    }
    _openWaiters.clear();
    // 切 tab / 关窗离开本页时，任何残留的 rail 蒙层一起收掉。
    _scrim?.state = null;
    _searchController.dispose();
    _searchFocus.dispose();
    _scrollController.dispose();
    _enterController.dispose();
    super.dispose();
  }

  bool get _disableAnimations => MediaQuery.disableAnimationsOf(context);

  // -- Row keys / scrolling ----------------------------------------------

  /// The stable key of one row (created on first use, kept for the page's
  /// lifetime so a rebuild never loses the row's context).
  GlobalKey _rowKeyFor(String dedupHash) =>
      _rowKeys.putIfAbsent(dedupHash, () => GlobalKey());

  /// Scrolls [dedupHash] into view after the cursor moved.
  ///
  /// Primary path: [Scrollable.ensureVisible] on the row's own context (exact
  /// for every row height). Fallback: an index-derived offset estimate for
  /// the rows a lazy list has not built yet (a big jump).
  void _ensureVisible(String dedupHash, int index) {
    final context = _rowKeys[dedupHash]?.currentContext;
    if (context != null) {
      Scrollable.ensureVisible(
        context,
        duration: _disableAnimations ? Duration.zero : QCopyMotion.fast,
        curve: QCopyMotion.easeOut,
        alignment: 0.5,
      );
      return;
    }
    _scrollToIndex(index);
  }

  void _scrollToIndex(int index) {
    if (!_scrollController.hasClients) return;
    final step = ref.read(fileListNotifierProvider).valueOrNull?.view ==
            FileViewMode.grid
        ? QCopyFilePalette.gridCardHeight + kFileGridSpacing
        : QCopyDesktopDimens.fileTileHeight;
    final target =
        (index * step).clamp(0.0, _scrollController.position.maxScrollExtent);
    if (_disableAnimations) {
      _scrollController.jumpTo(target);
    } else {
      _scrollController.animateTo(
        target,
        duration: QCopyMotion.fast,
        curve: QCopyMotion.easeOut,
      );
    }
  }

  // -- Actions -----------------------------------------------------------

  void _onSearchChanged(String value) {
    ref.read(fileListNotifierProvider.notifier).setQuery(value);
    _setCursor(-1);
  }

  /// Back-fills the search box from the shared list state (AC-T17-5).
  ///
  /// The search term is a property of the list state both routes render;
  /// the text controller is this page's own. A page mounted while a query
  /// is already active — 文件 after searching on 已收藏 — would otherwise
  /// open with an EMPTY box over a narrowed list. Seeded once, on the first
  /// data this page sees; typing afterwards is never overwritten by the
  /// debounce's lagging echo.
  void _seedSearchBox(AsyncValue<FileListViewState> asyncState) {
    if (_searchSeeded || !asyncState.hasValue) return;
    _searchSeeded = true;
    final query = asyncState.valueOrNull?.query ?? '';
    if (query.isEmpty || _searchController.text.isNotEmpty) return;
    _searchController.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(fileListNotifierProvider.notifier).setQuery('');
    _setCursor(-1);
  }

  /// 清除筛选: query + type filter + sidebar category — everything a
  /// 「没有匹配的内容」 empty state can offer.
  void _resetFilters() {
    _searchController.clear();
    final notifier = ref.read(fileListNotifierProvider.notifier);
    notifier.setQuery('');
    notifier.setFilter(FileFilterType.all);
    notifier.setCategory(FileCategoryNav.all);
    _setCursor(-1);
  }

  void _setFilter(FileFilterType filter) {
    ref.read(fileListNotifierProvider.notifier).setFilter(filter);
    _setCursor(-1);
  }

  void _setSort(FileSortMode sort) {
    ref.read(fileListNotifierProvider.notifier).setSort(sort);
    _setCursor(-1);
  }

  void _setView(FileViewMode view) {
    ref.read(fileListNotifierProvider.notifier).setView(view);
    _setCursor(-1);
  }

  void _setCursor(int index) {
    if (_cursorIndex == index) return;
    setState(() => _cursorIndex = index);
  }

  /// Selects [item] (single tap / keyboard cursor): the row highlights, the
  /// detail pane follows, the status bar counts it.
  void _selectItem(RecentItem item) {
    ref.read(filePreviewSelectionProvider.notifier).state = item.dedupHash;
    final index = _cursorIndex;
    if (index >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _ensureVisible(item.dedupHash, index);
      });
    }
  }

  /// 预览栏翻页：把光标与选中一起移到筛选结果里的另一行，列表跟着滚过去。
  void _jumpToRow(RecentItem item) {
    _setCursor(_visibleItems.indexWhere((i) => i.dedupHash == item.dedupHash));
    _selectItem(item);
  }

  /// Row tap: selects instantly; a second tap on the same row opens it.
  void _onRowTap(RecentItem item) {
    final now = DateTime.now();
    final isDoubleTap = _lastTapHash == item.dedupHash &&
        _lastTapAt != null &&
        now.difference(_lastTapAt!) < _kDoubleTapWindow;
    _lastTapHash = item.dedupHash;
    _lastTapAt = now;

    final items = _visibleItems;
    _setCursor(items.indexWhere((i) => i.dedupHash == item.dedupHash));
    _selectItem(item);
    if (isDoubleTap) unawaited(_openItem(item));
  }

  void _startDownload(String dedupHash) {
    ref.read(fileListNotifierProvider.notifier).startDownload(dedupHash);
  }

  void _cancelDownload(String dedupHash) {
    ref.read(fileListNotifierProvider.notifier).cancelDownload(dedupHash);
  }

  void _retryDownload(String dedupHash) {
    ref.read(fileListNotifierProvider.notifier).retryDownload(dedupHash);
  }

  Future<void> _togglePin(RecentItem item) async {
    await ref.read(fileListNotifierProvider.notifier).togglePin(item);
  }

  Future<void> _deleteItem(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    await ref.read(fileListNotifierProvider.notifier).delete(item);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.fileListDeletedToast),
          duration: _kDeletedToastDuration,
          action: SnackBarAction(
            label: l10n.fileListUndo,
            onPressed: () async {
              await ref.read(fileListLocalStoreProvider).upsert(item);
              await ref.read(fileListNotifierProvider.notifier).refresh();
            },
          ),
        ),
      );
    }
  }

  /// 复制 (方案 B's primary action, also Enter): text clips copy their text,
  /// file / image clips copy the local path of their cached blob — the
  /// clipboard seam is text-only (A-ARCH-4). A blob that is not local yet is
  /// fetched first, then copied on arrival.
  Future<void> _copyItem(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    if (item.type == ClipItemType.text) {
      final payload = item.payload ?? '';
      if (payload.isEmpty) return;
      ref.read(clipboardProvider).writeText(payload);
      _showSnack(l10n.copiedSnackbar);
      return;
    }
    final store = ref.read(downloadCacheStoreProvider);
    final landed =
        await store.has(item.dedupHash) ? true : await _downloadThenAwait(item);
    if (!landed || !mounted) {
      _showSnack(l10n.fileListCopyUnavailable);
      return;
    }
    final path = await store.pathFor(item.dedupHash);
    ref.read(clipboardProvider).writeText(path);
    _showSnack(l10n.copiedSnackbar);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // -- Keyboard ----------------------------------------------------------

  /// The list state THIS route renders: the notifier's state with its
  /// category swapped for [FileListPage.category] when the route fixes one
  /// (the /favorites route). Pure — the shared state is never written, so
  /// the two routes differ only in what they show, never in what they hold.
  FileListViewState? _view(FileListViewState? state) =>
      state == null || widget.category == null
          ? state
          : state.copyWith(category: widget.category);

  /// The rows the keyboard walks (the same list the surface renders).
  List<RecentItem> get _visibleItems =>
      _view(ref.read(fileListNotifierProvider).valueOrNull)?.visibleItems ??
      const <RecentItem>[];

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final state = _view(ref.read(fileListNotifierProvider).valueOrNull);
    if (state == null) return KeyEventResult.ignored;
    final items = state.visibleItems;
    if (items.isEmpty) return KeyEventResult.ignored;

    final key = event.logicalKey;
    // ⌘ on macOS, Ctrl on Windows — same shortcut, platform modifier.
    final isMeta = HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isControlPressed;

    final step = _stepForKey(key, state.view);
    if (step != null) {
      _moveCursor(items, step);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter) {
      final item = _selectedItem(state);
      if (item != null) unawaited(_copyItem(item));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_searchController.text.isNotEmpty) {
        _clearSearch();
      } else {
        widget.onClose?.call();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyP && isMeta) {
      final item = _selectedItem(state);
      if (item != null) unawaited(_togglePin(item));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace && isMeta) {
      final item = _selectedItem(state);
      if (item != null) unawaited(_deleteItem(item));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF && isMeta) {
      _searchFocus.requestFocus();
      return KeyEventResult.handled;
    }
    // Everything else (Ctrl K, tab, …) belongs to the shell.
    return KeyEventResult.ignored;
  }

  /// How far [key] moves the cursor, or null when the key is not a cursor
  /// key. Grid: ← → step one card, ↑ ↓ step one ROW. List: every arrow
  /// steps one row.
  int? _stepForKey(LogicalKeyboardKey key, FileViewMode view) {
    if (view == FileViewMode.grid) {
      final columns = fileGridColumnsFor(_listWidth);
      return switch (key) {
        LogicalKeyboardKey.arrowRight => 1,
        LogicalKeyboardKey.arrowLeft => -1,
        LogicalKeyboardKey.arrowDown => columns,
        LogicalKeyboardKey.arrowUp => -columns,
        _ => null,
      };
    }
    return switch (key) {
      LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowLeft => -1,
      _ => null,
    };
  }

  /// Moves the cursor by [step], CLAMPED at both ends (方案 B: 到头时停在
  /// 边界，不循环), then scrolls the new row into view.
  void _moveCursor(List<RecentItem> items, int step) {
    final current = _cursorIndex;
    // No cursor yet → any arrow lands on the first row.
    final next = current < 0 ? 0 : (current + step).clamp(0, items.length - 1);
    if (next == current) return;
    final item = items[next];
    _setCursor(next);
    ref.read(filePreviewSelectionProvider.notifier).state = item.dedupHash;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ensureVisible(item.dedupHash, next);
    });
  }

  /// The item the cursor / selection points at.
  RecentItem? _selectedItem(FileListViewState state) {
    final hash = ref.read(filePreviewSelectionProvider);
    if (hash != null) {
      for (final item in state.items) {
        if (item.dedupHash == hash) return item;
      }
    }
    final items = state.visibleItems;
    if (_cursorIndex >= 0 && _cursorIndex < items.length) {
      return items[_cursorIndex];
    }
    return null;
  }

  // -- Build -------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final asyncState = ref.watch(fileListNotifierProvider);
    // A page mounted over an active query shows the term it filters by.
    _seedSearchBox(asyncState);
    final selectedHash = ref.watch(filePreviewSelectionProvider);
    final style = QCopyStyleProfile.of(context);
    final compact = style.density == QCopyAdaptiveDensity.compact;

    // 2026-10: a download reaching `done` opens the system save dialog once
    // per item (下载 = 选保存位置). Items already done when the page opens are
    // seeded silently — reopening the list must not spam dialogs.
    ref.listen(fileListNotifierProvider, (previous, next) {
      final prevStates = previous?.valueOrNull?.downloadStates;
      final state = next.valueOrNull;
      if (state == null || prevStates == null) return;
      state.downloadStates.forEach((hash, download) {
        // 需求 6: an 「打开」 that started a transfer resumes as soon as the
        // blob reaches a terminal state (success → open, failure → give up;
        // the snackbar path in [_downloadThenOpen] reports the failure).
        if (download.status == DownloadStatus.downloaded ||
            download.status == DownloadStatus.failed) {
          final waiter = _openWaiters.remove(hash);
          if (waiter != null && !waiter.isCompleted) {
            waiter.complete(download.status == DownloadStatus.downloaded);
          }
        }
        if (download.status != DownloadStatus.downloaded) return;
        if (prevStates[hash]?.status == DownloadStatus.downloaded) return;
        if (!_saveAsOffered.add(hash)) return;
        final matches = state.items.where((i) => i.dedupHash == hash);
        if (matches.isEmpty) return;
        unawaited(_offerSaveAs(matches.first));
      });
    });

    // The file list reads and acts like the Windows-styled surfaces: one
    // Fluent scope for the whole window, every shared component below it
    // picks up the same row/menu/control metrics (style guide §11).
    // 2026-10 方案 E：桌面/平板外壳（rail 档）下 tab 切换交给左 rail，
    // 页内不再渲染顶部状态栏；手机档零回归（需求 1 / AC5）。
    // 液态玻璃 B: `hasRail` = the glass shell semantics (transparent bg,
    // no AppBar) — mobile is included. `desktopLayout` splits the toolbar /
    // workbench choice: mobile keeps the phone compact body and the stacked
    // filter column even at wide widths (FR-3).
    final shellMode = QCopyShellScope.modeOf(context);
    final hasRail = shellMode != QCopyShellMode.none;
    final desktopLayout = hasRail && shellMode != QCopyShellMode.mobile;
    // FR-3 mobile shell: the kit's phone files page has NO in-page search
    // field — the shell's search circle is the global search — and the type
    // filter is the chip strip that scrolls with the list (kit `.mtool`).
    final mobileLayout = shellMode == QCopyShellMode.mobile;
    return QCopyStyleScope.fluent(
      child: Focus(
        autofocus: true,
        onKeyEvent: _onKeyEvent,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: Scaffold(
            // 需求 3 / 液态玻璃 B: the shell bands are transparent — the
            // aurora + full-bleed glass sheet beneath ARE the background;
            // the phone band keeps the window grey (zero regression).
            backgroundColor:
                hasRail ? Colors.transparent : theme.scaffoldBackgroundColor,
            appBar: hasRail
                ? null
                : _buildAppBar(l10n, theme, asyncState.valueOrNull, compact),
            body: Column(
              children: [
                // P0-5/AC16: 「下载中 N」 moved from the AppBar title into
                // the page header subtitle. It rides the AppBar's fate:
                // gone with the top bar on the rail bands, kept on the
                // phone.
                if (!hasRail) _buildHeader(l10n, asyncState.valueOrNull),
                if (!mobileLayout) _buildSearchAndFilters(l10n, desktopLayout),
                Expanded(
                  child: asyncState.when(
                    // FR-3 phone shell: the page frame (large title + chip
                    // strip) with `.mrow`-shaped placeholders — the rows land
                    // on an identical frame. Other bands: the stock
                    // progress bar + skeleton.
                    loading: () => mobileLayout
                        ? _buildMobileSkeleton(l10n)
                        : const Column(
                            children: [
                              LinearProgressIndicator(),
                              Expanded(child: FileListSkeleton()),
                            ],
                          ),
                    error: (e, _) =>
                        // 桌面端允许未配对: unpaired graph degrades to the
                        // pairing CTA; a genuinely broken db keeps the
                        // retryable error.
                        e is StoreUnavailableError && e.unpaired
                            ? QCopyUnpairedState(
                                onPair: () => Navigator.of(context)
                                    .pushNamed(Routes.pairingGuide),
                              )
                            : FileListErrorState(
                                onRetry: () => ref
                                    .read(fileListNotifierProvider.notifier)
                                    .refresh(),
                              ),
                    data: (state) =>
                        _buildSurface(state, l10n, theme, selectedHash),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    AppLocalizations l10n,
    ThemeData theme,
    FileListViewState? state,
    bool compact,
  ) {
    // Compact band keeps the legacy 「文件 · 正在下载 N」 title; the
    // regular/wide bands moved that count into the header subtitle (AC16).
    final title = compact && state != null && state.activeDownloadCount > 0
        ? l10n.fileListDownloadingTitle(state.activeDownloadCount)
        : l10n.fileListTitle;

    return AppBar(
      title: Text(title),
      leading: IconButton(
        icon: const Icon(Icons.close),
        onPressed: widget.onClose,
        // Distinct from the row's Cancel command — the shared key made the
        // window close button announce itself as "取消".
        tooltip: l10n.fileListButtonClose,
      ),
    );
  }

  /// Page header subtitle: 「128 · 下载中 2」 (AC16). The total counts the
  /// file-class items only — the same `fileItems` view the table renders
  /// and the rail's 文件 tab counts (B1 count-semantics alignment).
  Widget _buildHeader(AppLocalizations l10n, FileListViewState? state) {
    final total = state?.fileItems.length ?? 0;
    final downloading = state?.activeDownloadCount ?? 0;
    final subtitle = [
      '$total',
      if (downloading > 0) l10n.fileListDownloadingCount(downloading),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space4,
        QCopySpacing.space2,
        QCopySpacing.space4,
        0,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          subtitle,
          key: const Key('file_list_subtitle'),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }

  /// Data band: the 方案 B three-column workbench on the rail bands, the
  /// legacy single-column list untouched on the phone (zero-regression,
  /// AC5).
  Widget _buildSurface(
    FileListViewState state,
    AppLocalizations l10n,
    ThemeData theme,
    String? selectedHash,
  ) {
    if (state.error != null) {
      return FileListErrorState(
        onRetry: () => ref.read(fileListNotifierProvider.notifier).refresh(),
      );
    }
    // From here on `state` is the slice THIS route shows (see [_view]).
    state = _view(state)!;
    final style = QCopyStyleProfile.of(context);
    // FR-3: the mobile glass shell gets the kit's phone files page (large
    // title + chip strip + `.mrow` rows, one scroll view under the chrome).
    // It owns every state of the page, the empty-favourites one included —
    // the large title stays on screen whatever the list holds.
    if (QCopyShellScope.modeOf(context) == QCopyShellMode.mobile) {
      return _buildMobileBody(state, l10n, theme);
    }
    // The /favorites route with nothing favorited: the favorites empty
    // state. 「清除筛选」 would be a lie — no search or filter is what
    // emptied the list. The compact band lists file clips only, so for it
    // "nothing" means no favorited FILE.
    final nothingFavorited = widget.category == FileCategoryNav.favorite &&
        (style.density == QCopyAdaptiveDensity.compact
            ? state.pinnedFileItems.isEmpty
            : !state.items.any((item) => item.pinned));
    if (nothingFavorited) {
      return QCopyEmptyState(
        icon: Icons.star_border,
        title: l10n.emptyPinnedTitle,
        description: l10n.emptyPinnedBody,
      );
    }
    // The plain compact band (sub-480 desktop windows) keeps the legacy
    // body; wider windows get the desktop workbench.
    if (style.density == QCopyAdaptiveDensity.compact) {
      return _buildBody(state, l10n, theme);
    }

    if (state.items.isEmpty) {
      return const FileListEmptyState();
    }
    if (state.visibleItems.isEmpty) {
      return FileListNoResults(onClear: _resetFilters);
    }
    return _buildWorkbench(state, selectedHash);
  }

  // ---------------------------------------------------------------------
  // 方案 B workbench: list/grid · docked detail pane
  // ---------------------------------------------------------------------

  Widget _buildWorkbench(
    FileListViewState state,
    String? selectedHash,
  ) {
    final theme = Theme.of(context);
    final items = state.visibleItems;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final paneWidth = QCopyFilePalette.previewPaneWidthFor(width);
        final showPane = paneWidth > 0;
        final listWidth = width - paneWidth;
        _listWidth = listWidth;

        // 方案 B: the notification-jump target becomes the selection the
        // first time it is on screen (one post-frame write, then forgotten).
        _scheduleInitialFocus(state);

        final selected = _selectedItem(state);
        // 预览栏的左右翻页走「当前筛选结果里的图片序列」——与全屏查看器的
        // 相册同一条规则：首张不给左按钮，末张不给右按钮。
        final pictures = _picturesOf(items);
        final pictureAt = selected == null
            ? -1
            : pictures.indexWhere((i) => i.dedupHash == selected.dedupHash);
        final previousPicture = pictureAt > 0 ? pictures[pictureAt - 1] : null;
        final nextPicture = pictureAt >= 0 && pictureAt < pictures.length - 1
            ? pictures[pictureAt + 1]
            : null;
        final isGrid = state.view == FileViewMode.grid;
        final content = isGrid
            ? FileGridView(
                items: items,
                downloadStateFor: state.downloadStateFor,
                onTileTap: _onRowTap,
                onTileSecondaryTap: (item, position) =>
                    unawaited(_openRowMenu(item, position)),
                rowKeyFor: _rowKeyFor,
                selectedHash: selectedHash,
                controller: _scrollController,
              )
            : FileTable(
                items: items,
                downloadStateFor: state.downloadStateFor,
                isSensitive: _isSensitive,
                onRowTap: _onRowTap,
                onRowSecondaryTap: (item, position) =>
                    unawaited(_openRowMenu(item, position)),
                rowKeyFor: _rowKeyFor,
                selectedHash: selectedHash,
                columns: fileTableColumnsFor(listWidth),
                controller: _scrollController,
              );

        // 液态玻璃 B (kit `.vB` files sheet): the scroll area is a reserved
        // column (content padding 24 / float-width + 44 when the float
        // shows), the status line is 46px of text directly on the glass,
        // and the preview is a GlassPanel float pinned right:16 / top:12 /
        // bottom:54 — no divider, the glass rim is the separator.
        final rightPad = showPane
            ? paneWidth +
                QCopyGlassDimens.previewRightInset +
                QCopyGlassDimens.previewColGap
            : QCopyGlassDimens.filesScrollRightPadNarrow;
        return Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(
                left: QCopySpacing.space6,
                right: rightPad,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // P2-1: at the favorite load limit the visible list is a
                  // window — the rest stays stored; tell the user.
                  if (widget.category == FileCategoryNav.favorite &&
                      items.length >= kFavoriteLoadLimit)
                    Tooltip(
                      message: AppLocalizations.of(context)!.favoriteCapHint,
                      child: Row(
                        children: [
                          const SizedBox(width: QCopySpacing.space2),
                          const Icon(
                            Icons.info_outline,
                            size: 14,
                          ),
                          const SizedBox(width: QCopySpacing.space1),
                          Expanded(
                            child: Text(
                              AppLocalizations.of(context)!.favoriteCapHint,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(child: content),
                  SizedBox(
                    height: QCopyGlassDimens.filesStatusHeight,
                    child: FileStatusBar(
                      total: items.length,
                      selectedCount: selected == null ? 0 : 1,
                      selectedSizeLabel: selected == null
                          ? '—'
                          : (FileListViewState.sizeLabelOf([selected]) ?? '—'),
                    ),
                  ),
                ],
              ),
            ),
            if (showPane)
              Positioned(
                right: QCopyGlassDimens.previewRightInset,
                top: QCopyGlassDimens.previewTopInset,
                bottom: QCopyGlassDimens.previewBottomInset,
                width: paneWidth,
                child: GlassPanel(
                  radius: QCopyGlassDimens.previewFloatRadius,
                  child: selected == null
                      ? const FilePreviewEmpty()
                      : FilePreviewPane(
                          key: ValueKey('preview_${selected.dedupHash}'),
                          item: selected,
                          downloadState: state.downloadStateFor(
                            selected.dedupHash,
                          ),
                          canShareNearby: ref.read(nearbyShareProvider) != null,
                          actions: FilePreviewActions(
                            onCopy: () => unawaited(_copyItem(selected)),
                            onOpen: () => unawaited(_openItem(selected)),
                            onSaveAs: () =>
                                unawaited(_downloadOrSaveAs(selected)),
                            onShareNearby: () =>
                                unawaited(_shareNearby(selected)),
                            onTogglePin: () => unawaited(_togglePin(selected)),
                            onDelete: () => unawaited(_deleteItem(selected)),
                          ),
                          onClose: _clearSelection,
                          onShowPrevious: previousPicture == null
                              ? null
                              : () => _jumpToRow(previousPicture),
                          onShowNext: nextPicture == null
                              ? null
                              : () => _jumpToRow(nextPicture),
                        ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Turns [FileListPage.initialFocusKey] into the selection once the row is
  /// on screen (notification jump-to, UI §7.6.1 entry 2).
  void _scheduleInitialFocus(FileListViewState state) {
    state = _view(state)!;
    final key = _highlightKey;
    if (key == null) return;
    if (!state.items.any((item) => item.dedupHash == key)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _highlightKey == null) return;
      final items = state.visibleItems;
      final index = items.indexWhere((item) => item.dedupHash == key);
      setState(() {
        _highlightKey = null;
        if (index >= 0) _cursorIndex = index;
      });
      ref.read(filePreviewSelectionProvider.notifier).state = key;
      if (index >= 0) _ensureVisible(key, index);
    });
  }

  /// Clears the selection (the pane's ✕).
  void _clearSelection() {
    ref.read(filePreviewSelectionProvider.notifier).state = null;
    _setCursor(-1);
  }

  /// Sensitive-content predicate feeding the 「敏感 · 不上传」 marker. The
  /// client does not ship a sensitive-rule engine yet — a constant false
  /// keeps the seam wired without inventing data; the settings module is the
  /// only future writer.
  static bool _isSensitive(RecentItem item) => false;

  // -- Shared actions -----------------------------------------------------

  /// Shared context menu at the cursor (P0-6 / AC17): the SAME action set as
  /// the chat page's menu, with file-page handlers injected.
  Future<void> _openRowMenu(RecentItem item, Offset position) {
    return showClipItemMenu(
      context,
      ref,
      item: item,
      position: position,
      handlers: ClipItemActionHandlers(
        onOpen: (_) => _openItem(item),
        onShareNearby: (_) => _shareNearby(item),
        onDownload: (_) => _downloadOrSaveAs(item),
        onSaveImage: (_) => _downloadOrSaveAs(item),
        onCopyImage: (_) => _copyImage(item),
        onTogglePin: (_) => _togglePin(item),
        onCopyText: (_) => _copyItem(item),
        onDelete: (_) => _deleteItem(item),
      ),
    );
  }

  /// 复制图片 (#202)：图片进系统剪贴板（与聊天页共用同一条 writeImage 臂）。
  Future<void> _copyImage(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final status = await copyClipImageToPasteboard(ref, item);
    if (!mounted) return;
    _showSnack(switch (status) {
      ClipImageCopyStatus.copied => l10n.copiedSnackbar,
      ClipImageCopyStatus.notLocal => l10n.shareNotLocalSnackbar,
      ClipImageCopyStatus.unsupported => l10n.copyImageFailedSnackbar,
    });
  }

  /// Menu/pane 下载: a downloaded blob offers the save dialog; an
  /// un-downloaded one starts the (already visible) transfer.
  Future<void> _downloadOrSaveAs(RecentItem item) async {
    // A text clip has no transfer to wait for — its body is already local, so
    // the dialog opens straight away. The old branch queued a download that
    // could only fail, which is what made 另存为 look dead.
    if (item.type == ClipItemType.text) {
      await _offerSaveAs(item);
      return;
    }
    final dlState = ref
            .read(fileListNotifierProvider)
            .valueOrNull
            ?.downloadStateFor(item.dedupHash) ??
        FileDownloadState.notDownloaded();
    if (dlState.status == DownloadStatus.downloaded) {
      await _offerSaveAs(item);
    } else if (dlState.status == DownloadStatus.notDownloaded ||
        dlState.status == DownloadStatus.failed) {
      _startDownload(item.dedupHash);
    }
  }

  /// 隔空分享 from the file page: hands the cached copy to the OS share
  /// sheet under its real filename (same contract as the chat page's share).
  Future<void> _shareNearby(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final share = ref.read(nearbyShareProvider);
    if (share == null) return;
    try {
      final store = ref.read(downloadCacheStoreProvider);
      final openClip = ref.read(openClipProvider);
      final storageKey = downloadStorageKeyOf(item);
      String? path;
      if (await store.has(storageKey)) {
        path = await store.pathFor(storageKey);
      } else if (storageKey != item.dedupHash &&
          await store.has(item.dedupHash)) {
        path = await store.pathFor(item.dedupHash);
      }
      String? named;
      if (path != null) {
        final name = clipExportFilename(item, sourcePath: path);
        named = await openClip.materialise(
          path,
          filename: name,
          folder: item.dedupHash,
        );
      } else if (isImageShapedClip(item)) {
        final preview =
            await ref.read(imagePreviewStoreProvider).read(item.dedupHash);
        if (preview != null && preview.isNotEmpty) {
          final name = clipExportFilename(item, headerBytes: preview);
          named = await openClip.materialiseBytes(
            preview,
            filename: name,
            folder: item.dedupHash,
          );
        }
      }
      if (!mounted) return;
      if (named == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.shareNotLocalSnackbar)),
        );
        return;
      }
      final presented = await share.shareFile(named);
      if (!presented && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.shareFailedSnackbar)),
        );
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.shareNotLocalSnackbar)),
        );
      }
    }
  }

  /// Offers the item through the system save dialog: a downloaded blob is
  /// copied from the cache, a text clip is first written out of its payload
  /// (it has no cache entry to copy, so the dialog would otherwise be handed a
  /// path that does not exist). A cancel keeps whatever was there.
  Future<void> _offerSaveAs(RecentItem item) async {
    final store = ref.read(downloadCacheStoreProvider);
    final storageKey = downloadStorageKeyOf(item);
    final String sourcePath;
    if (item.type == ClipItemType.text) {
      sourcePath = await ref.read(openClipProvider).materialiseBytes(
            utf8.encode(item.payload ?? ''),
            filename: _textClipFilename(item),
            folder: item.dedupHash,
          );
    } else if (await store.has(storageKey)) {
      sourcePath = await store.pathFor(storageKey);
    } else {
      sourcePath = await store.pathFor(item.dedupHash);
    }
    // A text clip's display label IS its body — offering the whole snippet as
    // the suggested file name would bury the dialog's field.
    final name = item.type == ClipItemType.text
        ? _textClipFilename(item)
        : clipExportFilename(item, sourcePath: sourcePath);
    if (!mounted) return;
    try {
      final saved = await ref
          .read(filePickerProvider)
          .saveFileAs(fileName: name, sourcePath: sourcePath);
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.fileSavedTo(name)),
          ),
        );
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.fileSaveFailedSnackbar),
          ),
        );
      }
    }
  }

  /// Opens the tapped item (需求 5/6, 2026-10): pictures go to the fullscreen
  /// viewer; text clips write their payload out under a real filename and let
  /// the OS resolve an editor; other files open from the download cache — a
  /// cache miss starts the transfer and the open fires by itself when the
  /// bytes land.
  Future<void> _openItem(RecentItem item) async {
    if (isImageShapedClip(item)) {
      await _showFileImageViewer(item);
      return;
    }
    if (item.type == ClipItemType.text) {
      // A text clip has NO blob to fetch — its content is the payload. Sending
      // it down the download path was silent death: the hub has no record for
      // a text dedupHash, the transfer failed, and the waiter just gave up.
      final bytes = utf8.encode(item.payload ?? '');
      if (bytes.isEmpty) return;
      final ok = await ref.read(openClipProvider).openBytes(
            bytes,
            filename: _textClipFilename(item),
          );
      if (!ok && mounted) {
        _showSnack(AppLocalizations.of(context)!.openFailedSnackbar);
      }
      return;
    }
    final store = ref.read(downloadCacheStoreProvider);
    if (await store.has(item.dedupHash)) {
      await _openLocalFile(
        await store.pathFor(item.dedupHash),
        clipDisplayLabel(item),
      );
      return;
    }
    // Cache miss: download, then open on arrival (single tap).
    unawaited(_downloadThenOpen(item, clipDisplayLabel(item)));
  }

  /// The on-disk name of a text clip: its first body line as the basename,
  /// plus an extension — the OS resolves the viewer by suffix, and a clipboard
  /// snippet carries none.
  static String _textClipFilename(RecentItem item) {
    final firstLine = (item.payload ?? '')
        .split('\n')
        .map((line) => line.trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');
    final base = OpenClip.sanitizeFilename(
        firstLine.length > 60 ? firstLine.substring(0, 60) : firstLine);
    return RegExp(r'\.[A-Za-z0-9]{1,5}$').hasMatch(base) ? base : '$base.txt';
  }

  /// 需求 4/5: the fullscreen gallery over the current filter result, opening
  /// on the tapped picture. Bytes resolve through the chat-surface preview
  /// chain (preview store → download cache → wait for the transfer); a page
  /// whose bytes are missing shows its name plus the 补拉 action.
  Future<void> _showFileImageViewer(RecentItem initial) async {
    final images = _imageGalleryOf(initial);
    await showAppImageViewer(
      context,
      entries: [
        for (final item in images)
          ImageViewerEntry(item: item, caption: clipDisplayLabel(item)),
      ],
      initialIndex: images.indexOf(initial).clamp(0, images.length - 1),
      loader: (item) => ref.read(bubblePreviewProvider(item).future),
      onDownload: (item) =>
          ref.read(mobileDownloadServiceProvider).download(item),
    );
  }

  /// The gallery a picture opens on: every picture of the CURRENT filter
  /// result, falling back to the tapped one when the list has nothing yet.
  List<RecentItem> _imageGalleryOf(RecentItem item) {
    final images = _picturesOf(
      _view(ref.read(fileListNotifierProvider).valueOrNull)?.visibleItems ??
          const <RecentItem>[],
    );
    return images.isEmpty ? <RecentItem>[item] : images;
  }

  /// The pictures of [items], in list order — the one run the pane's paging
  /// chevrons and the fullscreen gallery both walk (同一条筛选结果)。
  static List<RecentItem> _picturesOf(List<RecentItem> items) => [
        for (final item in items)
          if (isImageShapedClip(item)) item,
      ];

  /// OS-handler open with the honest 「无法打开该文件」 snackbar (never
  /// silently ignored — the row looks identical either way otherwise).
  Future<void> _openLocalFile(String path, String label) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await ref
        .read(openClipProvider)
        .openLocalFile(path, filename: label.isEmpty ? path : label);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.openFailedSnackbar)),
      );
    }
  }

  /// Streams the transfer to its terminal state and opens the cached copy
  /// exactly once. The waiter is settled by the build's ref.listen (the same
  /// pass that offers 下载 save-as) and released on dispose — a page torn
  /// down mid-transfer leaves no dangling future.
  Future<void> _downloadThenOpen(RecentItem item, String label) async {
    final ok = await _downloadThenAwait(item);
    if (!ok || !mounted) return;
    await _openLocalFile(
      await ref.read(downloadCacheStoreProvider).pathFor(item.dedupHash),
      label,
    );
  }

  /// Waits for [item]'s transfer to reach a terminal state; true when the
  /// bytes landed locally.
  Future<bool> _downloadThenAwait(RecentItem item) async {
    final settled = Completer<bool>();
    _openWaiters[item.dedupHash] = settled;
    _startDownload(item.dedupHash);
    final ok = await settled.future;
    _openWaiters.remove(item.dedupHash);
    return ok;
  }

  // -- Phone band (AC5 zero regression) -----------------------------------

  Widget _buildSearchAndFilters(AppLocalizations l10n, bool hasRail) {
    final state = ref.watch(fileListNotifierProvider).valueOrNull;

    // 方案 B: desktop/tablet is ONE toolbar row — search (flex) + 类型筛选 +
    // 排序 + 视图切换 (F 预览① kept the search+filter half of this row).
    if (hasRail && state != null) {
      return FileToolbar(
        searchController: _searchController,
        searchFocus: _searchFocus,
        onSearchChanged: _onSearchChanged,
        onClearSearch: _clearSearch,
        filter: state.filter,
        onFilterChanged: _setFilter,
        sort: state.sort,
        onSortChanged: _setSort,
        view: state.view,
        onViewChanged: _setView,
      );
    }

    final currentFilter = state?.filter ?? FileFilterType.all;
    final filter = QCopyFilterMenu<FileFilterType>(
      tooltip: l10n.assistantFilterTooltip,
      selected: currentFilter,
      onSelected: _setFilter,
      options: [
        for (final f in FileFilterType.values)
          QCopyFilterOption<FileFilterType>(
            value: f,
            label: _filterLabel(f, l10n),
          ),
      ],
    );

    // 手机档维持原来的「搜索一行、筛选一行」堆叠版式（AC5 零回归）。
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(QCopySpacing.space3),
          child: QCopySearchField(
            controller: _searchController,
            focusNode: _searchFocus,
            hintText: l10n.fileListSearchHint,
            onChanged: _onSearchChanged,
            onClear: _clearSearch,
            clearTooltip: l10n.searchClear,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space3,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: filter,
          ),
        ),
        const SizedBox(height: QCopySpacing.space2),
      ],
    );
  }

  Widget _buildBody(
    FileListViewState state,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    if (state.error != null) {
      return FileListErrorState(
        onRetry: () => ref.read(fileListNotifierProvider.notifier).refresh(),
      );
    }
    if (state.isEmpty) {
      return const FileListEmptyState();
    }
    if (state.hasNoResults) {
      return FileListNoResults(onClear: _clearSearch);
    }

    final pinned = state.pinnedFileItems;
    // The /favorites route is the pinned section and nothing else.
    final recent = widget.category == FileCategoryNav.favorite
        ? const <RecentItem>[]
        : state.recentFileItems;

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            padding: EdgeInsets.zero,
            itemCount: pinned.length + recent.length + 2,
            itemBuilder: (context, index) {
              // Pinned section header.
              if (index == 0 && pinned.isNotEmpty) {
                return QCopySectionHeader(
                  label: l10n.fileListPinnedSection(pinned.length),
                  // P2-1: at the load limit the visible list is a window —
                  // the rest stays stored; tell the user.
                  trailing: pinned.length >= kFavoriteLoadLimit
                      ? Tooltip(
                          message: l10n.favoriteCapHint,
                          child: const Icon(Icons.info_outline, size: 14),
                        )
                      : null,
                );
              }
              // Pinned items.
              if (pinned.isNotEmpty && index >= 1 && index <= pinned.length) {
                final item = pinned[index - 1];
                return _buildTile(item, state, l10n, theme, index - 1);
              }
              // Recent section header.
              final recentHeaderOffset = pinned.isEmpty ? 0 : pinned.length + 1;
              if (recent.isNotEmpty && index == recentHeaderOffset) {
                return QCopySectionHeader(label: l10n.fileListRecentSection);
              }
              // Recent items.
              final recentIndex = index - recentHeaderOffset - 1;
              if (recentIndex >= 0 && recentIndex < recent.length) {
                final item = recent[recentIndex];
                final absoluteIndex = pinned.length + recentIndex;
                return _buildTile(item, state, l10n, theme, absoluteIndex);
              }
              return const SizedBox.shrink();
            },
          ),
        ),
        if (state.isOffline) const FileListOfflineBar(),
      ],
    );
  }

  // -- FR-3 mobile glass shell (the kit's phone files page) ---------------

  /// The kit's phone files page: ONE scroll view — large title, the chip
  /// strip (kit `.mtool`), then `.mrow` rows — spanning the full window
  /// under the floating chrome (kit `.frame.mobile .pages>*{padding:66px
  /// 16px 96px}`). 文件 keeps its 已收藏 / 近期 section heads; 已收藏 is flat
  /// (every row is a favourite — kit `FAVS`).
  Widget _buildMobileBody(
    FileListViewState state,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    final isFavorites = widget.category == FileCategoryNav.favorite;
    final pinned = state.pinnedFileItems;
    final recent = isFavorites ? const <RecentItem>[] : state.recentFileItems;

    // The /favourites tab lists file clips only: "nothing" means no
    // favourited FILE (same rule as the compact band), and 「清除筛选」
    // would be a lie there — it is the favourites-empty state.
    final nothingFavorited = isFavorites && pinned.isEmpty;
    final Widget? stateChild = state.error != null
        ? FileListErrorState(
            onRetry: () =>
                ref.read(fileListNotifierProvider.notifier).refresh(),
          )
        : nothingFavorited
            ? QCopyEmptyState(
                icon: Icons.star_border,
                title: l10n.emptyPinnedTitle,
                description: l10n.emptyPinnedBody,
              )
            : state.isEmpty
                ? const FileListEmptyState()
                : state.hasNoResults
                    ? FileListNoResults(onClear: _resetFilters)
                    : null;

    final showPinnedHead = !isFavorites && pinned.isNotEmpty;
    final showRecentHead = recent.isNotEmpty;
    final itemCount = pinned.length +
        recent.length +
        (showPinnedHead ? 1 : 0) +
        (showRecentHead ? 1 : 0);

    Widget buildItem(BuildContext context, int index) {
      var cursor = 0;
      if (showPinnedHead) {
        if (index == cursor) {
          return QCopySectionHeader(
            key: const Key('file_list_pinned_header'),
            label: l10n.fileListPinnedSection(pinned.length),
            // P2-1: at the load limit the visible list is a window.
            trailing: pinned.length >= kFavoriteLoadLimit
                ? Tooltip(
                    message: l10n.favoriteCapHint,
                    child: const Icon(Icons.info_outline, size: 14),
                  )
                : null,
          );
        }
        cursor++;
      }
      if (index - cursor < pinned.length) {
        return _buildMobileRow(pinned[index - cursor], state, l10n, theme);
      }
      cursor += pinned.length;
      if (showRecentHead) {
        if (index == cursor) {
          return QCopySectionHeader(
            key: const Key('file_list_recent_header'),
            label: l10n.fileListRecentSection,
          );
        }
        cursor++;
      }
      return _buildMobileRow(recent[index - cursor], state, l10n, theme);
    }

    // No bottom fade mask here: the kit masks only the chat scroller on
    // the phone, and a full-window ShaderMask is an offscreen pass of the
    // whole list every frame (2026-12-19 滑动卡顿).
    return CustomScrollView(
      key: const Key('file_list_mobile_scroll'),
      controller: _scrollController,
      slivers: [
        _mobileHeaderSliver(
          l10n,
          // With chips below, the title's 12px ride on the chip cell.
          bottomPadding: stateChild == null ? 0 : null,
          chips: stateChild == null
              ? _mobileChips(
                  l10n,
                  filter: state.filter,
                  total: pinned.length + recent.length,
                )
              : null,
        ),
        if (stateChild != null)
          SliverFillRemaining(hasScrollBody: false, child: stateChild)
        else ...[
          if (state.isOffline)
            const SliverToBoxAdapter(child: FileListOfflineBar()),
          SliverPadding(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopyGlassDimens.mobileContentSide,
            ),
            sliver: SliverList.builder(
              itemCount: itemCount,
              itemBuilder: buildItem,
            ),
          ),
        ],
        _mobileClearanceSliver,
      ],
    );
  }

  /// The phone page while the store is still loading: the SAME frame as
  /// [_buildMobileBody] — large title, chip strip (counts unknown yet),
  /// then `.mrow`-shaped placeholders in place of the rows.
  Widget _buildMobileSkeleton(AppLocalizations l10n) {
    return GlassSkeletonPulse(
      child: (context, _) => CustomScrollView(
        key: const Key('file_list_mobile_skeleton'),
        physics: const NeverScrollableScrollPhysics(),
        slivers: [
          _mobileHeaderSliver(
            l10n,
            bottomPadding: 0,
            chips: _mobileChips(
              l10n,
              filter: FileFilterType.all,
              // Counts are unknown until the rows land.
              total: null,
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopyGlassDimens.mobileContentSide,
            ),
            sliver: SliverList.builder(
              itemCount: _mobileSkeletonRows,
              itemBuilder: (_, index) => MobileFileRowSkeleton(index: index),
            ),
          ),
          _mobileClearanceSliver,
        ],
      ),
    );
  }

  /// Placeholder rows of the loading page (14 × 64px fills a 914dp screen
  /// under the chrome).
  static const int _mobileSkeletonRows = 14;

  /// Kit `.frame.mobile .pages>*{padding: … 96px}`: the clearance under the
  /// last row — the list scrolls under the tab bar's glass.
  static const Widget _mobileClearanceSliver = SliverToBoxAdapter(
    child: SizedBox(height: QCopyGlassDimens.mobileContentBottom),
  );

  /// The page head that never changes between loading and loaded: the large
  /// title at the kit's 66px / 16px inset, then the chip strip.
  Widget _mobileHeaderSliver(
    AppLocalizations l10n, {
    required double? bottomPadding,
    required Widget? chips,
  }) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          QCopyGlassDimens.mobileContentSide,
          QCopyGlassDimens.mobileContentTop,
          QCopyGlassDimens.mobileContentSide,
          0,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MobileLargeTitle(
              widget.category == FileCategoryNav.favorite
                  ? l10n.shellTabFavorites
                  : l10n.shellTabFiles,
              bottomPadding: bottomPadding,
            ),
            if (chips != null) chips,
          ],
        ),
      ),
    );
  }

  /// The type filter as the kit's chip strip (kit `.mtool` + `.chips`); the
  /// 「全部」 chip carries the total (kit `全部内容 146` / `全部 8`) — while
  /// the store is still loading ([total] null) it shows the bare label.
  Widget _mobileChips(
    AppLocalizations l10n, {
    required FileFilterType filter,
    required int? total,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopyGlassDimens.mobileToolPadH,
      ),
      child: GlassFilterChips<FileFilterType>(
        options: [
          for (final f in FileFilterType.values)
            QCopyFilterOption(
              value: f,
              label: f != FileFilterType.all
                  ? _filterLabel(f, l10n)
                  : total == null
                      ? _filterLabel(f, l10n)
                      : '${_filterLabel(f, l10n)} $total',
            ),
        ],
        selected: filter,
        onSelected: _setFilter,
        // Kit `.ltitle` bottom 12 + `.chips` padding-top 3: together they
        // are the chip's hit cell (49px ≥ the 48px touch target).
        topPadding: QCopyGlassDimens.mobileLargeTitlePadBottom +
            QCopyGlassDimens.chipRowPadV,
        bottomPadding: QCopyGlassDimens.mobileToolPadBottom,
      ),
    );
  }

  /// One `.mrow`: type token, name, 「类型 · 大小 · 时间 · 来源」, the
  /// favourite star and the transfer badge. Same tap (primary action) and
  /// long-press (context menu) contract as every other file row.
  Widget _buildMobileRow(
    RecentItem item,
    FileListViewState state,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    final dlState = state.downloadStateFor(item.dedupHash);
    final meta = FileMetadata.fromItem(item);
    final status = dlState.status;
    final fromDevice = (item.sourceDevice ?? '').isEmpty
        ? null
        : l10n.fileListFromDevice(_shortDevice(item.sourceDevice!));

    return MobileFileRow(
      key: ValueKey('mobile_file_${item.dedupHash}'),
      name: meta.filename,
      meta: [
        _filterLabel(_filterForKind(meta.kind), l10n),
        if (meta.sizeLabel != null) meta.sizeLabel!,
        fileRelativeTime(item.serverTs, l10n),
        if (fromDevice != null) fromDevice,
      ].join(' · '),
      kind: meta.kind,
      pinned: item.pinned,
      badgeIcon: switch (status) {
        DownloadStatus.downloading || DownloadStatus.queued => Icons.download,
        DownloadStatus.failed => Icons.error_outline,
        _ => null,
      },
      badgeLabel: switch (status) {
        DownloadStatus.downloading =>
          l10n.fileListStatusDownloading((dlState.progress * 100).round()),
        DownloadStatus.queued => l10n.fileListStatusQueued,
        DownloadStatus.failed => l10n.fileListStatusFailed,
        _ => null,
      },
      selected: item.dedupHash == _highlightKey,
      semanticsLabel: [
        meta.filename,
        if (meta.sizeLabel != null) meta.sizeLabel!,
        fileRelativeTime(item.serverTs, l10n),
        if (fromDevice != null) fromDevice,
        FileStatusBadge.semanticsLabelFor(dlState, l10n),
      ].join(', '),
      // Row tap = the primary action, exactly like the other file rows.
      onTap: () => switch (status) {
        DownloadStatus.notDownloaded => _startDownload(item.dedupHash),
        DownloadStatus.failed when dlState.isRetryable =>
          _retryDownload(item.dedupHash),
        DownloadStatus.downloaded => _openItem(item),
        _ => {},
      },
      onLongPress: (position) => unawaited(_openRowMenu(item, position)),
    );
  }

  FileFilterType _filterForKind(FileClipKind kind) => switch (kind) {
        FileClipKind.document => FileFilterType.document,
        FileClipKind.image => FileFilterType.image,
        FileClipKind.archive => FileFilterType.archive,
        FileClipKind.other => FileFilterType.other,
      };

  Widget _buildTile(
    RecentItem item,
    FileListViewState state,
    AppLocalizations l10n,
    ThemeData theme,
    int absoluteIndex,
  ) {
    final dlState = state.downloadStateFor(item.dedupHash);
    final isSelected =
        absoluteIndex == _cursorIndex || item.dedupHash == _highlightKey;
    // Image-kind files show their real thumbnail; the bytes only exist for
    // clips that arrived with an inline preview, so watch lazily by kind.
    final meta = FileMetadata.fromItem(item);
    final preview = isImageShapedClip(item)
        ? ref.watch(previewBytesProvider(item.dedupHash)).valueOrNull
        : null;
    final downloading = dlState.status == DownloadStatus.downloading;

    // The transfer status lives in the meta line (where the eye already is);
    // the row picks the colour and the bottom-edge bar up from [status].
    final status = switch (dlState.status) {
      DownloadStatus.queued => QCopyItemStatus(
          label: l10n.fileListStatusQueued,
          icon: Icons.schedule,
          tone: QCopyTone.brand,
          progress: 0,
        ),
      DownloadStatus.downloading => QCopyItemStatus(
          label: l10n.fileListStatusDownloading(
            (dlState.progress * 100).round(),
          ),
          icon: Icons.download,
          tone: QCopyTone.brand,
          progress: dlState.progress,
        ),
      DownloadStatus.failed => QCopyItemStatus(
          label: _errorText(dlState, l10n),
          icon: Icons.error_outline,
          tone: QCopyTone.danger,
        ),
      _ => null,
    };

    // One primary command per row, driven by the lifecycle.
    final primaryAction = switch (dlState.status) {
      DownloadStatus.notDownloaded => QCopyItemAction.download,
      DownloadStatus.failed => QCopyItemAction.retry,
      DownloadStatus.downloaded => QCopyItemAction.open,
      DownloadStatus.downloading ||
      DownloadStatus.queued =>
        QCopyItemAction.cancel,
    };

    final data = QCopyItemRowData(
      type: item.type,
      primary: meta.filename,
      secondary: status?.label ??
          [
            fileRelativeTime(item.serverTs, l10n),
            if ((item.sourceDevice ?? '').isNotEmpty)
              l10n.fileListFromDevice(_shortDevice(item.sourceDevice!)),
          ].join(' · '),
      primaryMono: true,
      kind: meta.kind,
      imagePreview: stablePreviewBytes(preview),
      status: status,
      pinned: item.pinned,
      primaryAction: primaryAction,
      primaryActionEnabled:
          dlState.status != DownloadStatus.failed || dlState.isRetryable,
      menuActions: {
        item.pinned ? QCopyItemAction.unpin : QCopyItemAction.pin,
        if (dlState.status == DownloadStatus.downloaded) QCopyItemAction.saveAs,
        QCopyItemAction.delete,
      },
      trailingLabel: downloading
          ? '${(dlState.progress * 100).round()}%'
          : (meta.sizeLabel ?? '—'),
    );

    return QCopyItemRow(
      key: ValueKey(item.dedupHash),
      data: data,
      keySeed: item.dedupHash,
      selected: isSelected,
      // PRD §5: the row reads as ONE coherent screen-reader announcement —
      // filename, size, meta line and the download-state phrase.
      semanticLabel: [
        meta.filename,
        if (meta.sizeLabel != null) meta.sizeLabel!,
        fileRelativeTime(item.serverTs, l10n),
        if ((item.sourceDevice ?? '').isNotEmpty)
          l10n.fileListFromDevice(_shortDevice(item.sourceDevice!)),
        FileStatusBadge.semanticsLabelFor(dlState, l10n),
      ].join(', '),
      // Row tap = the primary action, exactly like the pre-consolidation row.
      onTap: () => switch (dlState.status) {
        DownloadStatus.notDownloaded => _startDownload(item.dedupHash),
        DownloadStatus.failed when dlState.isRetryable =>
          _retryDownload(item.dedupHash),
        DownloadStatus.downloaded => _openItem(item),
        _ => {},
      },
      onAction: (action) => switch (action) {
        QCopyItemAction.download => _startDownload(item.dedupHash),
        QCopyItemAction.cancel => _cancelDownload(item.dedupHash),
        QCopyItemAction.retry => _retryDownload(item.dedupHash),
        QCopyItemAction.open => _openItem(item),
        QCopyItemAction.saveAs => _offerSaveAs(item),
        QCopyItemAction.pin || QCopyItemAction.unpin => _togglePin(item),
        QCopyItemAction.delete => _deleteItem(item),
        _ => {},
      },
    );
  }

  String _filterLabel(FileFilterType filter, AppLocalizations l10n) {
    return switch (filter) {
      FileFilterType.all => l10n.fileListFilterAll,
      FileFilterType.document => l10n.fileListFilterDocument,
      FileFilterType.image => l10n.fileListFilterImage,
      FileFilterType.archive => l10n.fileListFilterArchive,
      FileFilterType.other => l10n.fileListFilterOther,
    };
  }
}

/// Device ids arrive as uuids; the first 8 chars disambiguate at a glance and
/// keep the meta line short enough to survive a narrow window.
String _shortDevice(String device) {
  final cleaned = device.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  if (cleaned.length <= 8) return device;
  return device.substring(0, 8);
}

/// Localized failure reason for a failed download (contract §5.2 codes).
String _errorText(FileDownloadState state, AppLocalizations l10n) {
  return switch (state.errorCode) {
    'NOT_FOUND' => l10n.fileListErrorNotFound,
    'QUOTA_EXCEEDED' => l10n.fileListErrorQuota,
    'INTEGRITY_FAIL' => l10n.fileListErrorIntegrity,
    'TIMEOUT' => l10n.fileListErrorTimeout,
    _ => l10n.fileListErrorNetwork,
  };
}
