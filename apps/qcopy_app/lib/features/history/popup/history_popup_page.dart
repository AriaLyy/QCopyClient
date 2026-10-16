// T-20 (D-F03 / US-T02 / US-T09): History popup page — 380 x 480 floating
// panel for browsing, searching, pinning, and deleting recent clips.
//
// Layout (UI design §3.1):
//   ┌─────────────────────────────┐
//   │ [Search .................. X]│  ← fixed top, debounce 200 ms
//   ├─────────────────────────────┤
//   │ Pinned (N)                  │  ← section header (when items pinned)
//   │   [item] [item] ...         │
//   │ Recent                      │
//   │   [item] [item] ...         │
//   ├─────────────────────────────┤
//   │ Offline · local cache only  │  ← shown when offline
//   └─────────────────────────────┘
//
// Style (style guide §11.1): this is a Windows-Fluent surface, so the whole
// popup is scoped with [QCopyStyleScope.fluent] once and every part below it —
// search field, section headers, rows, state views — renders through the shared
// components reading that profile. There is no second implementation of any of
// those here.
//
// Keyboard (spec §8): ↑↓ select, Enter copy+top, Esc close, ⌘P pin, ⌘⌫ delete.
// Animations (spec §9): enter 150 ms ease-out (scale+slide+fade); reduced
// motion → instant.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/history/popup/history_popup_providers.dart';
import 'package:qcopy_app/features/history/popup/history_popup_state.dart';
import 'package:qcopy_app/features/history/popup/widgets/history_states.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_item_row.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_section_header.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Popup width (UI design §3 / spec §7.8).
const double kPopupWidth = 380;

/// Popup max height (UI design §3).
const double kPopupMaxHeight = 480;

/// The history popup panel (T-20).
///
/// Wrap in a window or overlay. [onClose] is called on Esc /失焦.
class HistoryPopupPage extends ConsumerStatefulWidget {
  /// Creates the popup.
  const HistoryPopupPage({
    super.key,
    this.onClose,
    this.onCopied,
  });

  /// Called when the user dismisses the popup (Esc / ⌘K toggle).
  final VoidCallback? onClose;

  /// Called after an item is copied to the clipboard (for toast / window hide).
  final VoidCallback? onCopied;

  @override
  ConsumerState<HistoryPopupPage> createState() => _HistoryPopupPageState();
}

