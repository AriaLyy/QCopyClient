/// The 传输队列 page — 方案 A 分态紧凑列表 (2026-12 size-limit iteration,
/// A2A T-5 / PRD §6 方案 A).
///
/// Three groups (待确认 / 上传中与排队 / 失败) with count filter chips,
/// per-row actions (确认上传/忽略 · 重试/移除), batch actions in the header
/// (全部确认/全部忽略), stage-state progress (ARCH-A-2: 哈希中/上传中/推送中
/// + indeterminate bottom bar — never a fabricated percentage) and the empty
/// state with the current-threshold hint (AC-19).
///
/// Rendering rules (方案 A mockup + Neutral Transit tokens, no ad-hoc
/// colors): rows follow the fluent family — a 3px leading status bar
/// (pending=warning, uploading=brand, queued=borderStrong, failed=danger),
/// a 38px file-type chip with the shared `fileKind` palette, and 30px action
/// buttons. A pending row whose source file vanished shows the missing hint
/// and a disabled confirm button; ignore stays available (AC-16).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/domain/usecases/file_clip_kind.dart';

/// Which rows the list currently shows (AC-13 chips).
enum _QueueFilter { all, pending, active, failed }

/// The transfer-queue surface (rail tab 传输队列).
class QueuePage extends ConsumerStatefulWidget {
  /// Creates the page.
  const QueuePage({super.key});

  @override
  ConsumerState<QueuePage> createState() => _QueuePageState();
}

class _QueuePageState extends ConsumerState<QueuePage> {
  _QueueFilter _filter = _QueueFilter.all;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final controller = ref.watch(transferQueueControllerProvider);

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final rows = controller.rows;

        if (rows.isEmpty) {
          return _EmptyState(limitMb: ref.watch(syncSizeLimitMbProvider));
        }

        final pending = rows
            .where((r) => r.transfer.status == QueuedTransferStatus.pending)
            .toList();
        final active = rows
            .where((r) => r.transfer.status == QueuedTransferStatus.confirmed)
            .toList();
        final failed = rows
            .where((r) => r.transfer.status == QueuedTransferStatus.failed)
            .toList();

        return Scaffold(
          // Liquid-glass B (T-5): transparent — the shell panel is the
          // surface.
          backgroundColor: Colors.transparent,
          body: Column(
            key: const Key('queue_page'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                pendingCount: pending.length,
                onConfirmAll:
                    pending.isEmpty ? null : () => controller.confirmAllPending(),
                onIgnoreAll:
                    pending.isEmpty ? null : controller.ignoreAllPending,
              ),
              _FilterChips(
                filter: _filter,
                onSelect: (f) => setState(() => _filter = f),
                total: rows.length,
                pending: pending.length,
                active: active.length,
                failed: failed.length,
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: QCopySpacing.space4,
                    vertical: QCopySpacing.space2,
                  ),
                  children: [
                    if (_shows(_QueueFilter.pending, pending))
                      ..._group(
                        context,
                        label: l10n.queueGroupPending,
                        dot: qcopyToneColor(QCopyTone.warning, theme.brightness),
                        rows: pending,
                      ),
                    if (_shows(_QueueFilter.active, active))
                      ..._group(
                        context,
                        label: l10n.queueGroupActive,
                        dot: theme.colorScheme.primary,
                        rows: active,
                      ),
                    if (_shows(_QueueFilter.failed, failed))
                      ..._group(
                        context,
                        label: l10n.queueGroupFailed,
                        dot: qcopyToneColor(QCopyTone.danger, theme.brightness),
                        rows: failed,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  bool _shows(_QueueFilter group, List<TransferQueueRow> rows) {
    if (rows.isEmpty) return false;
    return switch (_filter) {
      _QueueFilter.all => true,
      _QueueFilter.pending => group == _QueueFilter.pending,
      _QueueFilter.active => group == _QueueFilter.active,
      _QueueFilter.failed => group == _QueueFilter.failed,
    };
  }

  List<Widget> _group(
    BuildContext context, {
    required String label,
    required Color dot,
    required List<TransferQueueRow> rows,
  }) {
    return [
      _GroupHeader(label: label, dotColor: dot),
      for (final row in rows)
        _QueueRow(
          key: Key('queue_row_${row.transfer.id}'),
          row: row,
        ),
      const SizedBox(height: QCopySpacing.space3),
    ];
  }
}

/// Header: page title + batch actions (AC-5 全部确认/全部忽略). Batch
/// actions appear only while pending rows exist.
class _Header extends StatelessWidget {
  const _Header({
    required this.pendingCount,
    this.onConfirmAll,
    this.onIgnoreAll,
  });

  final int pendingCount;
  final Future<void> Function()? onConfirmAll;
  final Future<void> Function()? onIgnoreAll;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space4,
        QCopySpacing.space3,
        QCopySpacing.space4,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.shellTabQueue,
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (pendingCount > 0) ...[
            TextButton(
              key: const Key('queue_batch_confirm_all'),
              onPressed: onConfirmAll,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(
                  horizontal: QCopySpacing.space2,
                ),
              ),
              child: Text(l10n.queueBatchConfirmAll),
            ),
            const SizedBox(width: QCopySpacing.space1),
            TextButton(
              key: const Key('queue_batch_ignore_all'),
              onPressed: onIgnoreAll,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(
                  horizontal: QCopySpacing.space2,
                ),
              ),
              child: Text(l10n.queueBatchIgnoreAll),
            ),
          ],
        ],
      ),
    );
  }
}

