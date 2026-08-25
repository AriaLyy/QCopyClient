/// T-31 A4 sending section: in-flight / queued / failed sends with retry.
library;

import 'package:flutter/material.dart';
import 'package:qcopy_mobile/domain/usecases/send_clip.dart' show SendStage;
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_state.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';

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
              fontSize: QCopyTypographyMobile.titleSm,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        for (final entry in entries) _row(context, l10n, theme, entry),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    SendQueueEntry entry,
  ) {
    return SizedBox(
      key: Key('sending_${entry.id}'),
      height: QCopyMobileDimens.listItemHeight,
      child: Row(
        children: [
          SizedBox(width: QCopySpacing.space4),
          switch (entry.status) {
            SendEntryStatus.active => const SizedBox(
                width: QCopySpacing.space5,
                height: QCopySpacing.space5,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            SendEntryStatus.queuedOffline => Icon(Icons.cloud_queue,
                color: theme.colorScheme.onSurfaceVariant),
            SendEntryStatus.failed => Icon(Icons.error_outline,
                color: theme.colorScheme.error),
          },
          SizedBox(width: QCopySpacing.space3),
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
                    fontSize: QCopyTypographyMobile.titleMd,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: QCopySpacing.space1),
                Text(
                  switch (entry.status) {
                    SendEntryStatus.active => switch (entry.stage) {
                        SendStage.hashing => '…',
                        SendStage.uploading => l10n.itemFileQueued,
                        SendStage.pushing => '…',
                        null => '…',
                      },
                    SendEntryStatus.queuedOffline => l10n.itemFileQueued,
                    SendEntryStatus.failed =>
                      entry.errorCode ?? l10n.itemFileFailed,
                  },
                  style: TextStyle(
                    fontSize: QCopyTypographyMobile.bodySm,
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
          SizedBox(width: QCopySpacing.space4),
        ],
      ),
    );
  }
}
