/// "Hubs discovered on this network" section for the manual pairing fallback
/// page (T-33, Issue #56, AC-T33-2).
///
/// Sits at the top of the manual host:port form: while mDNS scans it shows a
/// compact searching hint; once hubs resolve it lists them (hostname +
/// ip:port) and tapping a tile pre-fills the address input through the
/// caller-provided [DiscoveredHubsSection.onSelected] callback. An empty or
/// timed-out discovery collapses the section entirely so the manual entry
/// stays the only route (AC-T33-1).
///
/// Discovery runs through the kernel [DiscoveryRepository] seam — this widget
/// never touches a platform adapter directly (AC-T33-3).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// One-shot mDNS scan of the local network through the kernel
/// [DiscoveryRepository] (default 5 s deadline from the kernel contract).
///
/// Auto-disposing: the scan lives exactly as long as the manual page showing
/// this section — leaving the page cancels the subscription (battery).
final discoveredHubsProvider =
    FutureProvider.autoDispose<List<DiscoveredServer>>((ref) async {
  final repository = ref.watch(discoveryRepositoryProvider);
  return repository.discover();
});

/// The discovered-hub list shown above the manual host:port form.
class DiscoveredHubsSection extends ConsumerWidget {
  /// Creates the section.
  const DiscoveredHubsSection({super.key, required this.onSelected});

  /// Invoked with the tapped hub; the hosting page pre-fills its address
  /// input (`ip:port`).
  final ValueChanged<DiscoveredServer> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final hubs = ref.watch(discoveredHubsProvider);

    // The kernel contract guarantees an EMPTY list (never an error) for
    // no-hub / timeout; an error state is still mapped to the collapsed
    // branch so the manual path always stays reachable.
    final servers = hubs.valueOrNull;
    if (hubs.isLoading) {
      return Padding(
        key: const Key('discoveredHubsSearching'),
        padding: const EdgeInsets.only(bottom: QCopySpacing.space6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.pairingManualDiscoveredTitle,
                style: theme.textTheme.bodySmall),
            const SizedBox(height: QCopySpacing.space2),
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: QCopySpacing.space1),
            Text(
              l10n.pairingManualDiscoveredSearching,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    if (servers == null || servers.isEmpty) {
      // Nothing found (or discovery failed): the section collapses and the
      // manual entry below is the only path (AC-T33-1 empty branch).
      return const SizedBox.shrink();
    }

    return Padding(
      key: const Key('discoveredHubsSection'),
      padding: const EdgeInsets.only(bottom: QCopySpacing.space6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.pairingManualDiscoveredTitle,
              style: theme.textTheme.bodySmall),
          const SizedBox(height: QCopySpacing.space2),
          for (var i = 0; i < servers.length; i++)
            _DiscoveredHubTile(
              key: Key('discoveredHubTile$i'),
              server: servers[i],
              onTap: () => onSelected(servers[i]),
            ),
        ],
      ),
    );
  }
}

class _DiscoveredHubTile extends StatelessWidget {
  const _DiscoveredHubTile({
    super.key,
    required this.server,
    required this.onTap,
  });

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
              Icon(Icons.dns,
                  size: QCopyIconSize.md, color: theme.colorScheme.primary),
              const SizedBox(width: QCopySpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(server.hostname, style: theme.textTheme.bodyMedium),
                    Text(
                      '${server.ip}:${server.port}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: QCopyTypography.monoFontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: QCopyIconSize.md,
                color: theme.brightness == Brightness.light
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
