/// The mobile bottom tab shell (liquid glass T-3): an IndexedStack of the four
/// top-level destinations with a floating glass tab bar underneath. The
/// IndexedStack keeps every tab's state alive across switches (AC-T3-2, the
/// in-session half); the selected tab persists across restarts through
/// [mobileTabProvider] (the store-backed half).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/shell/mobile_tab.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/assistant/assistant_page.dart';
import 'package:qcopy_app/features/files/file_list_page.dart';
import 'package:qcopy_app/features/files/file_view_options.dart';
import 'package:qcopy_app/features/queue/queue_page.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_droplet.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_surfaces.dart';

/// The four-tab mobile shell.
class MobileTabShell extends ConsumerWidget {
  /// Creates the shell: [child] is the hosted content (the Navigator in the
  /// real app); [pages] is the injectable IndexedStack form used by tests
  /// when no Navigator is present. [barVisible] hides the glass bar on focus
  /// surfaces (pairing / onboarding / revoked / viewer / ⌘K strip) — the
  /// scaffold derives it from the top route.
  const MobileTabShell({
    super.key,
    this.child,
    this.pages,
    this.barVisible = true,
  });

  final Widget? child;

  final List<Widget>? pages;

  /// Whether the bottom glass tab bar renders.
  final bool barVisible;

  List<Widget> _pages() {
    return pages ??
        const [
          AssistantPage(),
          FileListPage(),
          FileListPage(category: FileCategoryNav.favorite),
          QueuePage(),
        ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab =
        ref.watch(mobileTabProvider).valueOrNull ?? MobileTab.chat;
    return Column(
      children: [
        Expanded(
          child: child ?? IndexedStack(index: tab.index, children: _pages()),
        ),
        if (barVisible) const MobileTabBar(),
      ],
    );
  }
}

/// The floating glass tab bar: droplet selection over four destinations.
class MobileTabBar extends ConsumerWidget {
  /// Creates the tab bar.
  const MobileTabBar({super.key});

  static const double _barHeight = 58;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final tab =
        ref.watch(mobileTabProvider).valueOrNull ?? MobileTab.chat;

    final entries = <(MobileTab, IconData, String)>[
      (MobileTab.chat, Icons.chat_bubble_outline, l10n.shellTabChat),
      (MobileTab.files, Icons.folder_outlined, l10n.shellTabFiles),
      (MobileTab.favorites, Icons.star_border, l10n.shellTabFavorites),
      (MobileTab.queue, Icons.upload_outlined, l10n.shellTabQueue),
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(left: 12, right: 12, bottom: 12),
        child: GlassBar(
          brightness: brightness,
          child: SizedBox(
            height: _barHeight,
            child: LayoutBuilder(builder: (context, constraints) {
              final slot = constraints.maxWidth / entries.length;
              return Stack(
                children: [
                  GlassDroplet(
                    target: Rect.fromLTWH(
                      slot * tab.index,
                      0,
                      slot,
                      _barHeight,
                    ),
                    brightness: brightness,
                    radius: 25,
                  ),
                  Positioned.fill(
                    child: Row(
                      children: [
                        for (final (value, icon, label) in entries)
                          Expanded(
                            child: _TabButton(
                              icon: icon,
                              label: label,
                              selected: tab == value,
                              scheme: scheme,
                              onTap: () => ref
                                  .read(mobileTabProvider.notifier)
                                  .select(value),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.scheme,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color =
        selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    // The shell renders ABOVE the Navigator (MaterialApp.builder) — there is
    // no Material ancestor there, so the tap target carries its own (same
    // pattern as the rail's sync-status button).
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: QCopyTypography.caption,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
