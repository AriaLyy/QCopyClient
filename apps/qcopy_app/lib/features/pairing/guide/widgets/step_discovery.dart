// T-22 (UI §6.1 step-0): mDNS discovery list + manual entry.
//
// Three states, all reserving roughly the same vertical space so switching
// them does not jump: skeleton tiles while scanning, hub cards when results
// land, and a troubleshooting checklist when nothing answers. The manual-entry
// and re-search CTAs live in the window action bar.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/guide_frame.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_banner.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Step 0: mDNS hub discovery (AC-T22-1).
class StepDiscovery extends ConsumerStatefulWidget {
  /// Creates the discovery step.
  const StepDiscovery({super.key});

  @override
  ConsumerState<StepDiscovery> createState() => _StepDiscoveryState();
}

class _StepDiscoveryState extends ConsumerState<StepDiscovery> {
  bool _discoveryStarted = false;

  @override
  void initState() {
    super.initState();
    // Kick off discovery when this step appears.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_discoveryStarted) {
        _discoveryStarted = true;
        ref.read(pairingGuideNotifierProvider.notifier).startDiscovery();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(pairingGuideNotifierProvider);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return GuideStepBody(
      title: l10n.pairingGuideSelectHub,
      lead: l10n.pairingGuideLeadDiscovery,
      children: [
        if (state.isDiscovering) ...[
          _SearchingLabel(label: l10n.pairingGuideSearching),
          const SizedBox(height: QCopySpacing.space4),
          _SkeletonList(pulsing: !reduceMotion),
        ] else if (state.discoveredServers.isEmpty) ...[
          if (state.localNetworkBlocked)
            _LanAccessPanel(
              l10n: l10n,
              permanentlyDenied: state.localNetworkPermanentlyDenied,
              onAllow: () => ref
                  .read(pairingGuideNotifierProvider.notifier)
                  .requestLocalNetwork(),
            )
          else
            _TroubleshootPanel(l10n: l10n),
        ] else ...[
          Text(
            l10n.pairingGuideHubCountFound(state.discoveredServers.length),
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: QCopySpacing.space3),
          for (var i = 0; i < state.discoveredServers.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: QCopySpacing.space2),
              child: _Entrance(
                index: i,
                animate: !reduceMotion,
                child: _HubCard(
                  server: state.discoveredServers[i],
                  onTap: () => ref
                      .read(pairingGuideNotifierProvider.notifier)
                      .selectServer(state.discoveredServers[i]),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// Inline scanning status — text plus a small indeterminate cue, keeping the
/// hub list's space reserved underneath.
class _SearchingLabel extends StatelessWidget {
  const _SearchingLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: QCopySpacing.space3),
        Text(label, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

class _SkeletonList extends StatelessWidget {
  const _SkeletonList({required this.pulsing});

  final bool pulsing;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: EdgeInsets.only(
              bottom: i == 2 ? 0 : QCopySpacing.space2,
            ),
            child: _SkeletonTile(pulsing: pulsing),
          ),
      ],
    );
  }
}

class _SkeletonTile extends StatelessWidget {
  const _SkeletonTile({required this.pulsing});

  final bool pulsing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final block =
        isLight ? QCopyColors.borderSubtleLight : QCopyColors.borderSubtleDark;

    return _Pulse(
      animate: pulsing,
      child: Container(
        height: QCopyCompactDimens.listItemHeight,
        padding: const EdgeInsets.symmetric(
          horizontal: QCopySpacing.space3,
          vertical: QCopySpacing.space3,
        ),
        decoration: BoxDecoration(
          color:
              isLight ? QCopyColors.bgSurfaceLight : QCopyColors.bgSurfaceDark,
          borderRadius: BorderRadius.circular(QCopyRadius.lg),
          border: Border.all(
            color: isLight
                ? QCopyColors.borderSubtleLight
                : QCopyColors.borderSubtleDark,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: QCopyGuideDimens.hubThumbSize,
              height: QCopyGuideDimens.hubThumbSize,
              decoration: BoxDecoration(
                color: block,
                borderRadius: BorderRadius.circular(QCopyRadius.md),
              ),
            ),
            const SizedBox(width: QCopySpacing.space3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FractionallySizedBox(
                    widthFactor: 0.45,
                    child: Container(
                      height: 10,
                      decoration: BoxDecoration(
                        color: block,
                        borderRadius: BorderRadius.circular(QCopyRadius.xs),
                      ),
                    ),
                  ),
                  const SizedBox(height: QCopySpacing.space2),
                  FractionallySizedBox(
                    widthFactor: 0.28,
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(
                        color: block,
                        borderRadius: BorderRadius.circular(QCopyRadius.xs),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Soft opacity pulse for skeleton content (skipped under reduced motion).
class _Pulse extends StatefulWidget {
  const _Pulse({required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      lowerBound: 0.45,
      upperBound: 1,
      value: 1,
    );
    if (widget.animate) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _Pulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.animate && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(opacity: _controller, child: widget.child);
  }
}

/// Entrance: fade + 8px rise, staggered 40ms per row.
class _Entrance extends StatelessWidget {
  const _Entrance({
    required this.index,
    required this.animate,
    required this.child,
  });

  final int index;
  final bool animate;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!animate) return child;
    final delayMs = (index * 40).clamp(0, 240);
    final total = QCopyMotion.normal.inMilliseconds + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delayMs / total, 1, curve: QCopyMotion.easeOut),
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - value)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// One discovered hub as a tappable card row.
class _HubCard extends StatelessWidget {
  const _HubCard({required this.server, required this.onTap});

  final DiscoveredServer server;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final isLight = theme.brightness == Brightness.light;
    final address = '${server.ip}:${server.port}';

    return Semantics(
      label: '${server.hostname}, $address',
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(QCopyRadius.lg),
        child: Container(
          constraints: const BoxConstraints(
            minHeight: QCopyCompactDimens.listItemHeight,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space3,
            vertical: QCopySpacing.space3,
          ),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(QCopyRadius.lg),
            border: Border.all(
              color: isLight
                  ? QCopyColors.borderSubtleLight
                  : QCopyColors.borderSubtleDark,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: QCopyGuideDimens.hubThumbSize,
                height: QCopyGuideDimens.hubThumbSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary
                      .withValues(alpha: QCopyAlpha.soft),
                  borderRadius: BorderRadius.circular(QCopyRadius.md),
                ),
                child: Icon(Icons.dns,
                    size: QCopyIconSize.md, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: QCopySpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      server.hostname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      address,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: QCopyTypography.monoFontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: QCopySpacing.space2),
              Text(
                l10n.pairingGuideHubFromLan,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isLight
                      ? QCopyColors.fgSecondaryLight
                      : QCopyColors.fgSecondaryDark,
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: QCopyIconSize.md,
                color: isLight
                    ? QCopyColors.fgTertiaryLight
                    : QCopyColors.fgTertiaryDark,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Empty state: the three things that actually cause "no hub found".
class _TroubleshootPanel extends StatelessWidget {
  const _TroubleshootPanel({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return GuidePanel(
      leading: const Icon(Icons.wifi_off, size: 18),
      title: l10n.pairingGuideNoHubFound,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GuideFactRow(
            icon: Icons.play_circle_outline,
            label: l10n.pairingGuideEmptyCheckHub,
          ),
          const SizedBox(height: QCopySpacing.space3),
          GuideFactRow(
            icon: Icons.lan_outlined,
            label: l10n.pairingGuideEmptyCheckNetwork,
          ),
          const SizedBox(height: QCopySpacing.space3),
          GuideFactRow(
            icon: Icons.shield_outlined,
            label: l10n.pairingGuideEmptyCheckFirewall,
          ),
          const SizedBox(height: QCopySpacing.space4),
          QCopyBanner(
            tone: QCopyTone.info,
            icon: Icons.edit_note,
            message: l10n.pairingGuideEmptyActions,
            detail: l10n.pairingGuideManualInputHint,
          ),
        ],
      ),
    );
  }
}

/// Empty state when the host refused local network access: the hub is fine,
/// the OS is not, and only the permission can fix it.
class _LanAccessPanel extends StatelessWidget {
  const _LanAccessPanel({
    required this.l10n,
    required this.permanentlyDenied,
    required this.onAllow,
  });

  final AppLocalizations l10n;
  final bool permanentlyDenied;
  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GuidePanel(
      leading: const Icon(Icons.privacy_tip_outlined, size: 18),
      title: l10n.pairingGuideLanAccessTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.pairingGuideLanAccessBody, style: theme.textTheme.bodySmall),
          const SizedBox(height: QCopySpacing.space4),
          if (permanentlyDenied)
            GuideFactRow(
              icon: Icons.settings_outlined,
              label: l10n.pairingGuideLanAccessSettingsHint,
            )
          else
            FilledButton(onPressed: onAllow, child: Text(l10n.pairingGuideLanAccessAction)),
        ],
      ),
    );
  }
}
