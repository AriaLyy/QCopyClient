// T-22 (UI §6.1 step-0): mDNS discovery list + manual entry.
//
// Shows a spinner while mDNS is scanning, a list of discovered hubs when
// results arrive, and a prominent "manual input" fallback. After 5s with
// no results, an empty-state with wifi-off icon is shown (UI §6.3).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/pairing/guide/pairing_guide_providers.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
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
    final theme = Theme.of(context);
    final state = ref.watch(pairingGuideNotifierProvider);

    return Padding(
      padding: EdgeInsets.all(QCopyStyleProfile.of(context).gutter),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.pairingGuideSelectHub,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: QCopySpacing.space4),
            if (state.isDiscovering)
              _SearchingView(l10n: l10n)
            else if (state.discoveredServers.isEmpty)
              _EmptyView(l10n: l10n)
            else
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
            if (!state.isDiscovering) ...[
              const SizedBox(height: QCopySpacing.space3),
              const Divider(),
              const SizedBox(height: QCopySpacing.space3),
              OutlinedButton.icon(
                // T-110: explicit refresh — mDNS may miss the hub (service
                // starting late, Bonjour backend missing on Windows).
                onPressed: () => ref
                    .read(pairingGuideNotifierProvider.notifier)
                    .startDiscovery(),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(l10n.pairingGuideRefresh),
              ),
              const SizedBox(height: QCopySpacing.space2),
              OutlinedButton.icon(
                onPressed: _enterManually,
                icon: const Icon(Icons.edit, size: 18),
                label: Text(l10n.pairingGuideManualInput),
              ),
              if (state.discoveredServers.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: QCopySpacing.space2),
                  child: Text(
                    l10n.pairingGuideManualInputHint,
                    style: theme.textTheme.labelSmall,
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  void _selectServer(DiscoveredServer server) {
    ref.read(pairingGuideNotifierProvider.notifier).selectServer(server);
  }

  void _enterManually() {
    ref.read(pairingGuideNotifierProvider.notifier).enterManually();
  }
}

class _SearchingView extends StatelessWidget {
  const _SearchingView({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QCopySpacing.space6),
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
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return SizedBox(
      height: 220,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(QCopySpacing.space6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.wifi_off,
                size: QCopySpacing.space10,
                color: isLight
                    ? QCopyColors.fgTertiaryLight
                    : QCopyColors.fgTertiaryDark,
              ),
              const SizedBox(height: QCopySpacing.space4),
              Text(
                l10n.pairingGuideNoHubFound,
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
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
        borderRadius:
            BorderRadius.circular(QCopyStyleProfile.of(context).cardRadius),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space4,
            vertical: QCopySpacing.space3,
          ),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius:
                BorderRadius.circular(QCopyStyleProfile.of(context).cardRadius),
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
