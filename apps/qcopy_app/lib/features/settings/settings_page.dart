/// Settings page (route `/settings`, redesigned 2026-12, 方案 B).
///
/// Structure: the fingerprint-mismatch warning leads the page (AC-T36-5,
/// self-hiding), then the anchor area — a pane title row on shell bands (the
/// AppBar is gone there; the phone keeps its AppBar and gets the chip row
/// right under it) — then one scrolling list of merged sections:
///
///   连接 (status + hub + trust) · 偏好 (notifications·theme·language)
///   · [Android widget section] · 桌面 (desktop hosts only) · 关于
///
/// The anchor bar taps scroll the tapped section head to the top
/// (reduce-motion → instant jump) and a throttled scroll spy keeps the
/// selected chip in sync with the list position (PRD AS-4; degrading to
/// click-only selection is acceptable).
///
/// One widget tree for every band: differences come from the resolved shell
/// mode (band signal) and capability forks (desktop section, Android widget
/// section) — no `Platform.isX` layout forks (style guide §11.1; the
/// `defaultTargetPlatform` capability checks are stubbable in tests).
///
/// The section children keep the pre-redesign group widgets for now: T-3/T-4
/// flatten them into rows inside the merged section cards.
///
/// AC-T36-4: theme changes animate through a page-level [AnimatedTheme]
/// (200ms, ease-in-out; snaps to zero under reduce-motion).
library;

import 'dart:async' show Timer, unawaited;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/features/settings/settings_providers.dart';
import 'package:qcopy_app/features/settings/widgets/about_section.dart';
import 'package:qcopy_app/features/settings/widgets/desktop_section.dart';
import 'package:qcopy_app/features/settings/widgets/preferences_section.dart';
import 'package:qcopy_app/features/settings/widgets/connection_section.dart';
import 'package:qcopy_app/features/settings/widgets/fingerprint_warning_bar.dart';
import 'package:qcopy_app/features/settings/widgets/settings_anchor_bar.dart';
import 'package:qcopy_app/features/settings/widgets/settings_section.dart';
import 'package:qcopy_app/features/settings/widgets/widget_section.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show liveConnectionStatusProvider;
import 'package:qcopy_sync/qcopy_sync.dart';

/// Theme transition duration — 200ms is pinned by AC-T36-4 (UI design §6).
const Duration kThemeTransitionDuration = Duration(milliseconds: 200);

/// Settings page (route `/settings`).
class SettingsPage extends ConsumerStatefulWidget {
  /// Constructs the page.
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  /// Spy throttle — one viewport pass per 100ms at most (arch §3.2).
  static const Duration _spyThrottle = Duration(milliseconds: 100);

  final GlobalKey _listViewKey = GlobalKey();
  // Stable keys: the spy's ValueListenableBuilder rebuilds the list on every
  // selection change — fresh GlobalKeys there would tear down and rebuild
  // every section element mid-gesture, breaking drags and anchor jumps.
  // The spec has at most 4 sections (连接/偏好/桌面/关于).
  final List<GlobalKey> _sectionKeys = List.generate(4, (_) => GlobalKey());
  final ValueNotifier<int> _currentIndex = ValueNotifier<int>(0);
  DateTime _lastSpyAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// The deferred spy pass of a throttled scroll — so the RESTING position
  /// is never lost when the last scroll event lands inside the window.
  Timer? _spyPass;

  /// Set right before an anchor jump starts scrolling: the ScrollStart it
  /// dispatches is the jump's own, not the user's.
  bool _jumpInFlight = false;

  /// An anchor jump landed: a tapped anchor IS the current section, so the
  /// spy keeps its hands off until the user scrolls again.
  bool _spyHeld = false;

  ScrollController? _scrollController;
  int _sectionCount = 0;

  @override
  void dispose() {
    _spyPass?.cancel();
    _scrollController?.dispose();
    _currentIndex.dispose();
    super.dispose();
  }

  ScrollController _ensureController() {
    final existing = _scrollController;
    if (existing != null) return existing;
    final controller = ScrollController();
    controller.addListener(_scheduleSpy);
    _scrollController = controller;
    return controller;
  }

