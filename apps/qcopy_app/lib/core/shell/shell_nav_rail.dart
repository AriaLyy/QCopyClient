/// The persistent left navigation rail (scheme E 五件套, 2026-10).
///
/// Top-to-bottom: brand row (logo + QCopy + connection dot) → top search
/// field (opens the same SmartDialog search panel as the assistant AppBar,
/// with a configurable search-shortcut badge (default `Ctrl K`) → chat /
/// files / 已收藏 tabs (with the 3px leading selection bar; the files tab
/// carries the four file-category sub-items on the files route, expanded
/// bands) → the pairing card → pinned-bottom settings tab + sync status line.///
/// Tab switching is a ROUTE operation: `pushNamedAndRemoveUntil(target,
/// (r) => r.isFirst)` — pop back to the startup gate, then push the
/// destination (flat route stack, arch §2). The selected tab is derived from
/// the live route stack via [ShellRouteTracker]'s `topRouteName` — no shadow
/// state, so pairing / revoked / history surfaces automatically clear the
/// selection. Tapping the tab that is ALREADY on top is a no-op (the same
/// live-stack guard the window-intent layer applies): re-pushing the open
/// destination tore the page down and rebuilt it (2026-12 「重复点击已选中的
/// item，右侧页面会重复进入、加载」).
///
/// [QCopyShellMode.iconRail] collapses the rail to a 72px icon strip: brand
/// text, the search placeholder, the pairing card and the sync status line
/// hide; the icons center and the 3px selection bar stays.
///
/// The collapsed strip still carries ONE entry per capability, so no rail band
/// loses anything the AppBar removal (B4) made the rail responsible for:
/// a search icon button (the same [openSearchPanel] panel as the expanded
/// field), the 8px connection dot under the brand logo (B3: the rail brand row
/// owns the dot on every rail band), and a bottom status-glyph button whose
/// tooltip / SmartDialog carries the same sync-status line the expanded rail
/// prints (`同步已开启 · N 在线 M 离线`). One dot, one status entry — the
/// collapsed band never renders a second status dot.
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
import 'package:qcopy_app/features/queue/queue_providers.dart'
    show transferQueueControllerProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_brand_mark.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_tile_parts.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// The shell's left navigation rail.
class ShellNavRail extends ConsumerWidget {
  /// Constructs the rail.
  const ShellNavRail({
    required this.mode,
    required this.routeListenable,
    required this.topRouteName,
    required this.navigatorKey,
    required this.width,
    super.key,
  });

  /// Resolved shell mode (drives the icon-rail collapse).
  final QCopyShellMode mode;

  /// The route-stack observer — rebuilt when any route changes.
  final Listenable routeListenable;

  /// Reads the topmost route name (no shadow state).
  final String? Function() topRouteName;

  /// Root navigator the tab switches drive.
  final GlobalKey<NavigatorState> navigatorKey;

  /// Rendered rail width (236 / 212 / 72).
  final double width;

  bool get _collapsed =>
      mode == QCopyShellMode.iconRail || mode == QCopyShellMode.narrowDock;

