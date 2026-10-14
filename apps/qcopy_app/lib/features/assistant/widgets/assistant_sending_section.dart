/// T-31 A4 sending section: in-flight / queued / failed sends with retry.
///
/// WeChat file-message styling: one rounded card per send — a 40dp circular
/// progress ring carrying the percentage in its centre (indeterminate while
/// hashing / pushing), the filename and the byte size on the line below, and
/// a retry affordance once the attempt failed. Queued-offline and failed
/// entries swap the ring for the matching glyph.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/services/mobile_broadcast_service.dart'
    show humanizeByteCount;
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';

/// The 发送中 partition rendered above the history sections.
class AssistantSendingSection extends StatelessWidget {
  /// Creates the section.
  const AssistantSendingSection({
    required this.entries,
    required this.onRetry,
    super.key,
  });

  /// Live send-queue entries.
  final List<SendQueueEntry> entries;

  /// Re-runs the entry with this id.
  final ValueChanged<String> onRetry;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            QCopySpacing.space4,
            QCopySpacing.space2,
            QCopySpacing.space4,
            0,
          ),
          child: Text(
            l10n.sectionSending,
            style: TextStyle(
              fontSize: QCopyTypographyCompact.titleSm,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        for (final entry in entries) _card(context, l10n, theme, entry),
      ],
    );
  }

  Widget _card(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    SendQueueEntry entry,
  ) {
    final percent = entry.fraction == null
        ? null
        : (entry.fraction! * 100).round();
    final statusText = _statusText(l10n, entry, percent);
    return Semantics(
      label: '${entry.label}, $statusText',
      child: Container(
        key: Key('sending_${entry.id}'),
        margin: const EdgeInsets.fromLTRB(
          QCopySpacing.space4,
          QCopySpacing.space2,
          QCopySpacing.space4,
          0,
        ),
        padding: const EdgeInsets.all(QCopySpacing.space3),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: const BorderRadius.all(Radius.circular(QCopyRadius.md)),
        ),
        child: Row(
          children: [
            _leading(theme, entry, percent),
            const SizedBox(width: QCopySpacing.space3),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: QCopyTypographyCompact.titleMd,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: QCopySpacing.space1),
                  Text(
                    statusText,
                    style: TextStyle(
                      fontSize: QCopyTypographyCompact.bodySm,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (entry.status == SendEntryStatus.failed)
              TextButton(
                onPressed: () => onRetry(entry.id),
                child: Text(l10n.sendRetryAction),
              ),
          ],
        ),
      ),
    );
  }

  /// Ring with the percentage inside while a send is in flight; glyph for the
  /// parked / failed states (WeChat's file-card leading slot).
  Widget _leading(ThemeData theme, SendQueueEntry entry, int? percent) {
    if (entry.status != SendEntryStatus.active) {
      return Icon(
        entry.status == SendEntryStatus.queuedOffline
            ? Icons.cloud_queue
            : Icons.error_outline,
        size: QCopyCompactDimens.thumbSize * 0.5,
        color: entry.status == SendEntryStatus.queuedOffline
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.error,
      );
    }
    return SizedBox(
      width: QCopySpacing.space6,
      height: QCopySpacing.space6,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            key: Key('sending_progress_${entry.id}'),
            value: entry.fraction,
            strokeWidth: 3,
          ),
          if (percent != null)
            Text(
              '$percent%',
              style: const TextStyle(
                fontSize: QCopyTypographyCompact.caption,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }

  /// The card's second line: size + where the send stands right now.
  String _statusText(
    AppLocalizations l10n,
    SendQueueEntry entry,
    int? percent,
  ) {
    final size = entry.totalBytes == null
        ? null
        : humanizeByteCount(entry.totalBytes!);
    final state = switch (entry.status) {
      SendEntryStatus.active => '…',
      SendEntryStatus.queuedOffline => l10n.itemFileQueued,
      SendEntryStatus.failed => entry.errorCode ?? l10n.itemFileFailed,
    };
    return size == null ? state : '$size · $state';
  }
}