  /// Scroll notifications arriving from the list.
  ///
  ///   * START — the anchor jump's own start arms the hold; any later one
  ///     (drag, fling, wheel) is the user's and releases it.
  ///   * END — the list came to rest: that position is the truth, so the spy
  ///     settles right away instead of waiting out the throttle window.
  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      if (_jumpInFlight) {
        _jumpInFlight = false;
        _spyHeld = true;
        _spyPass?.cancel();
        _spyPass = null;
      } else {
        _spyHeld = false;
      }
    } else if (notification is ScrollEndNotification && !_spyHeld) {
      _spyPass?.cancel();
      _spyPass = null;
      _runSpy();
    }
    return false;
  }

  /// One spy pass at most per [_spyThrottle]; a pass asked for inside the
  /// window runs when the window ends (a plain throttle would drop the
  /// scroll's final position on the floor).
  void _scheduleSpy() {
    if (_spyHeld || !mounted) return;
    final remaining = _spyThrottle - DateTime.now().difference(_lastSpyAt);
    if (remaining > Duration.zero) {
      _spyPass ??= Timer(remaining, () {
        _spyPass = null;
        _runSpy();
      });
      return;
    }
    _runSpy();
  }

  /// Scroll spy: the deepest section whose head has crossed 25% of the
  /// viewport becomes the selected chip. Lazy-built sections (below the
  /// fold) have no context yet and are simply not considered — the first
  /// built section past the threshold stops the walk.
  void _runSpy() {
    _lastSpyAt = DateTime.now();
    if (!mounted) return;

    final listViewContext = _listViewKey.currentContext;
    if (listViewContext == null) return;
    final listViewBox = listViewContext.findRenderObject() as RenderBox?;
    if (listViewBox == null || !listViewBox.attached) return;
    final viewportTop = listViewBox.localToGlobal(Offset.zero).dy;
    final threshold = viewportTop + listViewBox.size.height * 0.25;

    var current = 0;
    for (var i = 0; i < _sectionCount; i++) {
      final context = _sectionKeys[i].currentContext;
      if (context == null) continue;
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      if (box.localToGlobal(Offset.zero).dy <= threshold) {
        current = i;
      } else {
        break;
      }
    }
    if (_currentIndex.value != current) {
      _currentIndex.value = current;
    }
  }

  /// Scrolls the tapped section head to the top; reduce-motion jumps
  /// instantly (UI doc §8).
  void _scrollToSection(int index) {
    if (index < 0 || index >= _sectionKeys.length) return;
    final context = _sectionKeys[index].currentContext;
    if (context == null) return;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = disableAnimations ? Duration.zero : QCopyMotion.normal;

    // FR-3 phone shell: the anchors strip floats OVER the list, so a section
    // head must land below it, not at the viewport edge (kit `.sg{scroll-
    // margin-top:124px}`).
    final mobile = QCopyShellScope.modeOf(context) == QCopyShellMode.mobile;
    // The tapped anchor IS the current section from now on; the spy is held
    // until the user scrolls again (see [_onScrollNotification]) — otherwise
    // its passes during the jump would vote for whatever passes the threshold
    // line on the way.
    _currentIndex.value = index;
    _jumpInFlight = true;
    final Future<void> jump;
    if (mobile) {
      final box = context.findRenderObject() as RenderBox?;
      final viewport = box == null ? null : RenderAbstractViewport.maybeOf(box);
      if (viewport == null) {
        _jumpInFlight = false;
        return;
      }
      final target = (viewport.getOffsetToReveal(box!, 0.0).offset -
              QCopyGlassDimens.mobileSettingsTop)
          .clamp(0.0, double.infinity);
      jump = _ensureController()
          .animateTo(target, duration: duration, curve: QCopyMotion.easeOut);
    } else {
      jump = Scrollable.ensureVisible(
        context,
        duration: duration,
        curve: QCopyMotion.easeOut,
        alignment: 0,
      );
    }
    // A jump that has nowhere to go (already there) never dispatches a
    // scroll start: clear the flag when it completes, or the user's next
    // scroll would be mistaken for the jump's own and silenced.
    unawaited(jump.whenComplete(() => _jumpInFlight = false));
  }

  /// Danger confirm → clear trust → /pairing (AC-T36-2) — the re-pair policy
  /// shared by the fingerprint section and the warning banner.
  Future<void> _confirmAndRepair(BuildContext context) async {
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
    await Navigator.of(context).pushNamed(Routes.pairingGuide);
  }

  Color _anchorStatusColor(Brightness brightness) {
    // valueOrNull, not .value: while the session-config seam is not loaded
    // the derived provider degrades by convention — the dot renders offline
    // instead of throwing (same progressive degradation as the status strip).
    final status = ref.watch(liveConnectionStatusProvider).valueOrNull ??
        const ConnectionStatus.offline();
    final color = switch (status.state) {
      ConnectionState.online => ConnectionStatusColor.online,
      ConnectionState.reconnecting => ConnectionStatusColor.reconnecting,
      _ => ConnectionStatusColor.offline,
    };
    return QCopyTheme.statusColor(color, brightness);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final brightness = theme.brightness;

    // Capability forks (style guide §11.1) — stubbable in tests via
    // debugDefaultTargetPlatformOverride, identical semantics to the former
    // dart:io checks on the supported targets.
    final isMobileHost = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    final isDesktopHost = defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux;
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;

    final shellMode = QCopyShellScope.modeOf(context);
    final hasAppBar = shellMode == QCopyShellMode.none;
    // The iconRail band (480–639 window) collapses the chips to icons; the
    // shell mode is the width-band signal (arch §3.2).
    final iconOnlyChips = shellMode == QCopyShellMode.iconRail;

    final sections = <_SectionSpec>[
      // ConnectionSection IS the merged section (own SettingsSection) — the
      // page must not wrap it again or the header would render twice.
      _SectionSpec(
        label: l10n.settingsSectionConnection,
        icon: Icons.sync_outlined,
        statusColor: _anchorStatusColor(brightness),
        content: ConnectionSection(
          onRepair: () => _confirmAndRepair(context),
          // Unpaired start-pairing entry: a DIRECT push — nothing to
          // clear, so the danger dialog that guards the re-pair rows must
          // not gate it (2026-11-28).
          onStartPairing: () =>
              Navigator.of(context).pushNamed(Routes.pairingGuide),
        ),
      ),
      _SectionSpec(
        label: l10n.settingsSectionPreferences,
        icon: Icons.tune_outlined,
        content: PreferencesSection(showNotifications: isMobileHost),
      ),
      if (isDesktopHost)
        _SectionSpec(
          label: l10n.settingsSectionDesktop,
          icon: Icons.desktop_windows_outlined,
          content: const DesktopSection(),
        ),
      _SectionSpec(
        label: l10n.settingsSectionAbout,
        icon: Icons.info_outline,
        content: SettingsSection(
          icon: Icons.info_outline,
          title: l10n.settingsSectionAbout,
          children: const [AboutSection()],
        ),
      ),
    ];

    // The spy and the anchor taps address sections by index; the keys are
    // created once (stable across rebuilds) and sliced to the live count.
    _sectionCount = sections.length;

    final mobile = shellMode == QCopyShellMode.mobile;
    final anchorSections = [
      for (final section in sections)
        SettingsAnchorSection(
          label: section.label,
          icon: section.icon,
          statusColor: section.statusColor,
        ),
    ];

    // The scrolling section list (every band shares it). The listener tells
    // the anchor jump's own start from the user's and settles the spy when
    // the list rests (see [_onScrollNotification]).
    final list = NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotification,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: QCopySettingsDimens.maxContentWidth,
          ),
          child: ValueListenableBuilder<int>(
            valueListenable: _currentIndex,
            builder: (context, current, _) {
              // Settings is a small fixed list: a plain scroll view builds
              // every section eagerly (the scroll spy walks all heads and
              // anchor jumps never stall on lazily-built children).
              return SingleChildScrollView(
                key: _listViewKey,
                controller: _ensureController(),
                // FR-3 phone shell: kit `.frame.mobile .spg{padding:124px 14px
                // 96px}` — 124 clears the top chrome AND the floating anchors
                // strip; the page scrolls full-bleed under both.
                padding: mobile
                    ? const EdgeInsets.fromLTRB(
                        QCopyGlassDimens.mobileSettingsSide,
                        QCopyGlassDimens.mobileSettingsTop,
                        QCopyGlassDimens.mobileSettingsSide,
                        QCopyGlassDimens.mobileContentBottom,
                      )
                    : const EdgeInsets.fromLTRB(
                        QCopySpacing.space4,
                        QCopySpacing.space3,
                        QCopySpacing.space4,
                        QCopySpacing.space8,
                      ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // AC-T36-5: mismatch warning leads the page (self-hiding).
                    // On the phone shell it leads the SCROLLING content.
                    if (mobile)
                      FingerprintWarningBar(
                        onRepair: () => _confirmAndRepair(context),
                      ),
                    for (var i = 0; i < sections.length; i++) ...[
                      KeyedSubtree(
                        key: _sectionKeys[i],
                        child: sections[i].content,
                      ),
                      if (i == 1 && isAndroid) ...[
                        SizedBox(
                          height: QCopySettingsDimens.sectionHeaderGap,
                        ),
                        const WidgetSection(),
                        SizedBox(
                          height: QCopySettingsDimens.sectionHeaderGap,
                        ),
                      ],
                      SizedBox(
                        height: QCopySettingsDimens.sectionHeaderGap,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );

    return AnimatedTheme(
      data: theme,
      duration: disableAnimations ? Duration.zero : kThemeTransitionDuration,
      curve: QCopyMotion.easeInOut,
      // Config/guide family surface (style guide §11.1): the page reads as the
      // macOS grouped list, so shared widgets under it take the macos shape.
      child: QCopyStyleScope.macos(
        child: Scaffold(
          // 需求 8: 桌面/平板端由左 rail 承载导航，页内不需要标题栏与返回；
          // 手机（无 rail 的 shell mode）保持 AppBar（AC5 零回归）。
          // FR-3 mobile shell: the capsule carries the title and the tab bar
          // stays reachable (kit t-C shot) — no AppBar either.
          appBar: hasAppBar ? AppBar(title: Text(l10n.settingsTitle)) : null,
          // 液态玻璃 B (desktop shell bands): transparent so the aurora +
          // full-bleed glass sheet show through; the phone keeps its surface.
          backgroundColor: hasAppBar ? null : Colors.transparent,
          body: mobile
              ? Stack(
                  children: [
                    Positioned.fill(child: list),
                    // Kit `.manchors`: the glass anchors strip floats over
                    // the page (left / right 14, top 64, 50 tall). It
                    // LISTENS to the current section — the page itself
                    // does not rebuild when the scroll spy votes.
                    Positioned(
                      left: QCopyGlassDimens.mobileAnchorsSide,
                      right: QCopyGlassDimens.mobileAnchorsSide,
                      top: QCopyGlassDimens.mobileAnchorsTop,
                      height: QCopyGlassDimens.mobileAnchorsHeight,
                      child: ValueListenableBuilder<int>(
                        valueListenable: _currentIndex,
                        builder: (context, current, _) => MobileSettingsAnchors(
                          sections: anchorSections,
                          currentIndex: current,
                          onTap: _scrollToSection,
                        ),
                      ),
                    ),
                  ],
                )
              : SafeArea(
                  // The mobile shell strips the system insets from its
                  // subtree (it reserves them itself) — every other band
                  // keeps the stock SafeArea.
                  top: true,
                  bottom: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FingerprintWarningBar(
                        onRepair: () => _confirmAndRepair(context),
                      ),
                      // B-final (desktop shell bands): the page title lives
                      // in the unified window title bar and the anchor chips
                      // are dropped entirely (`.vB .ptool .tc-tools{
                      // display:none!important}`). The phone band keeps the
                      // chip row (AC5 zero regression).
                      if (hasAppBar)
                        ValueListenableBuilder<int>(
                          valueListenable: _currentIndex,
                          builder: (context, current, _) => SettingsAnchorBar(
                            sections: anchorSections,
                            currentIndex: current,
                            onTap: _scrollToSection,
                            iconOnly: iconOnlyChips,
                          ),
                        ),
                      Expanded(child: list),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Internal spec of one merged section: anchor identity + rendered children.
class _SectionSpec {
  const _SectionSpec({
    required this.label,
    required this.icon,
    required this.content,
    this.statusColor,
  });

  /// Section label — chip text.
  final String label;

  /// Section glyph (anchor chip).
  final IconData icon;

  /// Tri-state dot color on the connection chip (null elsewhere).
  final Color? statusColor;

  /// The section body — for 连接 this is the ConnectionSection itself (it
  /// renders its own SettingsSection); the other slots are wrapped here.
  final Widget content;
}
