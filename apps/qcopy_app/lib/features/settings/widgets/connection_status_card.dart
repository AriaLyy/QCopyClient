// Live connection status card for the settings page.
//
// The assistant surface only shows a one-line status strip; this card is the
// diagnostic view: the lifecycle state, the hub the session dials, the device
// id it authenticated with, and the offline queue depth. It reuses the app-wide
// [liveConnectionStatusProvider] / [connectionDetailProvider] seams, so it adds
// no new state. Before the session is wired those providers can fail — the card
// degrades to a neutral "status unavailable" row instead of crashing the page.
library;

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// The connection status hero card.
class ConnectionStatusCard extends ConsumerWidget {
  /// Constructs the card.
  const ConnectionStatusCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    ConnectionStatus? status;
    ConnectionDetail detail;
    var unavailable = false;
    try {
      status = ref.watch(liveConnectionStatusProvider).valueOrNull;
      detail = ref.watch(connectionDetailProvider);
    } catch (_) {
      unavailable = true;
      detail = const ConnectionDetail();
    }

    final tone = _toneFor(status, unavailable);
    final accent = qcopyToneColor(tone, theme.brightness);

    // Manual retry (2026-12): offered whenever dialing can still help —
    // offline (loop parked) and reconnecting (cut the backoff wait short).
    // needsPairing must re-pair instead, and there is nothing to dial
    // before a hub address exists.
    final canRetry = !unavailable &&
        status != null &&
        detail.hubAddress != null &&
        (status.state == ConnectionState.offline ||
            status.state == ConnectionState.reconnecting);

    final facts = <Widget>[
      if (detail.hubAddress != null)
        _FactRow(label: l10n.settingsHostLabel, value: detail.hubAddress!),
      if (detail.deviceId != null)
        _FactRow(label: l10n.settingsDeviceIdLabel, value: detail.deviceId!),
      if ((detail.queuedCount ?? 0) > 0)
        _FactRow(
          label: l10n.settingsQueuedLabel,
          value: '${detail.queuedCount}',
        ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(QCopySpacing.space4),
      // The surrounding SettingsGroup draws the card; this only tints the
      // interior by state, so the border stays on the glyph and the dot.
      decoration: BoxDecoration(
        color: qcopyToneContainer(tone, theme.brightness),
        borderRadius: BorderRadius.circular(QCopyRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration:
                    BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: QCopySpacing.space3),
              Icon(_iconFor(status, unavailable),
                  size: QCopyIconSize.sm, color: accent),
              const SizedBox(width: QCopySpacing.space2),
              Expanded(
                child: Text(
                  // The tint and the glyph carry the state; the sentence stays
                  // on-surface so it clears 4.5:1 on every tone background.
                  _labelFor(status, unavailable, l10n, detail),
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.onSurface),
                ),
              ),
            ],
          ),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: QCopySpacing.space3),
            for (final fact in facts)
              Padding(
                padding: const EdgeInsets.only(bottom: QCopySpacing.space1),
                child: fact,
              ),
          ],
          if (canRetry) ...[
            const SizedBox(height: QCopySpacing.space2),
            // Right-aligned, content-sized: the card stays a diagnostic view;
            // the button is the one action, not a full-width CTA.
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('status_retry_button'),
                onPressed: ref.watch(connectionRetryProvider),
                icon: const Icon(Icons.refresh, size: QCopyIconSize.sm),
                label: Text(l10n.settingsStatusRetry),
              ),
            ),
          ],
        ],
      ),
    );
  }

  QCopyTone _toneFor(ConnectionStatus? status, bool unavailable) {
    if (unavailable || status == null) return QCopyTone.neutral;
    switch (status.state) {
      case ConnectionState.online:
        return QCopyTone.success;
      case ConnectionState.reconnecting:
        return QCopyTone.warning;
      case ConnectionState.needsPairing:
        return QCopyTone.warning;
      case ConnectionState.offline:
        return QCopyTone.danger;
    }
  }

  IconData _iconFor(ConnectionStatus? status, bool unavailable) {
    if (unavailable || status == null) return Icons.help_outline;
    switch (status.state) {
      case ConnectionState.online:
        return Icons.lan;
      case ConnectionState.reconnecting:
        return Icons.sync;
      case ConnectionState.needsPairing:
        return Icons.link_off;
      case ConnectionState.offline:
        return Icons.wifi_off;
    }
  }

  String _labelFor(ConnectionStatus? status, bool unavailable,
      AppLocalizations l10n, ConnectionDetail detail) {
    if (unavailable || status == null) return l10n.settingsStatusUnknown;
    switch (status.state) {
      case ConnectionState.online:
        return l10n.stripOnline(detail.hubAddress ?? detail.deviceId ?? 'hub');
      case ConnectionState.reconnecting:
        return l10n.stripReconnecting(
          status.reconnectAttempt + 1,
          status.secondsToNextRetry ?? 0,
        );
      case ConnectionState.needsPairing:
        return l10n.settingsStatusNeedsPairing;
      case ConnectionState.offline:
        return l10n.stripOffline;
    }
  }
}

/// Label / monospace value line inside the status card.
class _FactRow extends StatelessWidget {
  const _FactRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: theme.textTheme.labelSmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: QCopySpacing.space3),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: QCopyTypography.monoFontFamily,
              color: theme.colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