class _HistoryPopupPageState extends ConsumerState<HistoryPopupPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _scrollController = ScrollController();

  late final AnimationController _enterController;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;
  late final Animation<Offset> _slideAnimation;

  /// Index into the combined visible list (pinned + recent) for keyboard nav.
  int _selectedIndex = 0;

  bool _animationsInitialized = false;

  @override
  void initState() {
    super.initState();
    _searchFocus.requestFocus();

    _enterController = AnimationController(
      vsync: this,
      duration: QCopyMotion.fast,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _enterController,
      curve: QCopyMotion.easeOut,
    );
    _scaleAnimation = Tween<double>(begin: 0.96, end: 1.0).animate(
      CurvedAnimation(parent: _enterController, curve: QCopyMotion.easeOut),
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.04), end: Offset.zero).animate(
      CurvedAnimation(parent: _enterController, curve: QCopyMotion.easeOut),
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
    _searchController.dispose();
    _searchFocus.dispose();
    _scrollController.dispose();
    _enterController.dispose();
    super.dispose();
  }

  bool get _disableAnimations => MediaQuery.disableAnimationsOf(context);

  // -- Actions -------------------------------------------------------------

  void _onSearchChanged(String value) {
    // The notifier owns the 200 ms debounce (kSearchDebounce). The page
    // calls setQuery directly so there is a single debounce point.
    ref.read(clipHistoryNotifierProvider.notifier).setQuery(value);
    setState(() => _selectedIndex = 0);
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(clipHistoryNotifierProvider.notifier).clearSearch();
    setState(() => _selectedIndex = 0);
  }

  Future<void> _selectItem(RecentItem item) async {
    await ref.read(clipHistoryNotifierProvider.notifier).selectAndCopy(item);
    widget.onCopied?.call();
    widget.onClose?.call();
  }

  Future<void> _togglePin(RecentItem item) async {
    await ref.read(clipHistoryNotifierProvider.notifier).togglePin(item);
  }

  Future<void> _deleteItem(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    await ref.read(clipHistoryNotifierProvider.notifier).delete(item);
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
              await ref.read(clipHistoryNotifierProvider.notifier).refresh();
            },
          ),
        ),
      );
    }
  }

  // -- Keyboard navigation -------------------------------------------------

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final state = ref.read(clipHistoryNotifierProvider).valueOrNull;
    if (state == null) return KeyEventResult.ignored;
    final allItems = [...state.pinnedItems, ...state.recentItems];
    if (allItems.isEmpty) return KeyEventResult.ignored;

    final key = event.logicalKey;
    // Modifier test shared by ⌘P / ⌘⌫ — parenthesised because `&&` binds
    // tighter than `||`: without the parens a bare Ctrl press used to match
    // every key and fire the action.
    final modifierHeld = HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isControlPressed;

    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() {
        _selectedIndex = (_selectedIndex + 1).clamp(0, allItems.length - 1);
      });
      _scrollToSelected();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() {
        _selectedIndex = (_selectedIndex - 1).clamp(0, allItems.length - 1);
      });
      _scrollToSelected();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter) {
      if (_selectedIndex < allItems.length) {
        _selectItem(allItems[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      widget.onClose?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace && modifierHeld) {
      // ⌘⌫ delete
      if (_selectedIndex < allItems.length) {
        _deleteItem(allItems[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyP && modifierHeld) {
      // ⌘P toggle pin
      if (_selectedIndex < allItems.length) {
        _togglePin(allItems[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Scrolls the keyboard selection back into view.
  ///
  /// One [QCopyDesktopDimens.historyTileHeight] step per row index (the
  /// interleaved section headers make this an estimate on purpose) — the
  /// target is clamped to what the list can actually scroll.
  void _scrollToSelected() {
    if (!_scrollController.hasClients) return;
    final step = QCopyDesktopDimens.historyTileHeight;
    final target = _selectedIndex * step;
    final maxExtent = _scrollController.position.maxScrollExtent;
    _scrollController.animateTo(
      target.clamp(0.0, maxExtent),
      duration: QCopyMotion.fast,
      curve: QCopyMotion.easeOut,
    );
  }

  // -- Build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final asyncState = ref.watch(clipHistoryNotifierProvider);

    return QCopyStyleScope.fluent(
      child: Builder(
        builder: (context) {
          // Inside the scope, so the popup chrome reads the family it declares.
          final style = QCopyStyleProfile.of(context);
          return Focus(
            autofocus: true,
            onKeyEvent: _onKeyEvent,
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: SlideTransition(
                position: _slideAnimation,
                child: ScaleTransition(
                  scale: _scaleAnimation,
                  child: Material(
                    elevation: 0,
                    color: Colors.transparent,
                    child: Container(
                      width: kPopupWidth,
                      height: kPopupMaxHeight,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(style.cardRadius),
                        boxShadow: QCopyElevation.elevation2(theme.brightness),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          _buildSearchBar(l10n, style),
                          Expanded(
                            child: asyncState.when(
                              loading: () => const HistorySkeleton(),
                              error: (e, _) => HistoryErrorState(
                                onRetry: () => ref
                                    .read(clipHistoryNotifierProvider.notifier)
                                    .refresh(),
                              ),
                              data: (state) => _buildBody(state, l10n),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchBar(AppLocalizations l10n, QCopyStyleProfile style) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: style.gutter,
        vertical: QCopySpacing.space3,
      ),
      child: QCopySearchField(
        controller: _searchController,
        hintText: l10n.historySearchHint,
        focusNode: _searchFocus,
        onChanged: _onSearchChanged,
        onClear: _clearSearch,
        clearTooltip: l10n.historyClearSearch,
      ),
    );
  }

  Widget _buildBody(ClipHistoryState state, AppLocalizations l10n) {
    if (state.error != null) {
      return HistoryErrorState(
        onRetry: () => ref.read(clipHistoryNotifierProvider.notifier).refresh(),
      );
    }
    if (state.isEmpty) {
      return const HistoryEmptyState();
    }
    if (state.hasNoResults) {
      return HistoryNoResults(query: state.query, onClear: _clearSearch);
    }

    final pinned = state.pinnedItems;
    final recent = state.recentItems;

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
                  label: '${l10n.historyPinnedSection} (${pinned.length})',
                );
              }
              // Pinned items.
              if (pinned.isNotEmpty && index >= 1 && index <= pinned.length) {
                final item = pinned[index - 1];
                return _clipRow(item, index - 1 == _selectedIndex, l10n);
              }
              // Recent section header.
              final recentHeaderOffset = pinned.isEmpty ? 0 : pinned.length + 1;
              if (index == recentHeaderOffset) {
                return QCopySectionHeader(label: l10n.historyRecentSection);
              }
              // Recent items.
              final recentIndex = index - recentHeaderOffset - 1;
              if (recentIndex >= 0 && recentIndex < recent.length) {
                final item = recent[recentIndex];
                final absoluteIndex = pinned.length + recentIndex;
                return _clipRow(item, absoluteIndex == _selectedIndex, l10n);
              }
              return const SizedBox.shrink();
            },
          ),
        ),
        if (state.isOffline) const HistoryOfflineBar(),
      ],
    );
  }

  /// Maps one [RecentItem] onto the shared row (2026-10 consolidation: the
  /// row widget itself lives in `qcopy_item_row.dart` now).
  Widget _clipRow(RecentItem item, bool selected, AppLocalizations l10n) {
    final isFile = item.type == ClipItemType.fileSmall ||
        item.type == ClipItemType.fileLarge;
    final primary = _primaryLabel(item, l10n);
    final secondary = _secondaryLabel(item, l10n);
    final data = QCopyItemRowData(
      type: item.type,
      primary: primary,
      secondary: secondary,
      primaryMono: isFile,
      kind: switch (item.type) {
        ClipItemType.image => FileClipKind.image,
        ClipItemType.fileSmall ||
        ClipItemType.fileLarge =>
          FileMetadata.fromItem(item).kind,
        ClipItemType.text => FileClipKind.other,
      },
      pinned: item.pinned,
      actions: {
        item.pinned ? QCopyItemAction.unpin : QCopyItemAction.pin,
        QCopyItemAction.delete,
      },
    );
    return QCopyItemRow(
      key: ValueKey(item.dedupHash),
      data: data,
      selected: selected,
      semanticLabel: [
        primary,
        secondary,
        if (item.pinned) l10n.a11yItemPinnedState,
      ].join(', '),
      onTap: () => _selectItem(item),
      onAction: (action) => switch (action) {
        QCopyItemAction.pin || QCopyItemAction.unpin => _togglePin(item),
        QCopyItemAction.delete => _deleteItem(item),
        _ => {},
      },
    );
  }
}

/// Primary line of a clip row: preview text / image label / filename
/// (spec §7.1). Shared with the row's screen-reader label (PRD §5).
String _primaryLabel(RecentItem item, AppLocalizations l10n) {
  switch (item.type) {
    case ClipItemType.text:
      return item.payload ?? '';
    case ClipItemType.image:
      return l10n.historyImageGeneric;
    case ClipItemType.fileSmall:
    case ClipItemType.fileLarge:
      final name = clipDisplayLabel(item);
      return name.isEmpty ? l10n.historyFileNotDownloaded : name;
  }
}

/// Secondary meta line of a clip row: source app + time (+ not-downloaded
/// state for large files). Shared with the row's screen-reader label.
String _secondaryLabel(RecentItem item, AppLocalizations l10n) {
  final parts = <String>[];
  if (item.sourceApp != null) parts.add(item.sourceApp!);
  parts.add(_formatTime(item.clientTs));
  if (item.type == ClipItemType.fileLarge && item.payload == null) {
    parts.add(l10n.historyFileNotDownloaded);
  }
  return parts.join(' · ');
}

/// Relative time formatter ( simplistic — full intl relative time is a
/// future enhancement; spec §11 says "刚刚 / 3 分钟前" etc.).
String _formatTime(int ms) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final diff = now - ms;
  final oneMinute = const Duration(minutes: 1).inMilliseconds;
  final oneHour = const Duration(hours: 1).inMilliseconds;
  final oneDay = const Duration(days: 1).inMilliseconds;
  if (diff < oneMinute) return 'now';
  if (diff < oneHour) return '${diff ~/ oneMinute}m';
  if (diff < oneDay) return '${diff ~/ oneHour}h';
  return '${diff ~/ oneDay}d';
}