/// Filter chips (28px, selected = accentSoft wash) with live counts.
class _FilterChips extends StatelessWidget {
  const _FilterChips({
    required this.filter,
    required this.onSelect,
    required this.total,
    required this.pending,
    required this.active,
    required this.failed,
  });

  final _QueueFilter filter;
  final ValueChanged<_QueueFilter> onSelect;
  final int total;
  final int pending;
  final int active;
  final int failed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final selectedColor = isLight
        ? QCopyColors.accentSoftLight
        : QCopyColors.accentSoftDark;

    Widget chip({
      required Key key,
      required _QueueFilter value,
      required String label,
      required int count,
    }) {
      final selected = filter == value;
      return Padding(
        padding: const EdgeInsets.only(right: QCopySpacing.space2),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(QCopyRadius.sm),
          onTap: () => onSelect(value),
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(
              horizontal: QCopySpacing.space2,
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? selectedColor : Colors.transparent,
              borderRadius: BorderRadius.circular(QCopyRadius.sm),
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
              ),
            ),
            child: Text(
              '$label $count',
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space4,
        QCopySpacing.space2,
        QCopySpacing.space4,
        0,
      ),
      child: Row(
        children: [
          chip(
            key: const Key('queue_chip_all'),
            value: _QueueFilter.all,
            label: l10n.queueFilterAll,
            count: total,
          ),
          chip(
            key: const Key('queue_chip_pending'),
            value: _QueueFilter.pending,
            label: l10n.queueGroupPending,
            count: pending,
          ),
          chip(
            key: const Key('queue_chip_active'),
            value: _QueueFilter.active,
            label: l10n.queueGroupActive,
            count: active,
          ),
          chip(
            key: const Key('queue_chip_failed'),
            value: _QueueFilter.failed,
            label: l10n.queueGroupFailed,
            count: failed,
          ),
        ],
      ),
    );
  }
}

/// Group header: small label + status dot (方案 A mockup).
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label, required this.dotColor});

  final String label;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: QCopySpacing.space2),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: QCopySpacing.space2),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// One queue row (fluent family): 3px status bar + 38px type chip +
/// name/size/phase + row actions.
class _QueueRow extends ConsumerWidget {
  const _QueueRow({required super.key, required this.row});

  final TransferQueueRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final controller = ref.watch(transferQueueControllerProvider);
    final transfer = row.transfer;
    final isLight = theme.brightness == Brightness.light;

    final statusColor = switch (transfer.status) {
      QueuedTransferStatus.pending =>
        qcopyToneColor(QCopyTone.warning, theme.brightness),
      QueuedTransferStatus.failed =>
        qcopyToneColor(QCopyTone.danger, theme.brightness),
      QueuedTransferStatus.confirmed =>
        row.phase == QueuePhase.queued
            ? (isLight
                ? QCopyColors.borderStrongLight
                : QCopyColors.borderStrongDark)
            : scheme.primary,
    };

    final phaseLabel = switch (row.phase) {
      QueuePhase.hashing => l10n.queuePhaseHashing,
      QueuePhase.uploading => l10n.queuePhaseUploading,
      QueuePhase.pushing => l10n.queuePhasePushing,
      QueuePhase.queued => l10n.queuePhaseQueued,
      QueuePhase.idle => null,
    };

    // AC-16: a pending row whose source file vanished can no longer be
    // confirmed — disable the primary action and say why; ignore stays on.
    final sourceMissing = transfer.status == QueuedTransferStatus.pending &&
        !File(transfer.path).existsSync();

