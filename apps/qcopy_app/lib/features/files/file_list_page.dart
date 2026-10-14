// T-24 (US-T07 / UI §7.6): Desktop file list page — 720 x 560 standalone
// window for file-class clip items and download lifecycle management.
//
// Layout (UI design §7.6.3):
//   ┌───────────────────────────────────────────┐
//   │ Files [· Downloading N]                    │  ← title bar
//   ├───────────────────────────────────────────┤
//   │ [search...........................]        │  ← search (debounce 200ms)
//   │ [All] [Documents] [Images] [Archives] ...  │  ← filter chips
//   ├───────────────────────────────────────────┤
//   │ Pinned (N)                                 │
//   │   [file item with badge + actions]         │
//   │ Recent                                     │
//   │   [file item with badge + actions]         │
//   ├───────────────────────────────────────────┤
//   │ ● Connected · device | Downloading N       │  ← status bar
//   └───────────────────────────────────────────┘
//
// Keyboard (UI §7.6.4): ⌘F search, ↑↓ navigate, Enter primary action,
// ⌘O open, ⌘D download, ⌘P pin, ⌘⌫ delete, Esc clear search.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart' show openClipProvider;
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart'
    show downloadCacheStoreProvider, previewBytesProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/widgets/file_empty_states.dart';
import 'package:qcopy_app/features/files/widgets/file_list_tile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Window width (UI §7.6.1: 720 x 560).
const double kFileListWindowWidth = 720;

/// Window height (UI §7.6.1).
const double kFileListWindowHeight = 560;

/// The file list page (T-24).
///
/// Wrap in a desktop window. [onClose] is called on ⌘W / close button.
/// [initialFocusKey] sets the notification-jump target (UI §7.6.1 entry 2).
class FileListPage extends ConsumerStatefulWidget {
  /// Creates the file list page.
  const FileListPage({
    super.key,
    this.onClose,
    this.initialFocusKey,
  });

  /// Called when the user dismisses the window.
  final VoidCallback? onClose;

  /// Dedup hash of the file to scroll to and highlight on open
  /// (notification jump-to, UI §7.6.1 entry 2 / AC-T24-5).
  final String? initialFocusKey;

  @override
  ConsumerState<FileListPage> createState() => _FileListPageState();
}

