/// The file page's category sidebar (方案 B 「专业紧凑列表」, 2026-11).
///
/// Left column of the desktop / tablet file page:
///
///   ┌──────────────────────────┐
///   │ ◻ 全部内容          128 │  ← one row per [FileCategoryNav], each
///   │ ◻ 图片               75 │    with a live count badge
///   │ ◻ 文本               41 │
///   │ ◻ 文件               12 │
///   │ ◻ 已收藏              3 │
///   │                          │
///   │ ┌──────────────────────┐ │
///   │ │ 本机 qcopy-0522…     │ │  ← device card (card-style)
///   │ │ 同步已开启 · 1 台在线 │ │  ← sync status line
///   │ └──────────────────────┘ │
///   └──────────────────────────┘
///
/// The counts are computed by [FileListViewState.countFor] under the CURRENT
/// query + type filter, so the badges track the search box instead of quoting
/// unrelated totals.
///
/// Device + sync facts come from the same seams the shell rail reads
/// ([loadedSessionConfigProvider], [liveConnectionStatusProvider]) — no
/// second source of truth, so the sidebar cannot drift from the rail.
library;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_file_palette.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show liveConnectionStatusProvider;
import 'package:qcopy_sync/qcopy_sync.dart';

/// The file page's left category column.
class FileCategorySidebar extends ConsumerWidget {
  /// Constructs the sidebar.
  const FileCategorySidebar({
    required this.counts,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// Row count per category (from [FileListViewState.countFor]).
  final Map<FileCategoryNav, int> counts;

  /// The active category.
  final FileCategoryNav selected;

  /// Reports a category pick.
  final ValueChanged<FileCategoryNav> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;

    return Container(
      key: const Key('file_category_sidebar'),
      width: QCopyFilePalette.sidebarWidth,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                QCopySpacing.space3,
                QCopySpacing.space3,
                QCopySpacing.space3,
                QCopySpacing.space2,
              ),
              child: Text(
                l10n.fileNavSectionTitle,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            for (final category in FileCategoryNav.navOrder)
              _CategoryItem(
                category: category,
                count: counts[category] ?? 0,
                selected: category == selected,
                onTap: () => onSelected(category),
              ),
            const Spacer(),
            const _DeviceCard(),
          ],
        ),
      ),
    );
  }
}

/// One sidebar row: tinted glyph, label and a count badge; the active row
/// carries the accent wash + the 2px leading bar (same language as the table
/// rows, so selection reads identically on both surfaces).
class _CategoryItem extends StatelessWidget {
  const _CategoryItem({
    required this.category,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final FileCategoryNav category;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  String _label(AppLocalizations l10n, FileCategoryNav category) =>
      switch (category) {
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
    final brightness = theme.brightness;
    final label = _label(l10n, category);
    final accent = QCopyFilePalette.forCategory(brightness, category);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space2,
        vertical: 1,
      ),
      child: Semantics(
        button: true,
        selected: selected,
        label: '$label · $count',
        child: Material(
          color: selected
              ? QCopyFilePalette.selectionFill(brightness)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          child: InkWell(
            key: Key('file_nav_${category.name}'),
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
            onTap: onTap,
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: QCopySpacing.space2,
                    vertical: QCopySpacing.space2,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        QCopyFilePalette.iconForCategory(category),
                        size: QCopyIconSize.sm,
                        color: selected ? accent : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: QCopySpacing.space2),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: selected ? accent : scheme.onSurface,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                      const SizedBox(width: QCopySpacing.space1),
                      _CountBadge(count: count, accent: selected ? accent : null),
                    ],
                  ),
                ),
                if (selected)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      width: QCopyFilePalette.selectionBarWidth,
                      height: QCopyFilePalette.sidebarRowHeight,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(1),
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
          fontSize: 10.5,
          fontFamily: QCopyTypography.monoFontFamily,
          color: accent ?? scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Bottom card: this device's name + the live sync line (方案 B: 「设备名」
/// and 「同步已开启 · N 台在线」).
///
/// Both facts degrade instead of throwing when the seams are not loaded yet
/// (unpaired / bootstrap in flight) — progressive degradation, US-T11.
class _DeviceCard extends ConsumerWidget {
  const _DeviceCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;

    final config = ref.watch(loadedSessionConfigProvider);
    final status = ref.watch(liveConnectionStatusProvider).valueOrNull ??
        const ConnectionStatus.offline();
    final online = status.state == ConnectionState.online ? 1 : 0;
    final dotColor = QCopyTheme.statusColor(
      switch (status.state) {
        ConnectionState.online => ConnectionStatusColor.online,
        ConnectionState.reconnecting => ConnectionStatusColor.reconnecting,
        _ => ConnectionStatusColor.offline,
      },
      theme.brightness,
    );

    final deviceName = (config?.deviceId ?? '').trim().isEmpty
        ? l10n.fileNavDeviceUnpaired
        : config!.deviceId;

    return Padding(
      padding: const EdgeInsets.all(QCopySpacing.space2),
      child: Container(
        key: const Key('file_sidebar_device_card'),
        padding: const EdgeInsets.all(QCopySpacing.space3),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(QCopyRadius.md),
          border: Border.all(color: scheme.outlineVariant),
          boxShadow: theme.brightness == Brightness.light
              ? QCopyElevation.elevation1Light()
              : QCopyElevation.elevation1Dark(),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  Icons.devices_outlined,
                  size: QCopyIconSize.sm,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: QCopySpacing.space2),
                Expanded(
                  child: Text(
                    deviceName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: QCopyTypography.monoFontFamily,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: QCopySpacing.space2),
            Row(
              key: const Key('file_sidebar_sync_status'),
              children: [
                Container(
                  width: QCopyFilePalette.sidebarDotSize,
                  height: QCopyFilePalette.sidebarDotSize,
                  decoration:
                      BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
                const SizedBox(width: QCopySpacing.space2),
                Expanded(
                  child: Text(
                    l10n.fileNavSyncOnline(online),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