  void _selectTab(ShellTab tab) {
    final target = routeForShellTab(tab);
    // 「已经在最上面」必须问真实路由栈（与 WindowIntentShell 的守卫同一
    // 口径）：切页是无条件的 pushNamedAndRemoveUntil，点**已选中**的 tab 会
    // 把右侧页面销毁、再重建一份压在上面（用户 2026-12「重复点击已选中的
    // item，右侧页面会重复进入、加载」）。目标已在最上面 = 这次点击无事可做。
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.surface,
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
    return AnimatedBuilder(
        animation: routeListenable,
        builder: (context, _) {
          final selected = shellTabForRoute(topRouteName());
          return SafeArea(
            right: false,
            child: SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildBrandRow(context, ref),
                  // P1-3 / B4: the search entry is NOT collapsed away — the
                  // AppBar that used to host it is gone on every rail band,
                  // so the icon rail degrades the field to a search icon
                  // button opening the very same SmartDialog panel. Only its
                  // chrome changes; key / tooltip / Semantics do not.
                  Padding(
                    padding: _collapsed
                        ? const EdgeInsets.fromLTRB(
                            QCopySpacing.space2,
                            QCopySpacing.space2,
                            QCopySpacing.space2,
                            QCopySpacing.space2,
                          )
                        : const EdgeInsets.fromLTRB(
                            QCopySpacing.space3,
                            QCopySpacing.space2,
                            QCopySpacing.space3,
                            QCopySpacing.space2,
                          ),
                    child: _SearchTrigger(
                      collapsed: _collapsed,
                      onOpen: () => openSearchPanel(ref),
                    ),
                  ),
                  if (!_collapsed) const SizedBox(height: QCopySpacing.space2),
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
                  ),
                  // 2026-10: the file page's category column lives here as
                  // sub-items of the 文件 tab — expanded bands, files route
                  // only (the icon rail collapses them with the rest).
                  if (selected == ShellTab.files && !_collapsed)
                    const ShellFileCategories(),
                  // 2026-12 用户指令「将已收藏提到和文件同级别的菜单位置」:
                  // 已收藏 used to be the last sub-item of 文件 — and the
                  // whole sub-tree collapses away on the icon rail, so the
                  // entry vanished with it. It is a destination of its own
                  // now (the list page, slice fixed to 已收藏) and therefore
                  // rides every band.
                  _NavItem(
                    tab: ShellTab.favorites,
                    selected: selected == ShellTab.favorites,
                    collapsed: _collapsed,
                    icon: Icons.star_border,
                    selectedIcon: Icons.star,
                    onTap: () => _selectTab(ShellTab.favorites),
                  ),
                  // 2026-12 同步大小限制: 传输队列 tab — oversized captures
                  // wait for a decision here. The badge is tri-state
                  // (AC-12): pending>0 → amber count pill; else confirmed>0
                  // → primary 「N 传」 pill; empty → no badge. The counts
                  // come from the live controller so the badge updates
                  // without any route event.
                  _QueueNavItem(
                    selected: selected == ShellTab.queue,
                    collapsed: _collapsed,
                    onTap: () => _selectTab(ShellTab.queue),
                  ),
                  const Spacer(),
                  if (!_collapsed) ...[
                    const ShellPairingCard(),
                    const SizedBox(height: QCopySpacing.space2),
                  ],
                  _NavItem(
                    tab: ShellTab.settings,
                    selected: selected == ShellTab.settings,
                    collapsed: _collapsed,
                    icon: Icons.settings_outlined,
                    selectedIcon: Icons.settings,
                    onTap: () => _selectTab(ShellTab.settings),
                  ),
                  // Expanded: the full status line sits under a divider.
                  // Collapsed: the SAME information stays one tap away as a
                  // status glyph (tooltip + SmartDialog) — no second dot and
                  // no second status row, so the rail keeps exactly one
                  // status affordance per band.
                  if (!_collapsed) ...[
                    const Divider(height: 1, thickness: 1),
                    const ShellSyncStatus(),
                  ] else
                    const _CollapsedSyncStatusButton(),
                ],
              ),
            ),
          );
        },
    );
  }

  /// Brand row: logo mark + QCopy + the live connection dot (五件套①).
  ///
  /// The collapsed icon rail keeps the same information as a vertical
  /// composition — mark over dot — because 72px cannot hold the wordmark row.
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

    return Padding(
      key: const Key('shell_brand_row'),
      padding: EdgeInsets.symmetric(
        horizontal: _collapsed ? QCopySpacing.space2 : QCopySpacing.space4,
        vertical: QCopySpacing.space3,
      ),
      child: _collapsed
          // Collapsed: the logo mark stacked over the live connection dot.
          // B3's "the rail brand row owns the dot" must hold on the icon
          // rail too — that band has no AppBar dot (AssistantPage renders
          // none once a rail is mounted), so dropping the dot here left the
          // 480–640 window with no connection state at all.
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(QCopyRadius.sm),
                  ),
                  child: QCopyBrandMark(
                    color: scheme.onPrimary,
                    knockout: scheme.primary,
                  ),
                ),
                const SizedBox(height: QCopySpacing.space1),
                Container(
                  key: const Key('shell_status_dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                      color: dotColor, shape: BoxShape.circle),
                ),
              ],
            )
          : Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(QCopyRadius.sm),
                  ),
                  child: QCopyBrandMark(
                    color: scheme.onPrimary,
                    knockout: scheme.primary,
                  ),
                ),
                const SizedBox(width: QCopySpacing.space2),
                Expanded(
                  child: Text(
                    'QCopy',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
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
}

/// One rail nav item (chat / files / settings): fluent row with the 3px
/// leading selection bar and accent-soft selection wash. Collapsed (icon
/// rail): centered icon, selection bar kept.
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.tab,
    required this.selected,
    required this.collapsed,
    required this.icon,
    required this.selectedIcon,
    required this.onTap,
    this.badge,
  });

  final ShellTab tab;
  final bool selected;
  final bool collapsed;

  final IconData icon;
  final IconData selectedIcon;
  final VoidCallback onTap;

  /// Optional tri-state badge (传输队列 only): null = no badge.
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
                size: QCopyIconSize.md,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              // The badge overlays the icon's top-right on the collapsed
              // strip (AC-12 图标态).
              if (badge != null)
                Positioned(top: 4, right: 8, child: badge!),
            ],
          )
        : Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space3,
            ),
            child: Row(
              children: [
                Icon(
                  selected ? selectedIcon : icon,
                  size: QCopyIconSize.sm,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: QCopySpacing.space3),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: selected ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                ),
                if (badge != null) badge!,
              ],
            ),
          );

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: collapsed ? QCopySpacing.space2 : QCopySpacing.space2,
        vertical: 2,
      ),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        // No Tooltip: the collapsed rail renders ABOVE the Navigator
        // (MaterialApp.builder) where there is no Overlay ancestor — the
        // Semantics label carries the affordance instead.
        child: _navBody(context, scheme, theme, content),
      ),
    );
  }

  Widget _navBody(
    BuildContext context,
    ColorScheme scheme,
    ThemeData theme,
    Widget content,
  ) {
    return Material(
      color: selected
          ? (theme.brightness == Brightness.light
              ? QCopyColors.accentSoftLight
              : QCopyColors.accentSoftDark)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(QCopyRadius.sm),
      child: InkWell(
        key: Key('shell_nav_${tab.name}'),
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
        onTap: onTap,
        child: Stack(
          children: [
            SizedBox(
              height: QCopyShellDimens.railNavItemHeight,
              child: content,
            ),
            // 3px leading selection bar (fluent family).
            if (selected)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Container(
                  width: 3,
                  height: QCopyShellDimens.railNavItemHeight,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The 传输队列 rail item: a standard fluent [_NavItem] whose badge tracks
/// the live queue controller (pending > 0 → amber count; else confirmed > 0
/// → primary 「N 传」; empty → none). Only this item's badge subtree
/// rebuilds on controller notifications — the rail itself stays static.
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

/// The tri-state queue badge (AC-12), 方案 A mockup colours: pending = a
/// soft amber WASH with amber text and an amber hairline (NOT a solid fill
/// — 2026-12-08 用户反馈「红色背景不对」, mockup `.navBadge.warn` is
/// warnBg wash + warn text); active = accentWash + primary text
/// (`.navBadge.active`). On the collapsed strip the pill shrinks to stay
/// inside the 72px overlay.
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
  final Color border;
  if (pending > 0) {
    text = '$pending';
    if (collapsed) {
      // mockup `.miniDot`: solid amber dot, white numeral.
      background = warn;
      foreground = Colors.white;
      border = warn;
    } else {
      // mockup `.navBadge.warn`: amber wash + amber text + amber hairline.
      background = warn.withValues(alpha: isLight ? 0.11 : 0.14);
      foreground = warn;
      border = warn.withValues(alpha: isLight ? 0.28 : 0.32);
    }
  } else {
    text = AppLocalizations.of(context)!.queueBadgeActive(active);
    if (collapsed) {
      background = scheme.primary;
      foreground = scheme.onPrimary;
      border = scheme.primary;
    } else {
      background = isLight
          ? QCopyColors.accentSoftLight
          : QCopyColors.accentSoftDark;
      foreground = scheme.primary;
      border = Colors.transparent;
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
      // 2026-12-08 装机反馈「提示数字大小异常」：alignment:center 的
      // Container 落在有界约束里会撑满父约束——expanded 轨道里行高 36，
      // 胶囊被撑成整行高的竖条（门控测试 shell_nav_rail_test.dart
      // 「badge is a compact pill」）。maxHeight 把填充封顶在胶囊本高，
      // 文字居中不丢，高度不再跟随行高。
      maxHeight: collapsed ? 15 : 18,
    ),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: border, width: collapsed ? 0 : 1),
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

/// The rail's top search trigger, one widget for both rail widths:
///
///  * expanded — a rectangular fluent field (34px) with a search-shortcut
///    badge (`Ctrl F` / `⌘F`);
///  * collapsed — the same control degraded to a search icon button, because
///    a 72px strip has no room for the placeholder / badge but must not lose
///    the entry (B4 removed the AppBar that hosted it on every rail band).
///
/// Either way the tap opens the shared search panel and the widget keeps the
/// [`Key('shell_search_field')`] contract key plus its tooltip / Semantics.
class _SearchTrigger extends StatelessWidget {
  const _SearchTrigger({required this.onOpen, required this.collapsed});

  final Future<void> Function() onOpen;

  /// Icon-rail variant (true) vs. the full field (false).
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final body = Semantics(
      button: true,
      label: l10n.assistantSearchTooltip,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
        child: InkWell(
          key: const Key('shell_search_field'),
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          onTap: onOpen,
          child: Container(
            height: QCopyShellDimens.railSearchHeight,
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space2,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(QCopyRadius.sm),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: collapsed
                ? Center(
                    child: Icon(
                      Icons.search,
                      size: QCopyIconSize.sm,
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : Row(
                    children: [
                      Icon(Icons.search,
                          size: QCopyIconSize.sm,
                          color: scheme.onSurfaceVariant),
                      const SizedBox(width: QCopySpacing.space2),
                      Expanded(
                        child: Text(
                          l10n.shellSearchPlaceholder,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      QCopyKeyHint.search(),
                    ],
                  ),
          ),
        ),
      ),
    );

    // Collapsed: no Tooltip either (no Overlay ancestor above the
    // Navigator); the affordance is the icon itself.
    return body;
  }
}

/// Collapsed-rail sync status: the lowest-cost way to keep the expanded
/// [ShellSyncStatus] line reachable in a 72px strip.
///
/// A status GLYPH (not a second dot — the brand row already owns the only
/// dot on this band) whose tooltip and tap-to-open SmartDialog both carry the
/// exact same `syncStatusLine` text the expanded rail prints. Same provider,
/// same colour mapping, same copy: the two layouts cannot drift.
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
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space2,
        vertical: QCopySpacing.space2,
      ),
      child: Semantics(
        button: true,
        label: line,
        // No Tooltip: no Overlay ancestor above the Navigator (the Semantics
        // label + the status line popover carry the affordance).
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          child: InkWell(
            key: const Key('shell_sync_status_button'),
            borderRadius: BorderRadius.circular(QCopyRadius.sm),
            onTap: () => _showStatusLine(context, line),
            child: SizedBox(
              height: QCopyShellDimens.railNavItemHeight,
              child: Center(
                child: Icon(icon, size: QCopyIconSize.md, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

