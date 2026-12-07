/// The 传输队列 page (2026-12 size-limit iteration).
///
/// T-4 landed this as the /transfer-queue route target — a thin tracer slice
/// (title + empty state) so the rail tab is navigable end to end. T-5
/// elaborates it into the full 方案 A grouped list (待确认 / 上传中与排队 /
/// 失败 三组 + chips 过滤 + 行内与批量操作 + 阶段进度条).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:qcopy_app/features/queue/queue_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';

/// The transfer-queue surface (rail tab 传输队列).
class QueuePage extends ConsumerWidget {
  /// Creates the page.
  const QueuePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final controller = ref.watch(transferQueueControllerProvider);

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final isEmpty = controller.rows.isEmpty;
        return Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surface,
          body: Center(
            child: Column(
              key: const Key('queue_page'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 48,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  isEmpty ? l10n.queueEmptyTitle : l10n.shellTabQueue,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
