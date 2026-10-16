/// Settings page (route `/settings`, T-36 / UI design §6, style guide §11.2).
///
/// Ordered by what a user comes here to answer: *am I connected* (status
/// card), *to what* (hub address + probe), *is it my hub* (fingerprint +
/// re-pair), then preferences (notifications, theme, language, desktop
/// auto-start / tray) and finally build info. Every group applies instantly —
/// no save button: each mutation writes a provider the shell or the sync
/// layer already watches.
///
/// Two shells over one section set (style guide §11.2): desktop renders the
/// macOS workspace — a source-list sidebar plus one group per pane — inside
/// the macOS style family; mobile and narrow windows render the shipped
/// single scrolling list. The section widgets are shared by both shells, so a
/// group can never drift between them.
///
/// The page owns the re-pair policy shared by the fingerprint section and the
/// mismatch warning banner: a danger confirmation dialog, then
/// [SettingsNotifier.repairPairing] (clears local trust) and the platform
/// pairing entry route.
///
/// AC-T36-4: theme changes animate through a page-level [AnimatedTheme]
/// (200ms, ease-in-out; snaps to zero under reduce-motion).
library;

import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/about_section.dart';
import 'package:qcopy_app/features/settings/widgets/appearance_section.dart';
import 'package:qcopy_app/features/settings/widgets/autostart_section.dart';
import 'package:qcopy_app/features/settings/widgets/connection_status_card.dart';
import 'package:qcopy_app/features/settings/widgets/fingerprint_section.dart';
import 'package:qcopy_app/features/settings/widgets/fingerprint_warning_bar.dart';
import 'package:qcopy_app/features/settings/widgets/hub_section.dart';
import 'package:qcopy_app/features/settings/widgets/language_section.dart';
import 'package:qcopy_app/features/settings/widgets/minimize_to_tray_section.dart';
import 'package:qcopy_app/features/settings/widgets/notification_section.dart';
import 'package:qcopy_app/features/settings/widgets/settings_tiles.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// Theme transition duration — 200ms is pinned by AC-T36-4 (UI design §6).
const Duration kThemeTransitionDuration = Duration(milliseconds: 200);

/// Sidebar column width (macOS source list).
const double _kSidebarWidth = 216;

/// Settings page (route `/settings`), entered from the assistant gear icon.
class SettingsPage extends ConsumerWidget {
  /// Constructs the page.
  const SettingsPage({super.key});