class _FileListPageState extends ConsumerState<FileListPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _scrollController = ScrollController();

  /// Hashes whose completion already opened the save dialog (once each).
  final Set<String> _saveAsOffered = <String>{};

  late final AnimationController _enterController;
  late final Animation<double> _fadeAnimation;

  /// -1 until the keyboard actually moves the cursor — painting row 0 as
  /// selected on open just looked like a stuck highlight.
  int _selectedIndex = -1;
  bool _animationsInitialized = false;
  String? _highlightKey;

  /// Offers a freshly downloaded blob through the system save dialog; a
  /// cancel keeps the cache copy (tap-open still works).
  Future<void> _offerSaveAs(RecentItem item) async {
    final path =
        await ref.read(downloadCacheStoreProvider).pathFor(item.dedupHash);
    if (!mounted) return;
    final label = clipDisplayLabel(item);
    final name = label.isEmpty ? item.dedupHash : label;
    try {
      final saved = await ref
          .read(filePickerProvider)
          .saveFileAs(fileName: name, sourcePath: path);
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
            content: Text(
                AppLocalizations.of(context)!.fileSaveFailedSnackbar),
          ),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _highlightKey = widget.initialFocusKey;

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
    _searchController.dispose();
    _searchFocus.dispose();
    _scrollController.dispose();
    _enterController.dispose();
    super.dispose();
  }

  bool get _disableAnimations => MediaQuery.disableAnimationsOf(context);

  // -- Actions -----------------------------------------------------------

  void _onSearchChanged(String value) {
    ref.read(fileListNotifierProvider.notifier).setQuery(value);
    setState(() => _selectedIndex = 0);
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(fileListNotifierProvider.notifier).setQuery('');
    setState(() => _selectedIndex = 0);
  }

  void _setFilter(FileFilterType filter) {
    ref.read(fileListNotifierProvider.notifier).setFilter(filter);
    setState(() => _selectedIndex = 0);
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
          duration: const Duration(seconds: 3),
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

  // -- Keyboard ----------------------------------------------------------

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final state = ref.read(fileListNotifierProvider).valueOrNull;
    if (state == null) return KeyEventResult.ignored;
    final allItems = [...state.pinnedFileItems, ...state.recentFileItems];
    if (allItems.isEmpty) return KeyEventResult.ignored;

    final key = event.logicalKey;
    // ⌘ on macOS, Ctrl on Windows — same shortcut, platform modifier.
    final isMeta = HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isControlPressed;

    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() {
        _selectedIndex = (_selectedIndex + 1).clamp(0, allItems.length - 1);
      });
      _scrollToSelected(allItems.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() {
        _selectedIndex = (_selectedIndex - 1).clamp(0, allItems.length - 1);
      });
      _scrollToSelected(allItems.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter) {
      if (_selectedIndex >= 0 && _selectedIndex < allItems.length) {
        final item = allItems[_selectedIndex];
        final dlState = state.downloadStateFor(item.dedupHash);
        switch (dlState.status) {
          case DownloadStatus.notDownloaded:
            _startDownload(item.dedupHash);
            break;
          case DownloadStatus.downloaded:
            // Open via OS handler.
            break;
          case DownloadStatus.failed when dlState.isRetryable:
            _retryDownload(item.dedupHash);
            break;
          default:
            break;
        }
      }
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
      if (_selectedIndex >= 0 && _selectedIndex < allItems.length) {
        _togglePin(allItems[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace && isMeta) {
      if (_selectedIndex >= 0 && _selectedIndex < allItems.length) {
        _deleteItem(allItems[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF && isMeta) {
      _searchFocus.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _scrollToSelected(int total) {
    if (!_scrollController.hasClients) return;
    final target = _selectedIndex * kFileListRowHeight;
    if (_disableAnimations) {
      _scrollController.jumpTo(
        target.clamp(0.0, _scrollController.position.maxScrollExtent),
      );
    } else {
      _scrollController.animateTo(
        target.clamp(0.0, _scrollController.position.maxScrollExtent),
        duration: const Duration(milliseconds: 100),
        curve: QCopyMotion.easeOut,
      );
    }
  }

  // -- Build -------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final asyncState = ref.watch(fileListNotifierProvider);

    // 2026-10: a download reaching `done` opens the system save dialog once
    // per item (下载 = 选保存位置). Items already done when the page opens are
    // seeded silently — reopening the list must not spam dialogs.
    ref.listen(fileListNotifierProvider, (previous, next) {
      final prevStates = previous?.valueOrNull?.downloadStates;
      final state = next.valueOrNull;
      if (state == null || prevStates == null) return;
      state.downloadStates.forEach((hash, download) {
        if (download.status != DownloadStatus.downloaded) return;
        if (prevStates[hash]?.status == DownloadStatus.downloaded) return;
        if (!_saveAsOffered.add(hash)) return;
        final matches = state.items.where((i) => i.dedupHash == hash);
        if (matches.isEmpty) return;
        unawaited(_offerSaveAs(matches.first));
      });
    });

    return Focus(
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: FadeTransition(
        opacity: _fadeAnimation,
        child: Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          appBar: _buildAppBar(l10n, theme, asyncState.valueOrNull),
          body: Column(
            children: [
              _buildSearchAndFilters(l10n, theme),
              Expanded(
                child: asyncState.when(
                  loading: () => const Column(
                    children: [
                      LinearProgressIndicator(),
                      Expanded(child: FileListSkeleton()),
                    ],
                  ),
                  error: (e, _) => FileListErrorState(
                    onRetry: () =>
                        ref.read(fileListNotifierProvider.notifier).refresh(),
                  ),
                  data: (state) => _buildBody(state, l10n, theme),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    AppLocalizations l10n,
    ThemeData theme,
    FileListViewState? state,
  ) {
    final activeCount = state?.activeDownloadCount ?? 0;
    final title = activeCount > 0
        ? l10n.fileListDownloadingTitle(activeCount)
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

  Widget _buildSearchAndFilters(AppLocalizations l10n, ThemeData theme) {
    final state = ref.watch(fileListNotifierProvider).valueOrNull;
    final currentFilter = state?.filter ?? FileFilterType.all;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(QCopySpacing.space3),
          child: TextField(
            controller: _searchController,
            focusNode: _searchFocus,
            onChanged: _onSearchChanged,
            style: theme.textTheme.bodyMedium,
            decoration: InputDecoration(
              hintText: l10n.fileListSearchHint,
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: _clearSearch,
                    )
                  : null,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: QCopySpacing.space3,
                vertical: QCopySpacing.space2,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(QCopyRadius.pill),
                borderSide: BorderSide(color: theme.dividerColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(QCopyRadius.pill),
                borderSide: BorderSide(color: theme.dividerColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(QCopyRadius.pill),
                borderSide: BorderSide(
                  color: theme.colorScheme.primary,
                  width: 2,
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space3,
          ),
          child: SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: FileFilterType.values.map((filter) {
                final selected = filter == currentFilter;
                return _FilterChip(
                  label: _filterLabel(filter, l10n),
                  selected: selected,
                  onTap: () => _setFilter(filter),
                );
              }).toList(),
            ),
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
        onRetry: () =>
            ref.read(fileListNotifierProvider.notifier).refresh(),
      );
    }
    if (state.isEmpty) {
      return const FileListEmptyState();
    }
    if (state.hasNoResults) {
      return FileListNoResults(onClear: _clearSearch);
    }

    final pinned = state.pinnedFileItems;
    final recent = state.recentFileItems;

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
                return _SectionHeader(
                  label: l10n.fileListPinnedSection(pinned.length),
                );
              }
              // Pinned items.
              if (pinned.isNotEmpty && index >= 1 && index <= pinned.length) {
                final item = pinned[index - 1];
                return _buildTile(item, state, l10n, theme, index - 1);
              }
              // Recent section header.
              final recentHeaderOffset =
                  pinned.isEmpty ? 0 : pinned.length + 1;
              if (index == recentHeaderOffset) {
                return _SectionHeader(label: l10n.fileListRecentSection);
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

  Widget _buildTile(
    RecentItem item,
    FileListViewState state,
    AppLocalizations l10n,
    ThemeData theme,
    int absoluteIndex,
  ) {
    final dlState = state.downloadStateFor(item.dedupHash);
    final isSelected = absoluteIndex == _selectedIndex ||
        item.dedupHash == _highlightKey;
    // Image-kind files show their real thumbnail; the bytes only exist for
    // clips that arrived with an inline preview, so watch lazily by kind.
    final preview = FileMetadata.fromItem(item).kind == FileClipKind.image
        ? ref.watch(previewBytesProvider(item.dedupHash)).valueOrNull
        : null;

    return FileListTile(
      key: ValueKey(item.dedupHash),
      item: item,
      downloadState: dlState,
      selected: isSelected,
      previewBytes: preview == null ? null : Uint8List.fromList(preview),
      onDownload: () => _startDownload(item.dedupHash),
      onCancel: () => _cancelDownload(item.dedupHash),
      onRetry: () => _retryDownload(item.dedupHash),
      onOpen: () => _openItem(item),
      onSaveAs: () => _offerSaveAs(item),
      onTogglePin: () => _togglePin(item),
      onDelete: () => _deleteItem(item),
    );
  }

  /// Opens the cached copy with the OS handler — a refused launch is reported,
  /// never silently ignored (the row looks identical either way otherwise).
  Future<void> _openItem(RecentItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final path =
        await ref.read(downloadCacheStoreProvider).pathFor(item.dedupHash);
    final label = clipDisplayLabel(item);
    final ok = await ref
        .read(openClipProvider)
        .openLocalFile(path, filename: label.isEmpty ? item.dedupHash : label);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.openFailedSnackbar)),
      );
    }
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

/// Section header row (caption text).
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space4,
        QCopySpacing.space4,
        QCopySpacing.space4,
        QCopySpacing.space2,
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

/// Filter chip with selected/unselected states.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Same filter language as the assistant chat: the active pill fills with
    // the accent, inactive ones are plain text — no button chrome.
    return Padding(
      padding: const EdgeInsets.only(right: QCopySpacing.space2),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: QCopyMotion.fast,
          curve: QCopyMotion.easeInOut,
          alignment: Alignment.center,
          constraints: const BoxConstraints(
            minHeight: QCopyCompactDimens.chipHeight,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space4,
            vertical: QCopySpacing.space1,
          ),
          decoration: BoxDecoration(
            color:
                selected ? theme.colorScheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(QCopyRadius.pill),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected
                  ? theme.colorScheme.onPrimary
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
