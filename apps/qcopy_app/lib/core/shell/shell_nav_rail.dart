/// The persistent left glass sidebar (液态玻璃 B 定稿侧栏, 2026-12).
///
/// Structure per the B-final preview (`sidebar()` in qcopy-glass-pages.js):
/// brand row (logo mark + QCopy + live connection dot + overflow button) →
/// the search field (opens the SmartDialog search panel, Ctrl F badge) →
/// nav rows 聊天 / 文件 (+ the four file-category sub-items on the files
/// route) / 已收藏 / 传输队列 (tri-state badge) → spacer → the pairing card
/// → 设置 → the sync status line.
///
/// Selection (kit `.sn.on`): a translucent brand wash + brand text + the
/// 3px leading bar. The icon-dock band (narrow window) collapses the same
/// structure to centered icons — same keys, same routing semantics, one
/// status affordance per band.
///
/// Tab switching stays a ROUTE operation: `pushNamedAndRemoveUntil(target,
/// (r) => r.isFirst)`; the selected tab derives from the live route stack
/// (no shadow state). Tapping the tab already on top is a no-op (2026-12
/// 「重复点击已选中的 item」).
library;

import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

import 'package:qcopy_app/core/di/debug_log.dart' show logPipeline;
import 'package:qcopy_app/core/shell/search_panel.dart';
import 'package:qcopy_app/core/shell/shell_file_categories.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_pairing_card.dart';
import 'package:qcopy_app/core/shell/shell_sync_status.dart';
import 'package:qcopy_app/core/shell/shell_scrim.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/files/file_list_providers.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart'
    show transferQueueControllerProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart'
    show QCopyKeyHint;
import 'package:qcopy_app/presentation/shared/widgets/qcopy_brand_mark.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// The shell's left glass sidebar.
class ShellNavRail extends ConsumerWidget {
  /// Constructs the sidebar.
  const ShellNavRail({
    required this.mode,
    required this.routeListenable,
    required this.topRouteName,
    required this.navigatorKey,
    required this.width,
    super.key,
  });

  /// Resolved shell mode (drives the icon-dock collapse).
  final QCopyShellMode mode;

  /// The route-stack observer — rebuilt when any route changes.
  final Listenable routeListenable;

  /// Reads the topmost route name (no shadow state).
  final String? Function() topRouteName;

  /// Root navigator the tab switches drive.
  final GlobalKey<NavigatorState> navigatorKey;

  /// Rendered rail width (236 / 212 / 64).
  final double width;

  bool get _collapsed => mode == QCopyShellMode.iconRail;

