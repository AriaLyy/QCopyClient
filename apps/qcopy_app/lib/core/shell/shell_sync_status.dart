/// P1-2 · The rail's pinned bottom sync status line (scheme E, 2026-10).
///
/// One line: connection status dot + 「同步已开启 · N 在线 M 离线」. The counts
/// derive from the live connection state (the kernel reports THIS session's
/// state only — a rich terminal census needs a hub protocol extension, so the
/// line maps online → 1/0 and every non-online state → 0/1 rather than
/// inventing numbers). Session seam not loaded → degrades to the offline
/// state, never throws (progressive degradation, US-T11).
library;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart'
    show liveConnectionStatusProvider;
import 'package:qcopy_sync/qcopy_sync.dart';

/// The rail's bottom status line.
class ShellSyncStatus extends ConsumerWidget {
  /// Constructs the status line.
  const ShellSyncStatus({super.key});

  /// Maps the live session state onto (online, offline) counts.
  static (int, int) countsFor(ConnectionState? state) =>
      state == ConnectionState.online ? (1, 0) : (0, 1);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    final status = ref.watch(liveConnectionStatusProvider).valueOrNull ??
        const ConnectionStatus.offline();
    final (online, offline) = countsFor(status.state);
    final color = QCopyTheme.statusColor(
      switch (status.state) {
        ConnectionState.online => ConnectionStatusColor.online,
        ConnectionState.reconnecting => ConnectionStatusColor.reconnecting,
        _ => ConnectionStatusColor.offline,
      },
      theme.brightness,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space3,
        vertical: QCopySpacing.space2,
      ),
      child: Row(
        key: const Key('shell_sync_status'),
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: QCopySpacing.space2),
          Expanded(
            child: Text(
              l10n.syncStatusLine(online, offline),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}
