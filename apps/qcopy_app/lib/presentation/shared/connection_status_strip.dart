/// T-31 / M-F06: the 3-state connection status strip + detail drawer.
///
/// A 36dp strip pinned above the assistant list showing the live connection
/// state (online / reconnecting with backoff countdown / offline incl.
/// needsPairing) and opening a bottom drawer with connection details and
/// the repair actions (retry / re-pair).
///
/// Status source: the kernel `connectionStatusStreamProvider` (overridden
/// at app startup with the live session stream — see
/// `connectionStatusOverrides`). Detail values come from
/// [connectionDetailProvider], filled by the app-startup wiring (T-37);
/// until then rows show em-dash placeholders.
library;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Non-status connection facts shown in the detail drawer.
class ConnectionDetail {
  /// Creates a detail snapshot; every field optional pre-wiring.
  const ConnectionDetail({this.hubAddress, this.deviceId, this.queuedCount});

  /// Hub `host:port` the session dials.
  final String? hubAddress;

  /// Device id issued during pairing.
  final String? deviceId;

  /// Offline queue length (items waiting to drain on reconnect).
  final int? queuedCount;
}

/// Detail drawer facts; the app-startup wiring (T-37) binds this to the
/// session config + offline queue. Default: all unknown (em-dash rows).
final connectionDetailProvider = Provider<ConnectionDetail>(
  (ref) => const ConnectionDetail(),
);

/// Live status snapshots (wraps the kernel provider so the widget reads an
/// [AsyncValue] instead of subscribing by hand).
final liveConnectionStatusProvider = StreamProvider<ConnectionStatus>(
  (ref) => ref.watch(connectionStatusStreamProvider),
);

/// The 36dp status strip (UI design §2.2).
class ConnectionStatusStrip extends ConsumerWidget {
  /// Creates the strip.
  const ConnectionStatusStrip({required this.onRetry, required this.onRepair, super.key});

  /// Invoked from the drawer's "retry now" action.
  final VoidCallback onRetry;

  /// Invoked from the drawer's "re-pair" action (navigates to the pairing
  /// flow).
  final VoidCallback onRepair;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(liveConnectionStatusProvider).value ??
        const ConnectionStatus.offline();
    final detail = ref.watch(connectionDetailProvider);
    final l10n = AppLocalizations.of(context)!;

    final brightness = Theme.of(context).brightness;
    final offlineColor =
        QCopyTheme.statusColor(ConnectionStatusColor.offline, brightness);
    final (label, color) = switch (status.state) {
      ConnectionState.online => (
          l10n.stripOnline(_peerLabel(detail)),
          QCopyTheme.statusColor(ConnectionStatusColor.online, brightness)
        ),
      ConnectionState.reconnecting => (
          l10n.stripReconnecting(
            status.reconnectAttempt + 1,
            status.secondsToNextRetry ?? 0,
          ),
          QCopyTheme.statusColor(ConnectionStatusColor.reconnecting, brightness)
        ),
      ConnectionState.offline => (l10n.stripOffline, offlineColor),
      ConnectionState.needsPairing => (l10n.stripOffline, offlineColor),
    };

    return SizedBox(
      key: const Key('connection_strip'),
      height: QCopyCompactDimens.statusStripHeight,
      child: Tooltip(
        message: l10n.stripTooltip,
        child: InkWell(
          onTap: () => _openDrawer(context, status, detail),
          child: Semantics(
            button: true,
            label: l10n.stripTooltip,
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Row(
                children: [
                  SizedBox(width: QCopySpacing.space4),
                  Container(
                    key: const Key('connection_dot'),
                    width: QCopySpacing.space2,
                    height: QCopySpacing.space2,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  SizedBox(width: QCopySpacing.space2),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                  SizedBox(width: QCopySpacing.space4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _peerLabel(ConnectionDetail detail) =>
      detail.hubAddress ?? detail.deviceId ?? 'hub';

  Future<void> _openDrawer(
    BuildContext context,
    ConnectionStatus status,
    ConnectionDetail detail,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => _ConnectionDetailSheet(
        status: status,
        detail: detail,
        onRetry: onRetry,
        onRepair: onRepair,
      ),
    );
  }
}

class _ConnectionDetailSheet extends ConsumerWidget {
  const _ConnectionDetailSheet({
    required this.status,
    required this.detail,
    required this.onRetry,
    required this.onRepair,
  });

  final ConnectionStatus status;
  final ConnectionDetail detail;
  final VoidCallback onRetry;
  final VoidCallback onRepair;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final unknown = '—';
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: QCopySpacing.space5,
          vertical: QCopySpacing.space4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.drawerTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: QCopySpacing.space4),
            _DetailRow(label: l10n.drawerHubAddress, value: detail.hubAddress ?? unknown),
            _DetailRow(label: l10n.drawerDeviceId, value: detail.deviceId ?? unknown),
            _DetailRow(
              value: detail.queuedCount == null
                  ? unknown
                  : l10n.drawerOfflineQueue(detail.queuedCount!),
            ),
            const SizedBox(height: QCopySpacing.space4),
            FilledButton(
              // Stays open: the strip above (still visible behind the sheet)
              // shows the reconnect attempt this triggers.
              onPressed: onRetry,
              child: Text(l10n.drawerRetry),
            ),
            const SizedBox(height: QCopySpacing.space2),
            OutlinedButton(
              onPressed: () {
                Navigator.of(context).pop();
                onRepair();
              },
              child: Text(l10n.drawerRepair),
            ),
            const SizedBox(height: QCopySpacing.space2),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.drawerClose),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.value, this.label});

  final String? label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Row(
      children: [
        if (label != null) ...[
          Expanded(
            child: Text(
              label!,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
        Text(
          value,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: QCopyTypography.monoFontFamily,
            color: theme.colorScheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: QCopySpacing.space2),
      child: row,
    );
  }
}