  void _selectTab(ShellTab tab) {
    final target = routeForShellTab(tab);
    // 「已经在最上面」必须问真实路由栈（与 WindowIntentShell 的守卫同一
    // 口径）：切页是无条件的 pushNamedAndRemoveUntil，点**已选中**的 tab 会
    // 把右侧页面销毁、再重建一份压在上面。目标已在最上面 = 这次点击无事可做。
    if (topRouteName() == target) {
      logPipeline('rail.tab', 'skipped — $target already on top');
      return;
    }
    navigatorKey.currentState?.pushNamedAndRemoveUntil(
      target,
      (route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: Colors.transparent,
      // The rail segment of a page popup's mask (half-screen preview): the
      // page dims its own area, this keeps the mask continuous across the
      // whole window. Zero-size while no popup is open.
      child: Stack(
        children: [
          _buildRailBody(context, ref),
          const ShellScrimLayer(),
        ],
      ),
    );
  }

  Widget _buildRailBody(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final light = theme.brightness == Brightness.light;
    return AnimatedBuilder(
      animation: routeListenable,
      builder: (context, _) {
        final selected = shellTabForRoute(topRouteName());
        return SafeArea(
          right: false,
          child: SizedBox(
            width: width,
            child: DecoratedBox(
              // kit `.side`: the sidebar tint + the 1px inset hairline on
              // the right edge.
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    light
                        ? QCopyGlassColors.sideTintTopLight
                        : QCopyGlassColors.sideTintTopDark,
                    light
                        ? QCopyGlassColors.sideTintBottomLight
                        : QCopyGlassColors.sideTintBottomDark,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    offset: const Offset(-1, 0),
                    spreadRadius: -1,
                    blurRadius: 0,
                    color: light
                        ? QCopyGlassColors.hair2Light
                        : QCopyGlassColors.hair2Dark,
                  ),
                ],
              ),
              child: Column(
                key: const Key('glass_sidebar'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildBrandRow(context, ref),
                  Padding(
                    padding: _collapsed
                        ? const EdgeInsets.fromLTRB(QCopySpacing.space2, QCopySpacing.space2, QCopySpacing.space2, QCopySpacing.space2)
                        : const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: _SearchTrigger(
                      collapsed: _collapsed,
                      onOpen: () => openSearchPanel(ref),
                    ),
                  ),
                  _NavItem(
                    tab: ShellTab.chat,
                    selected: selected == ShellTab.chat,
                    collapsed: _collapsed,
                    icon: Icons.chat_bubble_outline,
                    selectedIcon: Icons.chat_bubble,
                    onTap: () => _selectTab(ShellTab.chat),
                  ),
                  _NavItem(
                    tab: ShellTab.files,
                    selected: selected == ShellTab.files,
                    collapsed: _collapsed,
                    icon: Icons.folder_outlined,
                    selectedIcon: Icons.folder,
                    onTap: () => _selectTab(ShellTab.files),
                    trailing: selected == ShellTab.files
                        ? null
                        : _FileCountBadge(
                            category: FileCategoryNav.all,
                            collapsed: _collapsed,
                          ),
                  ),
                  // 2026-10: the file page's category column lives here as
                  // sub-items of the 文件 tab — expanded bands, files route
                  // only (the icon dock collapses them with the rest).
                  if (selected == ShellTab.files && !_collapsed)
                    const _FileCategoriesIndented(),
                  _NavItem(
                    tab: ShellTab.favorites,
                    selected: selected == ShellTab.favorites,
                    collapsed: _collapsed,
                    icon: Icons.star_border,
                    selectedIcon: Icons.star,
                    onTap: () => _selectTab(ShellTab.favorites),
                    trailing: selected == ShellTab.favorites
                        ? null
                        : _FileCountBadge(
                            category: FileCategoryNav.favorite,
                            collapsed: _collapsed,
                          ),
                  ),
                  _QueueNavItem(
                    selected: selected == ShellTab.queue,
                    collapsed: _collapsed,
                    onTap: () => _selectTab(ShellTab.queue),
                  ),
                  const Spacer(),
                  if (!_collapsed) ...[
                    const ShellPairingCard(),
                    const SizedBox(height: 8),
                  ],
                  _NavItem(
                    tab: ShellTab.settings,
                    selected: selected == ShellTab.settings,
                    collapsed: _collapsed,
                    icon: Icons.settings_outlined,
                    selectedIcon: Icons.settings,
                    onTap: () => _selectTab(ShellTab.settings),
                  ),
                  // Expanded: the full status line. Collapsed: the SAME
                  // information as a status glyph (tooltip + SmartDialog) —
                  // one status affordance per band.
                  if (!_collapsed)
                    const ShellSyncStatus()
                  else
                    const _CollapsedSyncStatusButton(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Brand row: logo mark + QCopy + the live connection dot + overflow
  /// button (kit `.brandrow`).
  Widget _buildBrandRow(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = ref.watch(liveConnectionStatusProvider).valueOrNull ??
        const ConnectionStatus.offline();
    final dotColor = QCopyTheme.statusColor(
      switch (status.state) {
        ConnectionState.online => ConnectionStatusColor.online,
        ConnectionState.reconnecting => ConnectionStatusColor.reconnecting,
        _ => ConnectionStatusColor.offline,
      },
      theme.brightness,
    );

    if (_collapsed) {
      // Collapsed: the logo mark stacked over the live connection dot (B3:
      // the rail brand row owns the dot on every band).
      return Padding(
        key: const Key('shell_brand_row'),
        padding: const EdgeInsets.fromLTRB(QCopySpacing.space2, QCopySpacing.space3, QCopySpacing.space2, QCopySpacing.space1),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QCopyBrandMark(
              size: 24,
              color: scheme.primary,
              knockout: Colors.white,
            ),
            const SizedBox(height: 4),
            Container(
              key: const Key('shell_status_dot'),
              width: 8,
              height: 8,
              decoration:
                  BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
          ],
        ),
      );
    }

    return Padding(
      key: const Key('shell_brand_row'),
      padding: const EdgeInsets.fromLTRB(10, 12, 6, 4),
      child: SizedBox(
        height: QCopyGlassDimens.sideBrandRowHeight,
        child: Row(
          children: [
            QCopyBrandMark(
              size: 24,
              color: scheme.primary,
              knockout: Colors.white,
            ),
            const SizedBox(width: 10),
            Text(
              'QCopy',
              style: theme.textTheme.titleMedium?.copyWith(fontSize: 15),
            ),
            const Spacer(),
            Container(
              key: const Key('shell_status_dot'),
              width: 8,
              height: 8,
              decoration:
                  BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            // kit  — spacing sits OUTSIDE
            // the keyed dot so the contract test measures a true 8×8 circle.
            const SizedBox(width: 2),
            _RailIconButton(
              key: const Key('shell_brand_more'),
              icon: Icons.more_horiz,
              tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            ),
          ],
        ),
      ),
    );
  }
}

/// One 30px ghost icon button (kit `.ibtn`).
class _RailIconButton extends StatelessWidget {
  const _RailIconButton({
    required this.icon,
    required this.tooltip,
    super.key,
  });

  final IconData icon;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final light = theme.brightness == Brightness.light;
    // No Tooltip here: the rail renders ABOVE the Navigator (no Overlay
    // ancestor — MaterialApp.builder), so debug builds would assert.
    return Semantics(
      button: true,
      label: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          hoverColor:
              light ? QCopyGlassColors.hoverLight : QCopyGlassColors.hoverDark,
          onTap: () {},
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(
              icon,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// One sidebar nav row (chat / files / favorites / queue / settings).
/// Fluent row with the translucent brand wash + the 3px leading selection
/// bar (kit `.sn.on`). Collapsed (icon dock): centered icon, bar kept.
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.tab,
    required this.selected,
    required this.collapsed,
    required this.icon,
    required this.selectedIcon,
    required this.onTap,
    this.trailing,
    this.badge,
  });

  final ShellTab tab;
  final bool selected;
  final bool collapsed;

  final IconData icon;
  final IconData selectedIcon;
  final VoidCallback onTap;

  /// Right-side trailing content (count badge) — expanded bands only.
  final Widget? trailing;

  /// The 传输队列 badge (from [_queueBadge]); positioned inside the row.
  final Widget? badge;

  String _label(AppLocalizations l10n) => switch (tab) {
        ShellTab.chat => l10n.shellTabChat,
        ShellTab.files => l10n.shellTabFiles,
        ShellTab.favorites => l10n.shellTabFavorites,
        ShellTab.queue => l10n.shellTabQueue,
        ShellTab.settings => l10n.shellTabSettings,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = _label(l10n);

    final content = collapsed
        ? Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                selected ? selectedIcon : icon,
                size: 18,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              if (badge != null)
                Positioned(top: 2, right: 6, child: badge!),
            ],
          )
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(
                  selected ? selectedIcon : icon,
                  size: 18,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13.5,
                      color: selected ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                ),
                if (badge != null) badge!,
                if (badge == null && trailing != null) trailing!,
              ],
            ),
          );

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: collapsed ? 8 : 8,
        vertical: 1,
      ),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: collapsed
            ? _navBody(context, scheme, content)
            : _navBody(context, scheme, content),
      ),
    );
  }

  Widget _navBody(
    BuildContext context,
    ColorScheme scheme,
    Widget content,
  ) {
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: Key('shell_nav_${tab.name}'),
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Stack(
          children: [
            SizedBox(
              height: QCopyGlassDimens.sideNavRowHeight,
              child: content,
            ),
            // 3px leading selection bar (kit `.sn.on::before`).
            if (selected)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 10),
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
    );
  }
}

