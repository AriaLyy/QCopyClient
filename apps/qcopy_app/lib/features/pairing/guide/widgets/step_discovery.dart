// T-22 (UI §6.1 step-0): mDNS discovery list + manual entry.
//
// Shows a spinner while mDNS is scanning, a list of discovered hubs when
// results arrive, and a troubleshooting checklist when nothing answers. The
// refresh and manual-entry CTAs live in the window action bar.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/features/pairing/guide/widgets/guide_frame.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/widgets/qcopy_banner.dart';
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

    return GuideStepBody(
      title: l10n.pairingGuideSelectHub,
      lead: l10n.pairingGuideLeadDiscovery,
      children: [
        if (state.isDiscovering)
          _SearchingView(l10n: l10n)
        else if (state.discoveredServers.isEmpty)
          _TroubleshootPanel(l10n: l10n)
        else ...[
          Text(
            l10n.pairingGuideHubCountFound(state.discoveredServers.length),
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: QCopySpacing.space3),
          // Shrink-wrapped: the surrounding scroll view provides scrolling
          // and this column has unbounded height there (Expanded is illegal).
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: state.discoveredServers.length,
            itemBuilder: (context, index) {
              final server = state.discoveredServers[index];
              return _ServerTile(
                server: server,
                onTap: () => _selectServer(server),
              );
            },
          ),
        ],
      ],
    );
  }

  void _selectServer(DiscoveredServer server) {
    ref.read(pairingGuideNotifierProvider.notifier).selectServer(server);
  }
}

class _SearchingView extends StatelessWidget {
  const _SearchingView({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: QCopySpacing.space6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          const SizedBox(height: QCopySpacing.space4),
          Text(
            l10n.pairingGuideSearching,
            style: theme.textTheme.bodyMedium,
          ),
        ],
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

class _ServerTile extends StatelessWidget {
  const _ServerTile({required this.server, required this.onTap});
  final DiscoveredServer server;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: QCopySpacing.space2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(QCopyRadius.lg),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space4,
            vertical: QCopySpacing.space3,
          ),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(QCopyRadius.lg),
            border: Border.all(
              color: theme.brightness == Brightness.light
                  ? QCopyColors.borderSubtleLight
                  : QCopyColors.borderSubtleDark,
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.dns, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: QCopySpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      server.hostname,
                      style: theme.textTheme.bodyMedium,
                    ),
                    Text(
                      '${server.ip}:${server.port}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: QCopyTypography.monoFontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right,
                  size: 20,
                  color: theme.brightness == Brightness.light
                      ? QCopyColors.fgTertiaryLight
                      : QCopyColors.fgTertiaryDark),
            ],
          ),
        ),
      ),
    );
  }
}
