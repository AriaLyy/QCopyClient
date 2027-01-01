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

import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart'
    show imagePreviewStoreProvider, openClipProvider, StoreUnavailableError;
import 'package:qcopy_app/core/router/window_intent.dart';
import 'package:qcopy_app/core/router/window_shell.dart'
    show panelWindowSession;
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surface.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/platform/desktop/accessibility_guide.dart';
import 'package:qcopy_app/platform/desktop/auto_paste.dart'
    show AutoPaste, autoPaste;
import 'package:qcopy_app/platform/desktop/hotkey_accelerator.dart'
    show isAcceleratorPress, searchHotkeySetting;
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_app/features/history/popup/widgets/history_states.dart';
import 'package:qcopy_app/features/history/summary/summary_card.dart';
import 'package:qcopy_app/features/history/summary/summary_panel_state.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_unpaired_state.dart';
import 'package:qcopy_app/presentation/shared/widgets/clip_item_actions.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_context_menu.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// The screen-level summary panel (route surface of `Routes.history`).
class SummaryPanelPage extends ConsumerStatefulWidget {
  /// Constructs the panel.
  ///
  /// [autoPaste] is injectable (tests use a fake); it drives the 「选中即自动
  /// 填充」 flow for text/image clips.
  const SummaryPanelPage({
    super.key,
    this.onClose,
    this.onCopied,
    this.autoPaste,
  });

  /// Called when the panel dismisses (Esc / selection / hotkey toggle).
  final VoidCallback? onClose;

  /// Called after an item was copied to the clipboard.
  final VoidCallback? onCopied;

  /// Auto-paste seam; null → the app-wide instance.
  final AutoPaste? autoPaste;

  @override
  ConsumerState<SummaryPanelPage> createState() => _SummaryPanelPageState();
}