/// The files/favorites sub-item block indented under the 文件 tab (kit
/// `.ssub`: padding-left 36).
class _FileCategoriesIndented extends StatelessWidget {
  const _FileCategoriesIndented();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 28, right: 8),
      child: const ShellFileCategories(),
    );
  }
}

/// A live count badge in the nav row (kit `.cnt`: mono 11 tertiary). Reads
/// the file list state so the counts track the current filter.
class _FileCountBadge extends ConsumerWidget {
  const _FileCountBadge({
    required this.category,
    required this.collapsed,
  });

  final FileCategoryNav category;
  final bool collapsed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (collapsed) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final state = ref.watch(fileListNotifierProvider).valueOrNull;
    final count = state?.countFor(category) ?? 0;
    return Text(
      '$count',
      style: theme.textTheme.labelSmall?.copyWith(
        fontSize: 11,
        fontFamily: QCopyTypography.monoFontFamily,
        fontWeight: FontWeight.w500,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// The 传输队列 rail item: the tri-state badge tracks the live queue
/// controller (pending > 0 → amber count; else confirmed > 0 → primary
/// 「N 传」; empty → none).
class _QueueNavItem extends ConsumerWidget {
  const _QueueNavItem({
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });

  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(transferQueueControllerProvider);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _NavItem(
        tab: ShellTab.queue,
        selected: selected,
        collapsed: collapsed,
        icon: Icons.upload_outlined,
        selectedIcon: Icons.upload,
        onTap: onTap,
        badge: _queueBadge(
          context,
          pending: controller.pendingCount,
          active: controller.activeCount,
          collapsed: collapsed,
        ),
      ),
    );
  }
}

/// The tri-state queue badge (AC-12), B-final `.bdg` colours: pending = an
/// amber wash with amber text; active = accent wash + primary text. On the
/// collapsed dock the pill shrinks to stay inside the 64px strip.
Widget? _queueBadge(
  BuildContext context, {
  required int pending,
  required int active,
  required bool collapsed,
}) {
  if (pending <= 0 && active <= 0) return null;
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isLight = theme.brightness == Brightness.light;
  final warn = qcopyToneColor(QCopyTone.warning, theme.brightness);

  final String text;
  final Color background;
  final Color foreground;
  if (pending > 0) {
    text = '$pending';
    if (collapsed) {
      background = warn;
      foreground = Colors.white;
    } else {
      background = warn.withValues(alpha: isLight ? 0.11 : 0.14);
      foreground = warn;
    }
  } else {
    text = AppLocalizations.of(context)!.queueBadgeActive(active);
    if (collapsed) {
      background = scheme.primary;
      foreground = scheme.onPrimary;
    } else {
      background = scheme.primary.withValues(alpha: isLight ? 0.12 : 0.16);
      foreground = scheme.primary;
    }
  }

  return Container(
    key: const Key('shell_queue_badge'),
    padding: EdgeInsets.symmetric(
      horizontal: collapsed ? 3 : 7,
      vertical: 1,
    ),
    constraints: BoxConstraints(
      minWidth: collapsed ? 14 : 18,
      minHeight: 15,
      // alignment:center under a bounded constraint would stretch the pill
      // to the full row height (2026-12-08 装机反馈) — cap the fill height.
      maxHeight: collapsed ? 15 : 18,
    ),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      maxLines: 1,
      style: theme.textTheme.labelSmall?.copyWith(
        color: foreground,
        fontSize: collapsed ? 9 : 11,
        height: 1.1,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// The sidebar's top search trigger (kit `.side-search`): a `.g2` inset
/// field with the search-shortcut badge; collapsed → the same entry as an
/// icon button. Opens the shared SmartDialog search panel either way.
class _SearchTrigger extends StatelessWidget {
  const _SearchTrigger({required this.onOpen, required this.collapsed});

  final Future<void> Function() onOpen;

  /// Icon-dock variant (true) vs. the full field (false).
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final light = theme.brightness == Brightness.light;

    final body = Semantics(
      button: true,
      label: l10n.assistantSearchTooltip,
      child: Material(
        key: const Key('shell_search_field'),
        color: light
            ? QCopyGlassColors.g2FillLight
            : QCopyGlassColors.g2FillDark,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onOpen,
          child: Container(
            height: QCopyGlassDimens.sideSearchHeight,
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 0 : 10,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: light
                    ? QCopyGlassColors.rimHighlightMidLight
                    : QCopyGlassColors.rimHighlightMidDark,
              ),
            ),
            child: collapsed
                ? Center(
                    child: Icon(
                      Icons.search,
                      size: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : Row(
                    children: [
                      Icon(Icons.search,
                          size: 15, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.shellSearchPlaceholder,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const QCopyKeyHint.search(),
                    ],
                  ),
          ),
        ),
      ),
    );

    return collapsed
        ? Tooltip(message: l10n.assistantSearchTooltip, child: body)
        : body;
  }
}

/// Collapsed-dock sync status: the same line one tap away as a status glyph
/// (tooltip + SmartDialog) — no second dot, no second status row.
class _CollapsedSyncStatusButton extends ConsumerWidget {
  const _CollapsedSyncStatusButton();

  void _showStatusLine(BuildContext context, String line) {
    unawaited(SmartDialog.show(
      builder: (dialogContext) => Material(
        color: Theme.of(dialogContext).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(QCopyRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space4,
            vertical: QCopySpacing.space3,
          ),
          child: Text(
            line,
            style: Theme.of(dialogContext).textTheme.labelMedium,
          ),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final status = ref.watch(liveConnectionStatusProvider).valueOrNull ??
        const ConnectionStatus.offline();
    final (online, offline) = ShellSyncStatus.countsFor(status.state);
    final color = QCopyTheme.statusColor(
      switch (status.state) {
        ConnectionState.online => ConnectionStatusColor.online,
        ConnectionState.reconnecting => ConnectionStatusColor.reconnecting,
        _ => ConnectionStatusColor.offline,
      },
      theme.brightness,
    );
    final icon = switch (status.state) {
      ConnectionState.online => Icons.cloud_done_outlined,
      ConnectionState.reconnecting => Icons.sync,
      _ => Icons.cloud_off_outlined,
    };
    final line = l10n.syncStatusLine(online, offline);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2, vertical: QCopySpacing.space1),
      child: Semantics(
        button: true,
        label: line,
        child: Tooltip(
          message: line,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              key: const Key('shell_sync_status_button'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => _showStatusLine(context, line),
              child: SizedBox(
                height: QCopyGlassDimens.sideNavRowHeight,
                child: Center(
                  child: Icon(icon, size: 16, color: color),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
