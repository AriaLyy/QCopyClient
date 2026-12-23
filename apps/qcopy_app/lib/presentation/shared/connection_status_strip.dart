/// T-31 / M-F06: the 3-state connection status strip + detail drawer, and the
/// TitleBar dot variant the chat-style assistant uses.
///
/// A 36dp strip pinned above the assistant list showing the live connection
/// state (online / reconnecting with backoff countdown / offline incl.
/// needsPairing) and opening a bottom drawer with connection details and
/// the repair actions (retry / re-pair). [ConnectionStatusDot] is the same
/// state and the same drawer in an AppBar-leading-sized dot.
///
/// Status source: the kernel `connectionStatusStreamProvider` (overridden
/// at app startup with the live session stream — see
/// `connectionStatusOverrides`). Detail values come from
/// [connectionDetailProvider], derived from the T-37 startup slots; unpaired
/// rows show em-dash placeholders.
library;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/core/di/sync_providers.dart'
    show
        loadedLocalStoreProvider,
        loadedSessionConfigProvider,
        syncSessionProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Non-status connection facts shown in the detail drawer.
class ConnectionDetail {
  /// Creates a detail snapshot; unpaired fields stay null (em-dash rows).
  const ConnectionDetail({this.hubAddress, this.deviceId, this.queuedCount});

  /// Hub `host:port` the session dials.
  final String? hubAddress;

  /// Device id issued during pairing.
  final String? deviceId;

  /// Offline queue length (items waiting to drain on reconnect).
  final int? queuedCount;
}

/// Detail drawer facts, derived from the T-37 startup slots: the loaded
/// session config (hub `host:port` + device id) and the session's offline
/// queue depth. Config slot empty (unpaired / bootstrap pending) → all
/// unknown (em-dash rows); local store missing → config facts without a
/// queue count, so the strip keeps rendering (progressive degradation).
final connectionDetailProvider = Provider<ConnectionDetail>((ref) {
  final config = ref.watch(loadedSessionConfigProvider);
  if (config == null) return const ConnectionDetail();
  // The queue depth is a plain getter on the session, so re-derive on every
  // status emission (state flips, reconnect attempts) — this is what keeps
  // the count following enqueue/drain instead of freezing at first read.
  ref.watch(liveConnectionStatusProvider);
  final store = ref.watch(loadedLocalStoreProvider);
  return ConnectionDetail(
    hubAddress: '${config.host}:${config.port}',
    deviceId: config.deviceId,
    queuedCount: store == null
        ? null
        : ref.watch(syncSessionProvider).pendingQueueLength,
  );
});

/// Live status snapshots (wraps the kernel provider so the widget reads an
/// [AsyncValue] instead of subscribing by hand).
final liveConnectionStatusProvider = StreamProvider<ConnectionStatus>(
  (ref) => ref.watch(connectionStatusStreamProvider),
);

/// Manual reconnect trigger shared by the status surfaces (the settings
/// card's "retry now" and the detail drawer's action — 2026-12 手动重试连接,
/// the session-level reconnect the drawer stub was waiting on since T-37).
///
/// An unpaired graph (no session seam to read) degrades to a no-op; the
/// card hides the action without a hub address, this only backstops the
/// drawer path. Widget tests override this with a spy.
final connectionRetryProvider = Provider<VoidCallback>((ref) {
  return () {
    try {
      ref.read(syncSessionProvider).retryNow();
    } on StateError {
      // Unpaired graph: nothing to dial.
    }
  };
});

/// The status label + dot colour shared by the strip and the TitleBar dot.
(String, Color) _statusVisual(
  AppLocalizations l10n,
  ConnectionStatus status,
  ConnectionDetail detail,
  Brightness brightness,
) {
  final offlineVisual = (
    l10n.stripOffline,
    QCopyTheme.statusColor(ConnectionStatusColor.offline, brightness)
  );
  return switch (status.state) {
    ConnectionState.online => (
        l10n.stripOnline(detail.hubAddress ?? detail.deviceId ?? 'hub'),
        QCopyTheme.statusColor(ConnectionStatusColor.online, brightness)
      ),
    ConnectionState.reconnecting => (
        l10n.stripReconnecting(
          status.reconnectAttempt + 1,
          status.secondsToNextRetry ?? 0,
        ),
        QCopyTheme.statusColor(ConnectionStatusColor.reconnecting, brightness)
      ),
    ConnectionState.offline => offlineVisual,
    ConnectionState.needsPairing => offlineVisual,
  };
}

/// Resolves the live snapshot the two status surfaces render.
(ConnectionStatus, ConnectionDetail, String, Color) _statusOf(
  WidgetRef ref,
  AppLocalizations l10n,
  Brightness brightness,
) {
  // valueOrNull, not .value: while the session-config seam is not loaded
  // (unpaired / bootstrap pending) the derived provider degrades to
  // AsyncError by convention, and the status surface must render offline —
  // not throw (US-T11 progressive degradation).
  final status = ref.watch(liveConnectionStatusProvider).valueOrNull ??
      const ConnectionStatus.offline();
  final detail = ref.watch(connectionDetailProvider);
  final (label, color) = _statusVisual(l10n, status, detail, brightness);
  return (status, detail, label, color);
}

/// Opens the connection detail drawer (retry / re-pair live there) for a
/// caller that holds a [WidgetRef] — the mobile shell's hub pill, which
/// lives above the Navigator. The sheet reads the same live snapshot the
/// strip / dot render.
Future<void> openConnectionDetailSheet(
  BuildContext context,
  WidgetRef ref, {
  required VoidCallback onRetry,
  required VoidCallback onRepair,
}) {
  final l10n = AppLocalizations.of(context)!;
  final (status, detail, _, _) =
      _statusOf(ref, l10n, Theme.of(context).brightness);
  return _openDetailSheet(
    context,
    status,
    detail,
    onRetry: onRetry,
    onRepair: onRepair,
  );
}