    final secondary = StringBuffer(_formatSize(transfer.sizeBytes));
    if (phaseLabel != null) {
      secondary.write(' · $phaseLabel');
    } else if (sourceMissing) {
      secondary.write(' · ${l10n.queueMissingSource}');
    } else if (transfer.failCode != null) {
      secondary.write(' · ${transfer.failCode}');
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            SizedBox(
              height: 60,
              child: Row(
                children: [
                  // 3px leading status bar (fluent family).
                  Container(width: 3, color: statusColor),
                  const SizedBox(width: QCopySpacing.space3),
                  _TypeChip(path: transfer.path),
                  const SizedBox(width: QCopySpacing.space3),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          transfer.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          secondary.toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: sourceMissing
                                ? qcopyToneColor(
                                    QCopyTone.warning, theme.brightness)
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ..._actions(context, ref, controller, l10n, sourceMissing),
                ],
              ),
            ),
            // ARCH-A-2: stage-state progress — indeterminate bottom bar while
            // a send is in flight; never a percentage.
            if (row.phase == QueuePhase.hashing ||
                row.phase == QueuePhase.uploading ||
                row.phase == QueuePhase.pushing)
              SizedBox(
                key: const Key('queue_row_progress'),
                height: 3,
                child: LinearProgressIndicator(
                  backgroundColor: Colors.transparent,
                  color: scheme.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _actions(
    BuildContext context,
    WidgetRef ref,
    TransferQueueController controller,
    AppLocalizations l10n,
    bool sourceMissing,
  ) {
    final transfer = row.transfer;
    ButtonStyle compact() => TextButton.styleFrom(
          minimumSize: const Size(0, 30),
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space2,
          ),
        );

    return switch (transfer.status) {
      QueuedTransferStatus.pending => [
          TextButton(
            key: Key('queue_ignore_${transfer.id}'),
            onPressed: () => controller.ignore(transfer.id),
            style: compact(),
            child: Text(l10n.queueActionIgnore),
          ),
          const SizedBox(width: QCopySpacing.space1),
          TextButton(
            key: Key('queue_confirm_${transfer.id}'),
            onPressed:
                sourceMissing ? null : () => controller.confirm(transfer.id),
            style: compact(),
            child: Text(l10n.queueActionConfirm),
          ),
          const SizedBox(width: QCopySpacing.space2),
        ],
      QueuedTransferStatus.confirmed => const [],
      QueuedTransferStatus.failed => [
          TextButton(
            key: Key('queue_remove_${transfer.id}'),
            onPressed: () => controller.ignore(transfer.id),
            style: compact(),
            child: Text(l10n.queueActionRemove),
          ),
          const SizedBox(width: QCopySpacing.space1),
          TextButton(
            key: Key('queue_retry_${transfer.id}'),
            onPressed: () => controller.retry(transfer.id),
            style: compact(),
            child: Text(l10n.queueActionRetry),
          ),
          const SizedBox(width: QCopySpacing.space2),
        ],
    };
  }

  static String _formatSize(int bytes) {
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
}

/// 38px file-type chip with the shared `fileKind` palette (方案 A mockup).
class _TypeChip extends StatelessWidget {
  const _TypeChip({required this.path});

  final String path;

  static FileClipKind _kindOf(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.webp')) {
      return FileClipKind.image;
    }
    if (lower.endsWith('.zip') ||
        lower.endsWith('.7z') ||
        lower.endsWith('.rar') ||
        lower.endsWith('.tar') ||
        lower.endsWith('.gz')) {
      return FileClipKind.archive;
    }
    if (lower.endsWith('.doc') ||
        lower.endsWith('.docx') ||
        lower.endsWith('.pdf') ||
        lower.endsWith('.txt') ||
        lower.endsWith('.md')) {
      return FileClipKind.document;
    }
    return FileClipKind.other;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kind = _kindOf(path);
    final color = QCopyColors.fileKind(theme.brightness, kind);
    final icon = switch (kind) {
      FileClipKind.document => Icons.description_outlined,
      FileClipKind.image => Icons.image_outlined,
      FileClipKind.archive => Icons.folder_zip_outlined,
      FileClipKind.other => Icons.insert_drive_file_outlined,
    };
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(QCopyRadius.sm),
      ),
      child: Icon(icon, size: 20, color: color),
    );
  }
}

/// Empty state (AC-19): check glyph + 队列已全部处理完毕 + current-threshold
/// hint. No group headers, no chips, no residue.
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.limitMb});

  final int limitMb;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Scaffold(
      // Liquid-glass B (T-5): transparent — the shell panel is the surface.
      backgroundColor: Colors.transparent,
      body: Center(
        child: Column(
          key: const Key('queue_page'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_outline,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: QCopySpacing.space3),
            Text(
              l10n.queueEmptyTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: QCopySpacing.space1),
            Text(
              l10n.queueEmptyHint(limitMb),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
