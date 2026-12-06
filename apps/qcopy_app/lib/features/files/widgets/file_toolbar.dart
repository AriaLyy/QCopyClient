/// The file page's toolbar (方案 B 「专业紧凑列表」, 2026-11).
///
/// ONE row: search (flex) → 类型筛选 flyout → 排序 flyout → 视图切换.
///
/// The phone band keeps its own stacked 「搜索一行 / 筛选一行」 layout in the
/// page (AC5 zero regression), so this widget is the desktop / tablet toolbar
/// only.
library;

import 'package:flutter/material.dart';

import 'package:qcopy_app/features/files/file_list_state.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_filter_menu.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_search_field.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// The file page's single-row toolbar.
class FileToolbar extends StatelessWidget {
  /// Constructs the toolbar.
  const FileToolbar({
    required this.searchController,
    required this.searchFocus,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.filter,
    required this.onFilterChanged,
    required this.sort,
    required this.onSortChanged,
    required this.view,
    required this.onViewChanged,
    this.showKeyHint = true,
    super.key,
  });

  /// Page-owned search controller.
  final TextEditingController searchController;

  /// Page-owned search focus node (⌘F / Ctrl+F target).
  final FocusNode searchFocus;

  /// Keystroke sink (the notifier debounces).
  final ValueChanged<String> onSearchChanged;

  /// Clear action.
  final VoidCallback onClearSearch;

  /// Active file-type filter.
  final FileFilterType filter;

  /// Reports a file-type pick.
  final ValueChanged<FileFilterType> onFilterChanged;

  /// Active sort order.
  final FileSortMode sort;

  /// Reports a sort pick.
  final ValueChanged<FileSortMode> onSortChanged;

  /// Active pane shape.
  final FileViewMode view;

  /// Reports a view toggle.
  final ValueChanged<FileViewMode> onViewChanged;

  /// Render the search-shortcut chip (`⌘` `F` / `Ctrl` `F`) inside the field
  /// (desktop-only affordance).
  final bool showKeyHint;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    final filterMenu = QCopyFilterMenu<FileFilterType>(
      tooltip: l10n.assistantFilterTooltip,
      selected: filter,
      onSelected: onFilterChanged,
      options: [
        for (final value in FileFilterType.values)
          QCopyFilterOption<FileFilterType>(
            value: value,
            label: _filterLabel(value, l10n),
          ),
      ],
    );

    final sortMenu = QCopyFilterMenu<FileSortMode>(
      tooltip: l10n.fileSortTooltip,
      icon: Icons.sort,
      selected: sort,
      onSelected: onSortChanged,
      options: [
        for (final value in FileSortMode.menuOrder)
          QCopyFilterOption<FileSortMode>(
            value: value,
            label: _sortLabel(value, l10n),
          ),
      ],
    );

    final isList = view == FileViewMode.list;
    final viewButton = IconButton(
      key: const Key('file_toolbar_view_toggle'),
      tooltip: isList ? l10n.fileViewGrid : l10n.fileViewList,
      icon: Icon(isList ? Icons.grid_view_outlined : Icons.view_list_outlined),
      onPressed: () =>
          onViewChanged(isList ? FileViewMode.grid : FileViewMode.list),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space4,
        QCopySpacing.space3,
        QCopySpacing.space4,
        QCopySpacing.space2,
      ),
      child: Row(
        key: const Key('file_list_toolbar'),
        children: [
          Expanded(
            child: QCopySearchField(
              controller: searchController,
              focusNode: searchFocus,
              hintText: l10n.fileListSearchHint,
              onChanged: onSearchChanged,
              onClear: onClearSearch,
              clearTooltip: l10n.searchClear,
              showSearchShortcut: showKeyHint,
            ),
          ),
          const SizedBox(width: QCopySpacing.space2),
          filterMenu,
          const SizedBox(width: QCopySpacing.space2),
          sortMenu,
          const SizedBox(width: QCopySpacing.space1),
          viewButton,
        ],
      ),
    );
  }

  String _filterLabel(FileFilterType value, AppLocalizations l10n) =>
      switch (value) {
        FileFilterType.all => l10n.fileListFilterAll,
        FileFilterType.document => l10n.fileListFilterDocument,
        FileFilterType.image => l10n.fileListFilterImage,
        FileFilterType.archive => l10n.fileListFilterArchive,
        FileFilterType.other => l10n.fileListFilterOther,
      };

  String _sortLabel(FileSortMode value, AppLocalizations l10n) =>
      switch (value) {
        FileSortMode.newest => l10n.fileSortNewest,
        FileSortMode.oldest => l10n.fileSortOldest,
        FileSortMode.size => l10n.fileSortSize,
      };
}