/// Opens the connection detail drawer (retry / re-pair live there).
Future<void> _openDetailSheet(
  BuildContext context,
  ConnectionStatus status,
  ConnectionDetail detail, {
  required VoidCallback onRetry,
  required VoidCallback onRepair,
}) {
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

/// The connection dot for an AppBar leading slot (chat redesign: the status
/// rides the TitleBar instead of occupying its own row above the stream).
///
/// Same state, same live-region announcement and same detail drawer as
/// [ConnectionStatusStrip] — only the chrome differs.
class ConnectionStatusDot extends ConsumerWidget {
  /// Creates the dot.
  const ConnectionStatusDot({
    required this.onRetry,
    required this.onRepair,
    super.key,
  });

  /// Invoked from the drawer's "retry now" action.
  final VoidCallback onRetry;

  /// Invoked from the drawer's "re-pair" action.
  final VoidCallback onRepair;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final (status, detail, label, color) =
        _statusOf(ref, l10n, Theme.of(context).brightness);

    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        liveRegion: true,
        label: '${l10n.stripTooltip}, $label',
        excludeSemantics: true,
        child: InkWell(
          key: const Key('connection_dot_button'),
          customBorder: const CircleBorder(),
          onTap: () => _openDetailSheet(
            context,
            status,
            detail,
            onRetry: onRetry,
            onRepair: onRepair,
          ),
          child: SizedBox(
            width: QCopyCompactDimens.touchTargetMin,
            height: QCopyCompactDimens.touchTargetMin,
            child: Align(
              alignment: Alignment.center,
              child: AnimatedContainer(
                key: const Key('titlebar_status_dot'),
                duration: const Duration(milliseconds: 200),
                width: QCopySpacing.space3,
                height: QCopySpacing.space3,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The compact status chip for the unified title bar (T-10, design 红区):
/// status dot + live label, degrading to the offline visual while unpaired.
/// Tapping opens the same detail sheet as the rail dot.
class ConnectionStatusChip extends ConsumerWidget {
  /// Creates the chip; the retry/repair actions match the rail dot's.
  ///
  /// [navigatorKey] is the root navigator the title bar mounts ABOVE: the
  /// chip is rendered at the MaterialApp.builder layer, where its own
  /// context cannot resolve a Navigator — the detail sheet must open from
  /// [navigatorKey]'s context instead (Navigator.of accepts the Navigator's
  /// own element context). Pass null only when the chip mounts inside the
  /// Navigator (tests).
  const ConnectionStatusChip({
    required this.onRetry,
    required this.onRepair,
    required this.navigatorKey,
    super.key,
  });

  /// Invoked from the detail sheet's "retry now" action.
  final VoidCallback onRetry;

  /// Invoked from the detail sheet's "re-pair" action.
  final VoidCallback onRepair;

  /// The root navigator below the title bar (sheet mount point).
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final (status, detail, label, color) =
        _statusOf(ref, l10n, Theme.of(context).brightness);
    // No Tooltip: the title bar renders ABOVE the Navigator (no Overlay
    // ancestor) — the label text is already visible (T-4 rail lesson).
    return InkWell(
      customBorder: const StadiumBorder(),
      onTap: () => _openDetailSheet(
        navigatorKey?.currentContext ?? context,
        status,
        detail,
        onRetry: onRetry,
        onRepair: onRepair,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: QCopySpacing.space2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
            children: [
              // Static dot (T-4 gate: no transition wrappers in the shell —
              // an AnimatedContainer here trips the no-animation gate).
              Container(
                width: QCopySpacing.space3,
                height: QCopySpacing.space3,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurface),
            ),
          ],
        ),
      ),
    );
  }
}

/// The 36dp status strip (UI design §2.2).
class ConnectionStatusStrip extends ConsumerWidget {
  /// Creates the strip.
  const ConnectionStatusStrip({
    required this.onRetry,
    required this.onRepair,
    super.key,
  });

  /// Invoked from the drawer's "retry now" action.
  final VoidCallback onRetry;

  /// Invoked from the drawer's "re-pair" action (navigates to the pairing
  /// flow).
  final VoidCallback onRepair;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final (status, detail, label, color) =
        _statusOf(ref, l10n, Theme.of(context).brightness);

    return SizedBox(
      key: const Key('connection_strip'),
      height: QCopyCompactDimens.statusStripHeight,
      child: Tooltip(
        message: l10n.stripTooltip,
        child: InkWell(
          onTap: () => _openDetailSheet(
            context,
            status,
            detail,
            onRetry: onRetry,
            onRepair: onRepair,
          ),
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
                  // PRD §5: state changes are announced by screen readers —
                  // the current state text is a live region (and the only
                  // labelled node inside the tap-to-open button).
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      label: label,
                      excludeSemantics: true,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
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
            _DetailRow(
                label: l10n.drawerHubAddress,
                value: detail.hubAddress ?? unknown),
            _DetailRow(
                label: l10n.drawerDeviceId, value: detail.deviceId ?? unknown),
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
            // Content-sized, centered: a stretched TextButton paints its
            // hover/focus overlay across the full sheet width — reads as a
            // broken wide button (desktop pointer UX).
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.drawerClose),
              ),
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
        // Flexible, right-aligned: long facts (device UUID, mDNS host) must
        // wrap on narrow windows instead of overflowing the row.
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: QCopyTypography.monoFontFamily,
              color: theme.colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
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
