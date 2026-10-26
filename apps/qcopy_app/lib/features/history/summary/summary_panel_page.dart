/// Ctrl+K screen-level summary panel (P0-4 / AC8–AC12, 2026-10 scheme E).
///
/// Replaces the 380×480 constant-size history popup content: a panel that
/// slides up from the bottom over 58% of the window (tablet band 64%),
/// with:
///
///   * top bar — search field (input filters, the notifier debounces) +
///     type tabs 全部/文本/图片/文件/收藏/新建片段 (NO 链接 — `ClipType` has
///     no link class) + terminal filter;
///   * body — horizontal card flow grouped 置顶 → 今天 · N 条 → 近期,
///     cards stretched to the panel height (AC11);
///   * bottom bar — the keyboard contract: `←`/`→` select · `Enter` paste
///     to the front app · `Ctrl+Enter` forward to other terminals (via the
///     hub — NEVER a targeted send, A-ARCH) · `Del` delete · `Esc` close.
///
/// The legacy keyboard set (↑↓ / ⌘P / ⌘⌫) keeps working alongside ←→.
/// The OS semantics of the "screen-level overlay" ride the existing window
/// machinery untouched: the hotkey reveals + focuses the window and sets
/// always-on-top, blur hides it (main.dart), and the window-intent shell
/// stages the window at 1080×760 for the panel's lifetime.
library;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart' show openClipProvider;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_app/features/history/popup/widgets/history_states.dart';
import 'package:qcopy_app/features/history/summary/summary_card.dart';
import 'package:qcopy_app/features/history/summary/summary_panel_state.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_item_actions.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_context_menu.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_section_header.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// The screen-level summary panel (route surface of `Routes.history`).
class SummaryPanelPage extends ConsumerStatefulWidget {
  /// Constructs the panel.
  const SummaryPanelPage({
    super.key,
    this.onClose,
    this.onCopied,
  });

  /// Called when the panel dismisses (Esc / selection / hotkey toggle).
  final VoidCallback? onClose;

  /// Called after an item was copied to the clipboard.
  final VoidCallback? onCopied;

  @override
  ConsumerState<SummaryPanelPage> createState() => _SummaryPanelPageState();
}

