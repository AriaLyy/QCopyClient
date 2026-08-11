// T-23 (AC-T23-1): Connection status bar — top-of-window strip that follows
// the connection state machine (green/yellow/red dot + label).
//
// UI design §5.1/§5.2: the bar is always visible at the top of the settings
// window. The dot color and text animate with a 200ms ease-in-out transition
// (AnimatedSwitcher) when the connection state changes.
library;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:qcopy_desktop/l10n/generated/app_localizations.dart';
import 'package:qcopy_desktop/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Top-of-window connection status strip (AC-T23-1).
///
/// Displays a colored dot (green/yellow/red) and a status label driven by the
/// [ConnectionStatus] snapshot. The dot + text cross-fade in 200ms
/// (AnimatedSwitcher) per UI design §5.4.
class ConnectionStatusBar extends StatelessWidget {
  /// Creates the status bar.
  const ConnectionStatusBar({
    super.key,
    required this.status,
    this.deviceName,
  });

  /// The current connection status snapshot.
  final ConnectionStatus status;

  /// Optional device name shown when online (e.g. "Mac-MBP").
  final String? deviceName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final statusColor = _statusColor(status.state, theme.brightness);
    final label = _statusLabel(status, l10n);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: QCopySpacing.space4,
        vertical: QCopySpacing.space2,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(QCopyRadius.lg),
      ),
      child: Row(
        children: [
          // Animated dot (200ms color transition).
          TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: statusColor),
            duration: const Duration(milliseconds: 200),
            curve: QCopyMotion.easeInOut,
            builder: (context, color, child) {
              return Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              );
            },
          ),
          const SizedBox(width: QCopySpacing.space2),
          // Animated label (200ms cross-fade).
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: QCopyMotion.easeInOut,
              switchOutCurve: QCopyMotion.easeInOut,
              child: Text(
                label,
                key: ValueKey(label),
                style: theme.textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _statusColor(ConnectionState state, Brightness brightness) {
    switch (state) {
      case ConnectionState.online:
        return QCopyTheme.statusColor(
          ConnectionStatusColor.online,
          brightness,
        );
      case ConnectionState.reconnecting:
        return QCopyTheme.statusColor(
          ConnectionStatusColor.reconnecting,
          brightness,
        );
      case ConnectionState.offline:
        return QCopyTheme.statusColor(
          ConnectionStatusColor.offline,
          brightness,
        );
      case ConnectionState.needsPairing:
        return QCopyTheme.statusColor(
          ConnectionStatusColor.offline,
          brightness,
        );
    }
  }

  String _statusLabel(ConnectionStatus s, AppLocalizations l10n) {
    switch (s.state) {
      case ConnectionState.online:
        final dev = deviceName;
        if (dev != null && dev.isNotEmpty) {
          return l10n.settingsStatusOnlineDevice(dev);
        }
        return l10n.statusOnline;
      case ConnectionState.reconnecting:
        return l10n.statusReconnecting;
      case ConnectionState.offline:
        return l10n.statusOffline;
      case ConnectionState.needsPairing:
        return l10n.statusPairing;
    }
  }
}