class _SummaryPanelPageState extends ConsumerState<SummaryPanelPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  /// 键盘契约的宿主节点。每次召唤都是全新挂载（收起时路由被 pop），
  /// `autofocus` 在这种重挂载里会被 FocusManager 的残留焦点状态吞掉 ——
  /// 第二次召唤 ←/→ 失灵就是这个 —— 所以挂载后显式 requestFocus。
  final FocusNode _panelFocus = FocusNode();

  late final AnimationController _enterController;
  late final Animation<Offset> _slideAnimation;
  bool _animationsInitialized = false;

  /// Guards the animated dismissal (Esc / 选择粘贴) against double runs; a
  /// re-summon mid-dismissal clears it (see [_onStripVisibilityChanged]).
  bool _closing = false;

  AutoPaste get _autoPaste => widget.autoPaste ?? autoPaste;

  @override
  void initState() {
    super.initState();
    // 进入浮窗 = 干净的搜索态 (2026-10)：搜索词活在 notifier 里，而条收起时
    // 路由会被 pop，重新召唤是全新页面 —— 不清的话上一轮的过滤结果会顶着一
    // 个空输入框出现（用户报告的「进浮窗还是之前的搜索结果」）。
    // Post-frame：initState 里改别人的 provider 状态要等这一帧落完。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(clipHistoryNotifierProvider.notifier).clearSearch();
      ref.read(summaryPanelStateProvider.notifier).resetCursor();
      // 每次召唤静默重读 store：通知器是进程级单例，首次 build 的快照会一直
      // 旧下去 —— 关着面板时离线复制的行就永远上不了屏（2026-11-28 用户报
      // 告）。reloadQuietly 无 AsyncLoading 中间态，不闪骨架。
      unawaited(
        ref.read(clipHistoryNotifierProvider.notifier).reloadQuietly(),
      );
      // ←/→ · Enter · Esc 的键盘契约从挂起的这一刻就绪。
      _panelFocus.requestFocus();
    });
    _enterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260), // P2-1: 0.26s 滑入
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(
      CurvedAnimation(parent: _enterController, curve: QCopyMotion.easeOut),
    );
    // Paste 版式 (2026-10): the strip window shows/hides the panel repeatedly
    // WITHOUT remounting it (the route stays pushed while the window hides),
    // so enter/exit animations are driven by the session's visibility flag
    // instead of widget mount/unmount.
    panelWindowSession.stripVisible.addListener(_onStripVisibilityChanged);
  }

  /// Re-summon plays the slide-in (and cancels a pending dismissal); dismissal
  /// plays the slide-out, with the window hide deferred to the session.
  void _onStripVisibilityChanged() {
    if (panelWindowSession.stripVisible.value) {
      _closing = false;
      if (MediaQuery.disableAnimationsOf(context)) {
        _enterController.value = 1.0;
      } else {
        _enterController.forward();
      }
      // The panel mounts while the strip window is still hidden, so the
      // initState requestFocus lands on a window that is not OS-focused yet
      // and is dropped — Esc / ←→ / Enter then do nothing (2026-10-31 Ctrl+K
      // on Windows). The visibility ping arrives AFTER the window is shown
      // and focused, so this is the moment the keyboard contract can take
      // hold. Deliberately the panel node, not the search field: re-summon
      // must not put the caret back into search.
      _panelFocus.requestFocus();
    } else {
      _enterController.reverse();
      // 收起时把光标从搜索框里拿走：条是反复唤起的同一个 surface，不然下次
      // 唤起就是「输入框默认获取焦点」（用户 2026-10 要求）。
      if (_searchFocus.hasFocus) _searchFocus.unfocus();
    }
  }

  /// Slides the panel out, then runs [after] (the host's hide wiring). The
  /// 280ms wait covers the 260ms reverse animation.
  Future<void> _dismissThen(VoidCallback after) async {
    if (_closing) return;
    _closing = true;
    final gen = panelWindowSession.generation;
    panelWindowSession.stripVisible.value = false;
    await Future.delayed(
      Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 280),
    );
    if (gen != panelWindowSession.generation) {
      // 滑出尚未结束时条已被重新召唤 —— 旧收起不得把新条藏掉或弹路由。
      _closing = false;
      return;
    }
    after();
    _closing = false;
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
    panelWindowSession.stripVisible.removeListener(_onStripVisibilityChanged);
    _searchController.dispose();
    _searchFocus.dispose();
    _panelFocus.dispose();
    _enterController.dispose();
    _cardScroll.dispose();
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

  /// Groups the visible cards: 今天 · N 条 → 近期 (older than today).
  /// 用户决定 (2026-12-17): favorited (pinned) items are NOT grouped to the
  /// top — they flow chronologically like everything else (matching the
  /// 2026-12-07 chat-page decision). The `pinned` group stays in the record
  /// shape but is always empty now; its section simply never renders.
  ({List<RecentItem> pinned, List<RecentItem> today, List<RecentItem> older})
      _groups(List<RecentItem> items) {
    final startOfDay = DateTime.now();
    final midnight =
        DateTime(startOfDay.year, startOfDay.month, startOfDay.day);
    final todayMs = midnight.millisecondsSinceEpoch;
    return (
      pinned: const [],
      today: items.where((i) => i.clientTs >= todayMs).toList(),
      older: items.where((i) => i.clientTs < todayMs).toList(),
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
    final isPicture = isImageShapedClip(item);
    // 图片的正文不在文本剪贴板里（selectAndCopy 只会写 label，对图片是空的），
    // 所以贴之前必须把字节压进 pasteboard。这一步排在收起之前：失败还看得见。
    final stage = isPicture
        ? await _stagePictureOnPasteboard(item)
        : _PictureStaging.staged;
    if (stage == _PictureStaging.notLocal) return;
    // 2026-10: slide out first, then hand the hide to the host wiring.
    await _dismissThen(() {
      widget.onCopied?.call();
      widget.onClose?.call();
    });
    // 「选中即自动填充」(2026-10, Paste 行为): text/image clips paste
    // themselves straight into the app the user came from — the synthetic ⌘V
    // is the delivery. Files stay copy-only (they have no paste target
    // guarantee).
    if (stage == _PictureStaging.staged &&
        (item.type == ClipItemType.text || isPicture)) {
      // 未授权时改弹引导（复制已生效，只是合成 ⌘V 会被系统丢弃）。
      if (await _autoPaste.isAccessibilityTrusted()) {
        await _autoPaste.activateSavedAndPaste();
      } else if (mounted) {
        await AccessibilityGuide.prompt(
          context,
          seam: _autoPaste,
          force: true,
        );
      }
    }
  }

  /// 图片真正落进系统剪贴板（macOS 的 `writeImage` 臂）。
  Future<_PictureStaging> _stagePictureOnPasteboard(RecentItem item) async {
    final bytes = await localClipImageBytes(ref, item);
    if (bytes == null) {
      // 内容还在中枢那边：浮窗留着（条里就能发起下载），不贴一条空文本。
      if (mounted) _reportNotLocal(AppLocalizations.of(context)!);
      return _PictureStaging.notLocal;
    }
    if (await _autoPaste.writeImage(Uint8List.fromList(bytes))) {
      return _PictureStaging.staged;
    }
    // 宿主没有图片写入臂（非 macOS）或字节解不开：退回原来的「只复制」。
    if (mounted) {
      _showToast(AppLocalizations.of(context)!.panelAutoFillUnsupportedToast);
    }
    return _PictureStaging.unsupported;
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

  void _reportNotLocal(AppLocalizations l10n) =>
      _showToast(l10n.shareNotLocalSnackbar);

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // -- Keyboard (extended legacy set) ---------------------------------------

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    // Esc 先于一切数据守卫 (2027-01-01)：加载中 (state 还没到)、空历史、
    // 搜索无结果时 cards 为空，旧写法把这些状态下的 Esc 一并吞掉 —— 条收
    // 不掉，用户只能点击窗外让 blur 收走，观感就是「按键全都没反应」。
    if (key == LogicalKeyboardKey.escape) {
      unawaited(_dismissThen(() => widget.onClose?.call()));
      return KeyEventResult.handled;
    }
    // 配置的搜索快捷键（设置 → 快捷键 → 搜索剪贴板，默认 Ctrl+F）把焦点
    // 交进搜索框 —— 与主窗口 ShellScaffold 的 SearchShortcut 同一契约；
    // 主窗那层对非 rail 路由（本条）有意忽略，所以条内自己接。放在数据
    // 守卫之前：加载中/空历史时也要能进搜索框打字。
    if (isAcceleratorPress(event, searchHotkeySetting.value)) {
      _searchFocus.requestFocus();
      return KeyEventResult.handled;
    }
    final asyncState = ref.read(clipHistoryNotifierProvider);
    final state = asyncState.valueOrNull;
    if (state == null) return KeyEventResult.ignored;
    final ui = ref.read(summaryPanelStateProvider);
    final visible = _visibleItems(state, ui);
    final groups = _groups(visible);
    final cards = _flat(groups);
    if (cards.isEmpty) return KeyEventResult.ignored;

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

  /// Drives the off-screen branch of [_scrollToCursor] — with the lazy card
  /// list an unbuilt card has no context, so the scroll goes by index
  /// geometry instead (fixed [itemExtent] makes index → offset exact).
  final ScrollController _cardScroll = ScrollController();

  /// One card's occupied width in the flow (card + its horizontal padding).
  static const double _cardExtent =
      SummaryCard.cardWidth + 2 * QCopySpacing.space1;

  void _scrollToCursor() {
    final state = ref.read(clipHistoryNotifierProvider).valueOrNull;
    if (state == null) return;
    final visible = _visibleItems(state, ref.read(summaryPanelStateProvider));
    final cards = _flat(_groups(visible));
    if (cards.isEmpty) return;
    final cursor =
        ref.read(summaryPanelStateProvider).cursor.clamp(0, cards.length - 1);
    final context = _cardKey(cards[cursor].dedupHash).currentContext;
    if (context != null) {
      Scrollable.ensureVisible(
        context,
        duration: QCopyMotion.fast,
        curve: QCopyMotion.easeOut,
        alignment: 0.15,
      );
      return;
    }
    // The card is outside the lazy viewport (never built → no context):
    // scroll by index geometry — the fixed itemExtent keeps the mapping
    // exact. Same 0.15 leading alignment the ensureVisible path uses.
    if (!_cardScroll.hasClients) return;
    final position = _cardScroll.position;
    final slack = position.viewportDimension - _cardExtent;
    final target = (cursor * _cardExtent - 0.15 * slack)
        .clamp(0.0, position.maxScrollExtent);
    _cardScroll.animateTo(
      target,
      duration: QCopyMotion.fast,
      curve: QCopyMotion.easeOut,
    );
  }

  // -- Build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final asyncState = ref.watch(clipHistoryNotifierProvider);
    final ui = ref.watch(summaryPanelStateProvider);

    // 2026-10 (Paste 版式): the WINDOW is the strip — the intent shell frames
    // it at the screen bottom, full work-area width, transparent — so the
    // panel fills its host instead of fractioning it, and the page paints
    // nothing behind the rounded top edge.
    return QCopyStyleScope.fluent(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Align(
          alignment: Alignment.bottomCenter,
          child: SlideTransition(
            position: _slideAnimation,
            child: FadeTransition(
              opacity: _enterController,
              // 液态玻璃 B: the panel body is overlay-tier glass — the strip
              // window is transparent, so the frosted blur works against
              // whatever is behind it (the desktop).
              child: GlassPanel(
                radius: QCopyRadius.lg,
                child: Focus(
                  focusNode: _panelFocus,
                  onKeyEvent: _onKeyEvent,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTopBar(l10n, theme, style),
                      Divider(
                          height: 1,
                          thickness: 1,
                          color: theme.brightness == Brightness.light
                              ? QCopyGlassColors.hairLight
                              : QCopyGlassColors.hairDark),
                      Expanded(
                        child: asyncState.when(
                          loading: () => const HistorySkeleton(),
                          error: (e, _) =>
                              // 桌面端允许未配对: the summon panel stays
                              // reachable from the tray while unpaired —
                              // name the situation and hand over to the
                              // guide (main window) instead of a fake
                              // cache error.
                              e is StoreUnavailableError && e.unpaired
                                  ? QCopyUnpairedState(
                                      onPair: () => windowIntentBus.emit(const
                                          WindowIntent(
                                          WindowRoutes.pairingGuide)),
                                    )
                                  : HistoryErrorState(
                                      onRetry: () => ref
                                          .read(clipHistoryNotifierProvider
                                              .notifier)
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
                            color: theme.brightness == Brightness.light
                                ? QCopyGlassColors.hairLight
                                : QCopyGlassColors.hairDark),
                        _buildBottomBar(l10n, theme),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ),
      ),
    );
  }

  /// Top bar: the search field, nothing else (2026-10-31 user request: the
  /// type-tab row and the 「全部终端」 flyout under the search box are gone —
  /// the strip is 320px tall and the chips were eating the card flow).
  Widget _buildTopBar(
    AppLocalizations l10n,
    ThemeData theme,
    QCopyStyleProfile style,
  ) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        style.gutter,
        QCopySpacing.space3,
        style.gutter,
        QCopySpacing.space2,
      ),
      child: QCopySearchField(
        controller: _searchController,
        focusNode: _searchFocus,
        hintText: l10n.historySearchHint,
        // 角标亮出当前生效的搜索快捷键（读 searchHotkeySetting，用户改了
        // 设置角标跟着换）——条内按下它焦点即进搜索框。
        showSearchShortcut: true,
        onChanged: _onSearchChanged,
        onClear: () {
          _searchController.clear();
          ref.read(clipHistoryNotifierProvider.notifier).clearSearch();
          ref.read(summaryPanelStateProvider.notifier).resetCursor();
        },
        clearTooltip: l10n.historyClearSearch,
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
      // Unpaired graph (typed by the store seam): the panel degrades to the
      // pairing CTA; any other load failure keeps the retryable error.
      final err = state.error;
      if (err is StoreUnavailableError && err.unpaired) {
        return QCopyUnpairedState(
          onPair: () =>
              windowIntentBus.emit(const WindowIntent(WindowRoutes.pairingGuide)),
        );
      }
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

    // 2026-10 (Paste 版式): ONE horizontal strip whose cards fill the panel
    // height. The 今天 → 近期 order survives INSIDE the flow (favorited
    // cards flow chronologically — 2026-12-17 用户决定, no pinned-first
    // grouping) and every card already carries its own time + pin marker,
    // so the stacked group rows — which is what made the panel read as a
    // wrapped grid of short cards — are gone.
    return _cardRow(cards, 0, cursor);
  }

  /// The card strip (AC11/AC12).
  ///
  /// The cards ride a horizontal scroll viewport: the flow scrolls when the
  /// cards outrun the panel width (never a RenderFlex overflow), and that
  /// viewport is the scrollable ancestor [Scrollable.ensureVisible] targets
  /// in [_scrollToCursor] — the ←/→ cursor always brings the selected card
  /// into view. Cards stretch to the strip's full height (AC11) via the
  /// viewport's tight height against each item.
  ///
  /// LAZY on purpose (2026-10-31 Windows crash): a SingleChildScrollView+Row
  /// built ALL `getRecent(200)` cards in one frame, and every image-shaped
  /// card decoded its full-resolution bytes ([SummaryCard._ImagePreview] /
  /// [bubblePreviewProvider]) — a history full of photos blew the process up
  /// right after `history.load`, with no Dart-level trace. [ListView.builder]
  /// instantiates only the visible window; the byte loads follow the
  /// listeners, so memory now scales with what is on screen, not with the
  /// store. [itemExtent] is the fixed card geometry (216 card + 2×4 padding)
  /// so layout cost stays O(visible) too.
  Widget _cardRow(
    List<RecentItem> items,
    int offset,
    int cursor,
  ) {
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      controller: _cardScroll,
      padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space3),
      itemExtent: SummaryCard.cardWidth + 2 * QCopySpacing.space1,
      itemCount: items.length,
      itemBuilder: (context, i) {
        return KeyedSubtree(
          key: _cardKey(items[i].dedupHash),
          child: SummaryCard(
            item: items[i],
            selected: offset + i == cursor,
            onTap: () => _selectItem(items[i]),
            onSecondaryTap: (position) =>
                _openCardMenu(items[i], position),
          ),
        );
      },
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
        onSaveImage: (_) => _saveImageAs(item),
        onCopyImage: (_) => _copyImage(item),
        onTogglePin: _togglePin,
        onCopyText: (_) => _selectItem(item),
        onDelete: _deleteItem,
      ),
    );
  }

  /// 保存图片 (#202)：本机已有的缓存副本走系统另存为；还没到本机的条目
  /// 明说，不假装成功。
  Future<void> _saveImageAs(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final path =
        await ref.read(mobileDownloadServiceProvider).localPath(item);
    if (!mounted) return;
    if (path == null) {
      _reportNotLocal(l10n);
      return;
    }
    final exportName = clipExportFilename(item, sourcePath: path);
    final saved = await ref
        .read(filePickerProvider)
        .saveFileAs(fileName: exportName, sourcePath: path);
    if (saved != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.fileSavedTo(exportName))),
      );
    }
  }

  /// 复制图片 (#202)：与聊天页共用同一条 writeImage 臂。
  Future<void> _copyImage(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final status = await copyClipImageToPasteboard(ref, item);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch (status) {
          ClipImageCopyStatus.copied => l10n.copiedSnackbar,
          ClipImageCopyStatus.notLocal => l10n.shareNotLocalSnackbar,
          ClipImageCopyStatus.unsupported => l10n.copyImageFailedSnackbar,
        }),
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
    final exportName = clipExportFilename(item, sourcePath: path);
    final ok = await ref.read(openClipProvider).openLocalFile(
          path,
          filename: exportName,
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
      String? named;
      if (path != null) {
        final name = clipExportFilename(item, sourcePath: path);
        named = await ref.read(openClipProvider).materialise(
              path,
              filename: name,
              folder: item.dedupHash,
            );
      } else if (isImageShapedClip(item)) {
        final preview =
            await ref.read(imagePreviewStoreProvider).read(item.dedupHash);
        if (!mounted) return;
        if (preview != null && preview.isNotEmpty) {
          final name = clipExportFilename(item, headerBytes: preview);
          named = await ref.read(openClipProvider).materialiseBytes(
                preview,
                filename: name,
                folder: item.dedupHash,
              );
        }
      }
      if (!mounted) return;
      if (named == null) {
        _reportNotLocal(l10n);
        return;
      }
      final presented = await share.shareFile(named);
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

/// 图片落 pasteboard 的结果 —— 决定浮窗收不收、⌘V 发不发。
enum _PictureStaging {
  /// 字节已经写上，可以贴。
  staged,

  /// 内容不在本机：浮窗留着，让用户先下载（贴一条空文本比不贴更糟）。
  notLocal,

  /// 本机已复制，只是这个宿主没有图片写入臂（非 macOS）—— 维持「只复制」。
  unsupported,
}