class _SummaryPanelPageState extends ConsumerState<SummaryPanelPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  late final AnimationController _enterController;
  late final Animation<Offset> _slideAnimation;
  bool _animationsInitialized = false;

  @override
  void initState() {
    super.initState();
    _searchFocus.requestFocus();
    _enterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260), // P2-1: 0.26s 滑入
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(
      CurvedAnimation(parent: _enterController, curve: QCopyMotion.easeOut),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_animationsInitialized) {
      _animationsInitialized = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _enterController.value = 1.0;
      } else {
        _enterController.forward();
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _enterController.dispose();
    super.dispose();
  }

  // -- Data shaping ---------------------------------------------------------

  /// Applies the panel's type tab + terminal filter on top of the notifier's
  /// query-filtered, time-ordered list.
  List<RecentItem> _visibleItems(ClipHistoryState state, SummaryPanelState ui) {
    var items = state.filteredItems;
    items = switch (ui.tab) {
      SummaryPanelTab.all => items,
      SummaryPanelTab.text =>
        items.where((i) => i.type == ClipItemType.text).toList(),
      SummaryPanelTab.image =>
        items.where((i) => i.type == ClipItemType.image).toList(),
      SummaryPanelTab.file => items
          .where((i) =>
              i.type == ClipItemType.fileSmall ||
              i.type == ClipItemType.fileLarge)
          .toList(),
      SummaryPanelTab.favorite =>
        items.where((i) => i.pinned).toList(),
      SummaryPanelTab.snippet => const [],
    };
    final terminal = ui.terminalFilter;
    if (terminal != null) {
      items = items.where((i) => i.sourceDevice == terminal).toList();
    }
    return items;
  }

  /// Groups the visible cards: 置顶 → 今天 · N 条 → 近期 (older than today).
  ({List<RecentItem> pinned, List<RecentItem> today, List<RecentItem> older})
      _groups(List<RecentItem> items) {
    final startOfDay = DateTime.now();
    final midnight =
        DateTime(startOfDay.year, startOfDay.month, startOfDay.day);
    final todayMs = midnight.millisecondsSinceEpoch;
    return (
      pinned: items.where((i) => i.pinned).toList(),
      today: items
          .where((i) => !i.pinned && i.clientTs >= todayMs)
          .toList(),
      older: items
          .where((i) => !i.pinned && i.clientTs < todayMs)
          .toList(),
    );
  }

  /// The flattened card order behind the ←/→ cursor.
  List<RecentItem> _flat(
    ({List<RecentItem> pinned, List<RecentItem> today, List<RecentItem> older})
        groups,
  ) =>
      [...groups.pinned, ...groups.today, ...groups.older];

  // -- Actions --------------------------------------------------------------

  void _onSearchChanged(String value) {
    ref.read(clipHistoryNotifierProvider.notifier).setQuery(value);
    ref.read(summaryPanelStateProvider.notifier).resetCursor();
  }

  Future<void> _selectItem(RecentItem item) async {
    await ref.read(clipHistoryNotifierProvider.notifier).selectAndCopy(item);
    widget.onCopied?.call();
    widget.onClose?.call();
  }

  /// `Del` delete (with the legacy undo snackbar — deleting from the panel
  /// stays recoverable exactly like the old popup).
  Future<void> _deleteItem(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    await ref.read(clipHistoryNotifierProvider.notifier).delete(item);
    ref.read(summaryPanelStateProvider.notifier).resetCursor();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.historyDeletedToast),
          duration: const Duration(seconds: 3),
          action: SnackBarAction(
            label: l10n.historyUndo,
            onPressed: () async {
              // Undo: re-insert by upserting the original item.
              await ref.read(localStoreProvider).upsert(item);
              await ref
                  .read(clipHistoryNotifierProvider.notifier)
                  .refresh();
            },
          ),
        ),
      );
    }
  }

  /// `Ctrl+Enter` forward (交给中枢 — the hub re-broadcasts to the other
  /// terminals; there is no target-device selection, A-ARCH). Content that
  /// is not local yet reports instead of faking success.
  Future<void> _forward(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final notifier = ref.read(assistantNotifierProvider.notifier);
    try {
      switch (item.type) {
        case ClipItemType.text:
          await notifier.sendText(item.payload ?? '');
        case ClipItemType.image:
          final bytes =
              await ref.read(bubblePreviewProvider(item).future) ?? [];
          if (bytes.isEmpty) {
            _reportNotLocal(l10n);
            return;
          }
          await notifier.sendImageAttachments([
            PickedFile(
              path: item.dedupHash,
              name: clipDisplayLabel(item),
              size: bytes.length,
              bytes: Uint8List.fromList(bytes),
            ),
          ]);
        case ClipItemType.fileSmall || ClipItemType.fileLarge:
          final path =
              await ref.read(mobileDownloadServiceProvider).localPath(item);
          if (path == null) {
            _reportNotLocal(l10n);
            return;
          }
          final meta = FileMetadata.fromItem(item);
          await notifier.sendFiles([
            PickedFile(
              path: path,
              name: meta.filename,
              size: meta.size,
            ),
          ]);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.syncedSnackbar)),
        );
      }
    } on Object {
      _reportNotLocal(l10n);
    }
  }

  void _reportNotLocal(AppLocalizations l10n) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.shareNotLocalSnackbar)),
    );
  }

  // -- Keyboard (extended legacy set) ---------------------------------------

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final asyncState = ref.read(clipHistoryNotifierProvider);
    final state = asyncState.valueOrNull;
    if (state == null) return KeyEventResult.ignored;
    final ui = ref.read(summaryPanelStateProvider);
    final visible = _visibleItems(state, ui);
    final groups = _groups(visible);
    final cards = _flat(groups);
    if (cards.isEmpty) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final modifierHeld = HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isControlPressed;

    // ←/→ (new) and ↑/↓ (legacy) both move the card cursor.
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown) {
      ref
          .read(summaryPanelStateProvider.notifier)
          .moveCursor(1, maxIndex: cards.length - 1);
      _scrollToCursor();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp) {
      ref
          .read(summaryPanelStateProvider.notifier)
          .moveCursor(-1, maxIndex: cards.length - 1);
      _scrollToCursor();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter) {
      // Ctrl+Enter = 转发到其他终端 (via the hub); bare Enter = 粘贴.
      if (HardwareKeyboard.instance.isControlPressed) {
        _forward(cards[ui.cursor.clamp(0, cards.length - 1)]);
      } else {
        _selectItem(cards[ui.cursor.clamp(0, cards.length - 1)]);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      widget.onClose?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete ||
        (key == LogicalKeyboardKey.backspace && modifierHeld)) {
      _deleteItem(cards[ui.cursor.clamp(0, cards.length - 1)]);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyP && modifierHeld) {
      // ⌘P toggle pin (legacy).
      _togglePin(cards[ui.cursor.clamp(0, cards.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _togglePin(RecentItem item) =>
      ref.read(clipHistoryNotifierProvider.notifier).togglePin(item);

  /// Stable GlobalKey per card (Bug#2 fix, QA round 2): `GlobalObjectKey`
  /// compares its value by `identical`, so keys built from two runtime-
  /// interpolated strings never match and `currentContext` was always null.
  /// The factory below guarantees BOTH sides (widget tree + keyboard scroll)
  /// share ONE key object per dedup hash.
  final Map<String, GlobalKey> _cardKeys = {};

  GlobalKey _cardKey(String hash) =>
      _cardKeys.putIfAbsent(hash, () => GlobalKey(debugLabel: hash));

  void _scrollToCursor() {
    final state = ref.read(clipHistoryNotifierProvider).valueOrNull;
    if (state == null) return;
    final visible = _visibleItems(state, ref.read(summaryPanelStateProvider));
    final cards = _flat(_groups(visible));
    if (cards.isEmpty) return;
    final cursor =
        ref.read(summaryPanelStateProvider).cursor.clamp(0, cards.length - 1);
    final context = _cardKey(cards[cursor].dedupHash).currentContext;
    if (context == null) return;
    Scrollable.ensureVisible(
      context,
      duration: QCopyMotion.fast,
      curve: QCopyMotion.easeOut,
      alignment: 0.15,
    );
  }

  // -- Build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = QCopyStyleProfile.of(context);
    final asyncState = ref.watch(clipHistoryNotifierProvider);
    final ui = ref.watch(summaryPanelStateProvider);

    // 面板高 58%（平板档 64%）(AC8).
    final heightRatio =
        QCopyShellScope.modeOf(context) == QCopyShellMode.tablet
            ? QCopyShellDimens.panelHeightRatioTablet
            : QCopyShellDimens.panelHeightRatio;

    return QCopyStyleScope.fluent(
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: Align(
          alignment: Alignment.bottomCenter,
          child: FractionallySizedBox(
            heightFactor: heightRatio,
            child: SlideTransition(
              position: _slideAnimation,
              child: FadeTransition(
                opacity: _enterController,
                child: Container(
                  key: const Key('summary_panel'),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(QCopyRadius.lg),
                    ),
                    boxShadow: QCopyElevation.elevation3Light(),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Focus(
                    autofocus: true,
                    onKeyEvent: _onKeyEvent,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildTopBar(l10n, theme, style),
                        Divider(
                            height: 1,
                            thickness: 1,
                            color: scheme.outlineVariant),
                        Expanded(
                          child: asyncState.when(
                            loading: () => const HistorySkeleton(),
                            error: (_, __) => HistoryErrorState(
                              onRetry: () => ref
                                  .read(clipHistoryNotifierProvider.notifier)
                                  .refresh(),
                            ),
                            data: (state) =>
                                _buildBody(state, ui, l10n, theme),
                          ),
                        ),
                        if (asyncState.valueOrNull?.isOffline ?? false)
                          const HistoryOfflineBar(),
                        Divider(
                            height: 1,
                            thickness: 1,
                            color: scheme.outlineVariant),
                        _buildBottomBar(l10n, theme),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Top bar: search + type tabs + terminal filter.
  Widget _buildTopBar(
    AppLocalizations l10n,
    ThemeData theme,
    QCopyStyleProfile style,
  ) {
    final state = ref.watch(clipHistoryNotifierProvider).valueOrNull;
    final terminals = <String>{
      for (final item in state?.items ?? const <RecentItem>[])
        if (item.sourceDevice?.isNotEmpty ?? false) item.sourceDevice!,
    }.toList()..sort();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        style.gutter,
        QCopySpacing.space3,
        style.gutter,
        QCopySpacing.space2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          QCopySearchField(
            controller: _searchController,
            focusNode: _searchFocus,
            hintText: l10n.historySearchHint,
            onChanged: _onSearchChanged,
            onClear: () {
              _searchController.clear();
              ref
                  .read(clipHistoryNotifierProvider.notifier)
                  .clearSearch();
              ref.read(summaryPanelStateProvider.notifier).resetCursor();
            },
            clearTooltip: l10n.historyClearSearch,
          ),
          const SizedBox(height: QCopySpacing.space2),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final tab in SummaryPanelTab.values)
                        _TabChip(
                          tab: tab,
                          selected: ref.watch(summaryPanelStateProvider).tab ==
                              tab,
                          onTap: () => ref
                              .read(summaryPanelStateProvider.notifier)
                              .setTab(tab),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: QCopySpacing.space2),
              _TerminalFilter(
                terminals: terminals,
                selected:
                    ref.watch(summaryPanelStateProvider).terminalFilter,
                onSelected: (terminal) => ref
                    .read(summaryPanelStateProvider.notifier)
                    .setTerminal(terminal),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Body: grouped horizontal card flow (置顶 → 今天 · N 条 → 近期).
  Widget _buildBody(
    ClipHistoryState state,
    SummaryPanelState ui,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    if (state.error != null) {
      return HistoryErrorState(
        onRetry: () =>
            ref.read(clipHistoryNotifierProvider.notifier).refresh(),
      );
    }
    if (state.isEmpty) {
      return const HistoryEmptyState();
    }
    if (state.hasNoResults) {
      return HistoryNoResults(query: state.query, onClear: () {
        _searchController.clear();
        ref.read(clipHistoryNotifierProvider.notifier).clearSearch();
        ref.read(summaryPanelStateProvider.notifier).resetCursor();
      });
    }

    final visible = _visibleItems(state, ui);
    if (ui.tab == SummaryPanelTab.snippet) {
      // 新建片段 tab: empty-state placeholder until a snippet store lands.
      return Center(
        child: Text(
          l10n.panelSnippetEmptyTitle,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
    }
    if (visible.isEmpty) {
      return Center(
        child: Text(
          l10n.noResultsTitle,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
    }

    final groups = _groups(visible);
    final cards = _flat(groups);
    final cursor = ui.cursor.clamp(0, cards.length - 1);

    // 卡片撑满面板高 (AC11): each section takes an even Expanded slice of
    // the body after its header, so the cards exactly fill the panel height
    // with no estimation drift.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (groups.pinned.isNotEmpty) ...[
          QCopySectionHeader(label: l10n.historyPinnedSection),
          Expanded(child: _cardRow(groups.pinned, 0, cursor)),
        ],
        if (groups.today.isNotEmpty) ...[
          QCopySectionHeader(
              label: l10n.panelTodayGroup(groups.today.length)),
          Expanded(child: _cardRow(groups.today, groups.pinned.length, cursor)),
        ],
        if (groups.older.isNotEmpty) ...[
          QCopySectionHeader(label: l10n.historyRecentSection),
          Expanded(
            child: _cardRow(
                groups.older, groups.pinned.length + groups.today.length,
                cursor),
          ),
        ],
      ],
    );
  }

  /// One section of the horizontal card flow (AC11/AC12).
  ///
  /// The cards ride a horizontal scroll viewport: the flow scrolls when the
  /// cards outrun the panel width (never a RenderFlex overflow), and that
  /// viewport is the scrollable ancestor [Scrollable.ensureVisible] targets
  /// in [_scrollToCursor] — the ←/→ cursor always brings the selected card
  /// into view. Cards stretch to the section's full height (AC11) via the
  /// Row's cross-axis stretch against the viewport's tight height.
  Widget _cardRow(
    List<RecentItem> items,
    int offset,
    int cursor,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++)
            KeyedSubtree(
              key: _cardKey(items[i].dedupHash),
              child: SummaryCard(
                item: items[i],
                selected: offset + i == cursor,
                onTap: () => _selectItem(items[i]),
                onSecondaryTap: (position) =>
                    _openCardMenu(items[i], position),
              ),
            ),
        ],
      ),
    );
  }

  /// Right-click on a card → the SHARED context menu (AC17), with panel
  /// handlers injected on the same action set as chat / files.
  Future<void> _openCardMenu(RecentItem item, Offset position) {
    return showClipItemMenu(
      context,
      ref,
      item: item,
      position: position,
      handlers: ClipItemActionHandlers(
        onOpen: (_) => _openCachedFile(item),
        onShareNearby: (_) => _shareCachedFile(item),
        onDownload: (_) => _startDownload(item),
        onTogglePin: _togglePin,
        onCopyText: (_) => _selectItem(item),
        onDelete: _deleteItem,
      ),
    );
  }

  /// 打开: the cached copy through the system handler; a clip that is not
  /// local yet reports instead of faking success.
  Future<void> _openCachedFile(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final path =
        await ref.read(mobileDownloadServiceProvider).localPath(item);
    if (!mounted) return;
    if (path == null) {
      _reportNotLocal(l10n);
      return;
    }
    final label = clipDisplayLabel(item);
    final ok = await ref.read(openClipProvider).openLocalFile(
          path,
          filename: label.isEmpty ? item.dedupHash : label,
        );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.openFailedSnackbar)),
      );
    }
  }

  /// 隔空分享 from the panel: same contract as the file page.
  Future<void> _shareCachedFile(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final share = ref.read(nearbyShareProvider);
    if (share == null) return;
    try {
      final path =
          await ref.read(mobileDownloadServiceProvider).localPath(item);
      if (!mounted) return;
      if (path == null) {
        _reportNotLocal(l10n);
        return;
      }
      final label = clipDisplayLabel(item);
      final named = await ref.read(openClipProvider).materialise(
            path,
            filename: label.isEmpty ? item.dedupHash : label,
            folder: item.dedupHash,
          );
      final presented = named == null ? false : await share.shareFile(named);
      if (!presented && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.shareFailedSnackbar)),
        );
      }
    } on Object {
      _reportNotLocal(l10n);
    }
  }

  /// 下载: start the lazy transfer (progress surfaces on the card).
  Future<void> _startDownload(RecentItem item) =>
      ref.read(mobileDownloadServiceProvider).download(item);

  /// Bottom bar: the keyboard contract (AC12).
  Widget _buildBottomBar(AppLocalizations l10n, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space2,
      ),
      child: Text.rich(
        TextSpan(
          style: theme.textTheme.labelSmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          children: [
            _keySpan('← →', theme, l10n.panelHintMove),
            _keySpan('Enter', theme, l10n.panelPasteHint),
            _keySpan('Ctrl+Enter', theme, l10n.panelForwardHint),
            _keySpan('Del', theme, l10n.itemDeleteAction),
            _keySpan('Esc', theme, l10n.menuCancel),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  TextSpan _keySpan(String key, ThemeData theme, String label) => TextSpan(
        children: [
          const TextSpan(text: '   '),
          TextSpan(
            text: key,
            style: theme.textTheme.labelSmall?.copyWith(
              fontFamily: QCopyTypography.monoFontFamily,
              color: theme.colorScheme.onSurface,
            ),
          ),
          TextSpan(text: ' $label'),
        ],
      );
}

/// One type tab of the top bar.
class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final SummaryPanelTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = switch (tab) {
      SummaryPanelTab.all => l10n.filterAll,
      SummaryPanelTab.text => l10n.filterText,
      SummaryPanelTab.image => l10n.filterImage,
      SummaryPanelTab.file => l10n.filterFile,
      SummaryPanelTab.favorite => l10n.panelTabFavorite,
      SummaryPanelTab.snippet => l10n.panelTabNewSnippet,
    };
    return Padding(
      padding: const EdgeInsets.only(right: QCopySpacing.space1),
      child: Material(
        color: selected
            ? (theme.brightness == Brightness.light
                ? QCopyColors.accentSoftLight
                : QCopyColors.accentSoftDark)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(QCopyRadius.pill),
        child: InkWell(
          key: Key('summary_tab_${tab.name}'),
          borderRadius: BorderRadius.circular(QCopyRadius.pill),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space3,
              vertical: 4,
            ),
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Terminal filter flyout (全部终端 + every source terminal seen in data).
class _TerminalFilter extends StatelessWidget {
  const _TerminalFilter({
    required this.terminals,
    required this.selected,
    required this.onSelected,
  });

  final List<String> terminals;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return PopupMenuButton<String?>(
      tooltip: l10n.panelTerminalAll,
      initialValue: selected,
      onSelected: onSelected,
      itemBuilder: (context) => [
        PopupMenuItem<String?>(
          value: null,
          child: Text(l10n.panelTerminalAll),
        ),
        for (final terminal in terminals)
          PopupMenuItem<String?>(
            value: terminal,
            child: Text(
              terminal,
              style: theme.textTheme.bodySmall
                  ?.copyWith(fontFamily: QCopyTypography.monoFontFamily),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: QCopySpacing.space2,
          vertical: 4,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.devices_other,
                size: QCopyIconSize.xs,
                color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: QCopySpacing.space1),
            Text(
              selected ?? l10n.panelTerminalAll,
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}