  /// Danger confirm → clear trust → pairing entry (AC-T36-2).
  Future<void> _confirmAndRepair(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final danger = qcopyToneColor(QCopyTone.danger, theme.brightness);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: danger),
          title: Text(l10n.settingsRePairConfirmTitle),
          content: Text(l10n.settingsRePairConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.settingsCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: danger),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.settingsRePairConfirmButton),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) return;
    await ref.read(settingsNotifierProvider.notifier).repairPairing();
    if (!context.mounted) return;
    await Navigator.of(context).pushNamed(pairingEntryRoute());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final hasDesktopSections = Platform.isWindows || Platform.isMacOS;

    Future<void> repair() => _confirmAndRepair(context, ref);
    final sections = <_SettingsSection>[
      _SettingsSection(
        icon: Icons.monitor_heart_outlined,
        title: l10n.settingsStatusSection,
        build: () => SettingsGroup(
          icon: Icons.monitor_heart_outlined,
          title: l10n.settingsStatusSection,
          children: const [ConnectionStatusCard()],
        ),
      ),
      _SettingsSection(
        icon: Icons.dns,
        title: l10n.settingsHubSection,
        build: () => const HubSection(),
      ),
      _SettingsSection(
        icon: Icons.fingerprint,
        title: l10n.settingsFingerprintSection,
        build: () => FingerprintSection(onRepair: repair),
      ),
      _SettingsSection(
        icon: Icons.notifications_none,
        title: l10n.settingsNotificationsSection,
        build: () => const NotificationSection(),
      ),
      _SettingsSection(
        icon: Icons.palette_outlined,
        title: l10n.settingsAppearanceSection,
        build: () => const AppearanceSection(),
      ),
      _SettingsSection(
        icon: Icons.translate,
        title: l10n.settingsLanguageSection,
        build: () => const LanguageSection(),
      ),
      if (hasDesktopSections) ...[
        _SettingsSection(
          icon: Icons.rocket_launch_outlined,
          title: l10n.settingsStartupSection,
          build: () => const AutostartSection(),
        ),
        _SettingsSection(
          icon: Icons.vertical_align_bottom_outlined,
          title: l10n.settingsWindowSection,
          build: () => const MinimizeToTraySection(),
        ),
      ],
      _SettingsSection(
        icon: Icons.info_outline,
        title: l10n.settingsAboutSection,
        build: () => const AboutSection(),
      ),
    ];

    return AnimatedTheme(
      data: theme,
      duration: disableAnimations ? Duration.zero : kThemeTransitionDuration,
      curve: QCopyMotion.easeInOut,
      child: QCopyStyleScope.macos(
        child: Scaffold(
          appBar: AppBar(title: Text(l10n.settingsTitle)),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // AC-T36-5: mismatch warning leads the page (self-hiding).
                FingerprintWarningBar(onRepair: repair),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: QCopySettingsDimens.maxContentWidth,
                      ),
                      child: _SettingsBody(sections: sections),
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

/// One settings group: sidebar identity plus the widget that renders it.
class _SettingsSection {
  const _SettingsSection({
    required this.icon,
    required this.title,
    required this.build,
  });

  /// Sidebar glyph, mirrored from the group header inside the section.
  final IconData icon;

  /// Sidebar label, mirrored from the group header inside the section.
  final String title;

  /// Builds the group.
  final Widget Function() build;
}

/// Settings groups in one adaptive body (style guide §11.2).
///
/// The same list of section widgets renders in both arrangements:
/// * wide — a source-list rail beside the pane; the rail names the groups, so
///   the cards drop their own headers (System Settings never prints a title
///   twice) and tapping a row scrolls to that group;
/// * narrow — the rail collapses away and the very same cards regain their
///   headers, which is what a phone needs.
///
/// One tree, one set of section widgets, one scrolling list: the width decides
/// the arrangement, the platform never forks the screen.
class _SettingsBody extends StatefulWidget {
  const _SettingsBody({required this.sections});

  final List<_SettingsSection> sections;

  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<_SettingsBody> {
  final List<GlobalKey> _anchors = [];
  int _active = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    while (_anchors.length < widget.sections.length) {
      _anchors.add(GlobalKey());
    }
  }

  void _reveal(int index) {
    final context = _anchors[index].currentContext;
    setState(() => _active = index);
    if (context == null) return;
    Scrollable.ensureVisible(
      context,
      duration: QCopyMotion.normal,
      curve: QCopyMotion.easeOut,
      alignment: 0.08,
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = QCopyStyleProfile.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        return _build(style, constraints);
      },
    );
  }

  Widget _build(QCopyStyleProfile style, BoxConstraints constraints) {
    final pane = ListView.builder(
      padding: EdgeInsets.fromLTRB(
        style.gutter,
        QCopySpacing.space3,
        style.gutter,
        QCopySpacing.space8,
      ),
      itemCount: widget.sections.length,
      itemBuilder: (context, index) => Padding(
        key: _anchors[index],
        padding: EdgeInsets.only(
          bottom: index == widget.sections.length - 1 ? 0 : QCopySpacing.space5,
        ),
        child: widget.sections[index].build(),
      ),
    );

    // The rail is a plain column (never scrolled): a short window can't fit
    // every group name, and in that case the cards' own headers carry the
    // labels instead. Keeping the rail un-scrolled also leaves the pane as
    // the surface's only scroll view.
    final railContentHeight =
        widget.sections.length * (style.rowHeight + QCopySpacing.space1) +
            QCopySpacing.space4 +
            QCopySpacing.space2;
    final railFits = constraints.maxHeight >= railContentHeight;

    if (!style.showsRail || !railFits) {
      // No rail: the cards carry their own headers.
      return SettingsPaneChrome(
        showGroupHeaders: true,
        child: pane,
      );
    }

    return SettingsPaneChrome(
      showGroupHeaders: false,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _kSidebarWidth,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                QCopySpacing.space2,
                QCopySpacing.space4,
                QCopySpacing.space2,
                QCopySpacing.space2,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < widget.sections.length; i++)
                    _SidebarRow(
                      section: widget.sections[i],
                      selected: i == _active,
                      onTap: () => _reveal(i),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 1,
            height: double.infinity,
            child: ColoredBox(
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: QCopyAlpha.border),
            ),
          ),
          Expanded(child: pane),
        ],
      ),
    );
  }
}

/// One sidebar entry (macOS source-list row).
class _SidebarRow extends StatelessWidget {
  const _SidebarRow({
    required this.section,
    required this.selected,
    required this.onTap,
  });

  final _SettingsSection section;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = QCopyStyleProfile.of(context);
    final accent = theme.colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.only(bottom: QCopySpacing.space1),
      child: InkWell(
        key: ValueKey('settings-nav-${section.title}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(style.rowRadius),
        child: ColoredBox(
          color: selected
              ? accent.withValues(alpha: style.rowSelectedAlpha)
              : const Color(0x00000000),
          child: SizedBox(
            height: style.rowHeight,
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
              child: Row(
                children: [
                  Icon(
                    section.icon,
                    size: QCopyIconSize.sm,
                    color:
                        selected ? accent : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: QCopySpacing.space2),
                  Expanded(
                    child: Text(
                      section.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: selected ? accent : theme.colorScheme.onSurface,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
