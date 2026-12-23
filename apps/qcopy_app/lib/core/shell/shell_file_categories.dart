/// The file categories as SUB-ITEMS of the shell rail's 文件 tab (2026-10).
///
/// The file page's own category column moved here: when the topmost route is
/// the file list (`selected == ShellTab.files`, derived from the live route
/// stack — no shadow state), the four categories render indented under the
/// 文件 entry (已收藏 left the sub-tree in 2026-12 for a rail tab of its
/// own — see [ShellTab.favorites]):
///
///   │ 📄 文件                    │  ← the rail tab (route operation)
///   │    ◻ 全部内容        128  │  ← one sub-item per [FileCategoryNav],
///   │    ◻ 图片             10  │    each with a live count badge
///   │    ◻ 文本            108  │
///   │    ◻ 文件             12  │
///
/// A sub-item is NOT a route operation — the file page is already the open
/// route, so a pick only writes [fileListNotifierProvider]'s category (the
/// same seam the page reads), and the table / grid / counts follow on their
/// own. Counts come from [FileListViewState.countFor] under the CURRENT
/// query + type filter, so the badges track the search box instead of
/// quoting unrelated totals.
///
/// The 72px icon rail collapses this section away with the rest of the
/// expanded-only chrome (a sub-tree cannot fit — nor can its counts).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/theme/qcopy_file_palette.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// The rail's file-category sub-items (expanded bands, files tab only).
class ShellFileCategories extends ConsumerWidget {
  /// Constructs the section.
  const ShellFileCategories({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fileListNotifierProvider).valueOrNull;
    final selected = state?.category ?? FileCategoryNav.all;

    return Column(
      key: const Key('shell_file_categories'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final category in FileCategoryNav.navOrder)
          _FileCategoryItem(
            category: category,
            count: state?.countFor(category) ?? 0,
            selected: category == selected,
            onTap: () => ref
                .read(fileListNotifierProvider.notifier)
                .setCategory(category),
          ),
      ],
    );
  }
}

/// One sub-item: tinted glyph, label and a count badge, indented under the
/// parent tab. The active row carries the SAME droplet as the rail tabs —
/// primary wash @ 14%, radius 10, 3px leading bar — one selection language.
class _FileCategoryItem extends StatelessWidget {
  const _FileCategoryItem({
    required this.category,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final FileCategoryNav category;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  String _label(AppLocalizations l10n) => switch (category) {
        FileCategoryNav.all => l10n.fileNavAll,
        FileCategoryNav.image => l10n.fileNavImage,
        FileCategoryNav.text => l10n.fileNavText,
        FileCategoryNav.file => l10n.fileNavFile,
        FileCategoryNav.favorite => l10n.fileNavFavorite,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final label = _label(l10n);

    return Padding(
      // Indented past the tab glyph so the tree reads at a glance.
      padding: const EdgeInsets.only(
        left: QCopySpacing.space6,
        right: QCopySpacing.space2,
      ),
      child: Semantics(
        button: true,
        selected: selected,
        label: '$label · $count',
        child: Material(
          // 液态玻璃 B: the sub-item's selection is the SAME droplet as the
          // rail tabs (primary wash @ 14%, radius 10, 3px leading bar) —
          // the old Fluent selectionFill + 2px bar + per-category hue read
          // as a different language from the tab above it.
          color: selected
              ? scheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: Key('file_nav_${category.name}'),
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Stack(
              children: [
                SizedBox(
                  height: QCopyShellDimens.railSubItemHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: QCopySpacing.space2,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          QCopyFilePalette.iconForCategory(category),
                          size: QCopyIconSize.sm,
                          color: selected ? scheme.primary : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: QCopySpacing.space2),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: selected ? scheme.primary : scheme.onSurface,
                              fontWeight:
                                  selected ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        ),
                        const SizedBox(width: QCopySpacing.space1),
                        _CountBadge(
                          count: count,
                          accent: selected ? scheme.primary : null,
                        ),
                      ],
                    ),
                  ),
                ),
                // The 3px leading bar — identical to the rail tabs' (kit
                // `.sn.on::before`), so both levels read as one language.
                if (selected)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: QCopySpacing.space2),
                      width: 3,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The pill holding a category's row count.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count, this.accent});

  final int count;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space2,
        vertical: 1,
      ),
      decoration: BoxDecoration(
        color: accent == null
            ? scheme.surfaceContainerHigh
            : accent!.withValues(alpha: QCopyAlpha.soft),
        borderRadius: BorderRadius.circular(QCopyRadius.pill),
      ),
      child: Text(
        '$count',
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: QCopyTypography.badge,
          fontFamily: QCopyTypography.monoFontFamily,
          color: accent ?? scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
