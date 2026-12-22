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

import 'package:qcopy_app/core/shell/mobile_shell.dart' show MobileLargeTitle;
import 'package:qcopy_app/core/shell/shell_mode.dart';
import 'package:qcopy_app/core/shell/shell_scope.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/usecases/transfer_queue.dart';
import 'package:qcopy_app/features/queue/queue_providers.dart';
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/domain/usecases/file_clip_kind.dart';
import 'package:qcopy_app/presentation/shared/glass/glass_chips.dart';
import 'package:qcopy_app/presentation/shared/widgets/glass_skeleton.dart'
    show
        GlassSkeletonBlock,
        GlassSkeletonLine,
        GlassSkeletonPulse,
        glassSkeletonInkOf;
import 'package:qcopy_app/presentation/shared/widgets/qcopy_filter_menu.dart'
    show QCopyFilterOption;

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

        // The persisted rows are still being read: an empty list here means
        // "not loaded", not "all caught up" — show the skeleton frame.
        if (!controller.isRestored) {
          return _buildLoading(context, l10n, theme);
        }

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

        // FR-3 mobile glass shell: one full-window scroll view (large title +
        // chip strip + groups) under the floating chrome.
        if (QCopyShellScope.modeOf(context) == QCopyShellMode.mobile) {
          return _buildMobile(
            context,
            l10n,
            pending: pending,
            active: active,
            failed: failed,
            total: rows.length,
          );
        }

        return Scaffold(
          // 液态玻璃 B (desktop shell bands): transparent so the aurora +
          // glass sheet show through; the phone band keeps its surface
          // (AC5 zero regression — modeOf degrades to none outside the shell).
          backgroundColor:
              QCopyShellScope.modeOf(context) != QCopyShellMode.none
                  ? Colors.transparent
                  : theme.colorScheme.surface,
          body: Column(
            key: const Key('queue_page'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                pendingCount: pending.length,
                onConfirmAll: pending.isEmpty
                    ? null
                    : () => controller.confirmAllPending(),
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
                        dot:
                            qcopyToneColor(QCopyTone.warning, theme.brightness),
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

  /// The FR-3 phone page (kit `.frame.mobile .qpg{padding:124px 14px 96px}`):
  /// large title, the count filter as the chip strip, then the three groups
  /// — all in one scroller that passes under the tab bar. The batch actions
  /// (全部确认 / 全部忽略) live in the 待确认 group head (kit `.qhead`).
  Widget _buildMobile(
    BuildContext context,
    AppLocalizations l10n, {
    required List<TransferQueueRow> pending,
    required List<TransferQueueRow> active,
    required List<TransferQueueRow> failed,
    required int total,
  }) {
    final theme = Theme.of(context);
    final controller = ref.read(transferQueueControllerProvider);
    final warn = qcopyToneColor(QCopyTone.warning, theme.brightness);

    return Scaffold(
      backgroundColor: Colors.transparent,
      // No bottom fade mask (the kit masks only the chat scroller on the
      // phone; a full-window ShaderMask is an offscreen pass of the whole
      // list every frame — 2026-12-19 滑动卡顿).
      body: CustomScrollView(
        key: const Key('queue_page'),
        slivers: [
          _mobileHeaderSliver(
            l10n,
            chips: [
              QCopyFilterOption(
                value: _QueueFilter.all,
                label: '${l10n.queueFilterAll} $total',
              ),
              QCopyFilterOption(
                value: _QueueFilter.pending,
                label: '${l10n.queueGroupPending} ${pending.length}',
              ),
              QCopyFilterOption(
                value: _QueueFilter.active,
                label: '${l10n.queueGroupActive} ${active.length}',
              ),
              QCopyFilterOption(
                value: _QueueFilter.failed,
                label: '${l10n.queueGroupFailed} ${failed.length}',
              ),
            ],
            keyFor: _chipKey,
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(
              horizontal: QCopyGlassDimens.mobileQueueSide,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                if (_shows(_QueueFilter.pending, pending))
                  ..._group(
                    context,
                    label: l10n.queueGroupPending,
                    dot: warn,
                    rows: pending,
                    // Kit `.qhead`: the batch actions ride the group head.
                    trailing: pending.isEmpty
                        ? null
                        : _BatchActions(controller: controller),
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
              ]),
            ),
          ),
          // Kit: 96px of clearance — the rows scroll under the tab bar.
          const SliverToBoxAdapter(
            child: SizedBox(height: QCopyGlassDimens.mobileContentBottom),
          ),
        ],
      ),
    );
  }

  Key _chipKey(_QueueFilter value) => switch (value) {
        _QueueFilter.all => const Key('queue_chip_all'),
        _QueueFilter.pending => const Key('queue_chip_pending'),
        _QueueFilter.active => const Key('queue_chip_active'),
        _QueueFilter.failed => const Key('queue_chip_failed'),
      };

  /// The page head of the phone queue — shared by the loaded page and the
  /// loading frame so nothing moves when the rows land: the large title at
  /// the kit's 124px / 14px inset, then the chip strip.
  Widget _mobileHeaderSliver(
    AppLocalizations l10n, {
    required List<QCopyFilterOption<_QueueFilter>> chips,
    Key Function(_QueueFilter value)? keyFor,
  }) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          QCopyGlassDimens.mobileQueueSide,
          QCopyGlassDimens.mobileQueueTop,
          QCopyGlassDimens.mobileQueueSide,
          0,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // With the chips below, the title's 12px ride on the chip cell
            // (48px touch target).
            MobileLargeTitle(l10n.shellTabQueue, bottomPadding: 0),
            GlassFilterChips<_QueueFilter>(
              options: chips,
              selected: _filter,
              onSelected: (f) => setState(() => _filter = f),
              keyFor: keyFor,
              topPadding: QCopyGlassDimens.mobileLargeTitlePadBottom +
                  QCopyGlassDimens.chipRowPadV,
              bottomPadding: QCopySpacing.space2,
            ),
          ],
        ),
      ),
    );
  }

  /// Kit: 96px of clearance under the rows — the list scrolls under the tab
  /// bar's glass.
  static const Widget _mobileClearanceSliver = SliverToBoxAdapter(
    child: SizedBox(height: QCopyGlassDimens.mobileContentBottom),
  );

  /// The page while the persisted rows are still being read: the SAME frame
  /// as the loaded page — large title, chip strip (bare labels: the counts
  /// are unknown until the rows land), `.qrow`-shaped placeholders under two
  /// group heads (04-UI设计 §4「骨架屏」).
  Widget _buildLoading(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    final mode = QCopyShellScope.modeOf(context);
    final unlabeled = <QCopyFilterOption<_QueueFilter>>[
      QCopyFilterOption(value: _QueueFilter.all, label: l10n.queueFilterAll),
      QCopyFilterOption(
        value: _QueueFilter.pending,
        label: l10n.queueGroupPending,
      ),
      QCopyFilterOption(
        value: _QueueFilter.active,
        label: l10n.queueGroupActive,
      ),
      QCopyFilterOption(
        value: _QueueFilter.failed,
        label: l10n.queueGroupFailed,
      ),
    ];
    // Enough rows to fill the tallest phone (≈914dp under the 124px page
    // head): the lists below are non-scrolling and clip what does not fit,
    // and the sliver only lays the visible rows out.
    final placeholders = <Widget>[
      _GroupHeadSkeleton(),
      for (var i = 0; i < 3; i++) _QueueRowSkeleton(index: i),
      _GroupHeadSkeleton(),
      // Enough rows to fill any window height (the directive: a skeleton
      // must cover the list's height, not stop at nine rows with a void
      // underneath); the ListView builds lazily so the extra count is free.
      for (var i = 3; i < 24; i++) _QueueRowSkeleton(index: i),
    ];

    if (mode == QCopyShellMode.mobile) {
      return Scaffold(
        key: const Key('queue_page_skeleton'),
        backgroundColor: Colors.transparent,
        body: GlassSkeletonPulse(
          child: (context, _) => CustomScrollView(
            key: const Key('queue_skeleton_scroll'),
            physics: const NeverScrollableScrollPhysics(),
            slivers: [
              _mobileHeaderSliver(l10n, chips: unlabeled, keyFor: _chipKey),
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: QCopyGlassDimens.mobileQueueSide,
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate(placeholders),
                ),
              ),
              _mobileClearanceSliver,
            ],
          ),
        ),
      );
    }

    // Every other band: the page title, a bar where the chip row will be,
    // then the placeholder rows.
    return Scaffold(
      key: const Key('queue_page_skeleton'),
      backgroundColor: mode == QCopyShellMode.none ? null : Colors.transparent,
      body: GlassSkeletonPulse(
        child: (context, _) => SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  QCopySpacing.space4,
                  QCopySpacing.space3,
                  QCopySpacing.space4,
                  0,
                ),
                child: Text(
                  l10n.shellTabQueue,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(
                  QCopySpacing.space4,
                  QCopySpacing.space2,
                  QCopySpacing.space4,
                  QCopySpacing.space2,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: GlassSkeletonBlock(
                    width: 260,
                    height: 28,
                    radius: QCopyRadius.sm,
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  key: const Key('queue_skeleton_rows'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: QCopySpacing.space4,
                  ),
                  physics: const NeverScrollableScrollPhysics(),
                  children: placeholders,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _group(
    BuildContext context, {
    required String label,
    required Color dot,
    required List<TransferQueueRow> rows,
    Widget? trailing,
  }) {
    return [
      _GroupHeader(label: label, dotColor: dot, trailing: trailing),
      for (final row in rows)
        _QueueRow(
          key: Key('queue_row_${row.transfer.id}'),
          row: row,
        ),
      const SizedBox(height: QCopySpacing.space3),
    ];
  }
}

/// The batch actions (AC-5 全部确认 / 全部忽略) in the 待确认 group head —
/// the FR-3 phone layout (kit `.qhead` right slot).
class _BatchActions extends StatelessWidget {
  const _BatchActions({required this.controller});

  final TransferQueueController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    ButtonStyle compact() => TextButton.styleFrom(
          minimumSize: const Size(0, 30),
          padding: const EdgeInsets.symmetric(
            horizontal: QCopySpacing.space2,
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          key: const Key('queue_batch_confirm_all'),
          onPressed: () => controller.confirmAllPending(),
          style: compact(),
          child: Text(l10n.queueBatchConfirmAll),
        ),
        const SizedBox(width: QCopySpacing.space1),
        TextButton(
          key: const Key('queue_batch_ignore_all'),
          onPressed: controller.ignoreAllPending,
          style: compact(),
          child: Text(l10n.queueBatchIgnoreAll),
        ),
        const SizedBox(width: QCopySpacing.space2),
      ],
    );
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
    // 液态玻璃 B: the selected chip wears the droplet wash (kit `--sel-bg`),
    // the idle chip stays a hairline ring on the glass sheet. Phone band
    // keeps the accentSoft/primary pair (AC5 zero regression).
    final glass = QCopyShellScope.modeOf(context) != QCopyShellMode.none;
    final selectedColor = glass
        ? (isLight
            ? QCopyGlassColors.dropletLight
            : QCopyGlassColors.dropletDark)
        : (isLight ? QCopyColors.accentSoftLight : QCopyColors.accentSoftDark);
    final idleBorder = glass
        ? (isLight ? QCopyGlassColors.hair2Light : QCopyGlassColors.hair2Dark)
        : scheme.outlineVariant;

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
                color: selected
                    ? (glass ? Colors.transparent : scheme.primary)
                    : idleBorder,
              ),
            ),
            child: Text(
              '$label $count',
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected
                    ? (glass ? scheme.onSurface : scheme.primary)
                    : scheme.onSurfaceVariant,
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

/// Group header: small label + status dot (方案 A mockup); on the FR-3
/// phone layout the 待确认 head also carries the batch actions (kit `.qhead`
/// is a space-between row).
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.label,
    required this.dotColor,
    this.trailing,
  });

  final String label;
  final Color dotColor;

  /// Right slot of the head (the batch actions on phone).
  final Widget? trailing;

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
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: QCopySpacing.space2),
            trailing!,
          ],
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
      QueuedTransferStatus.confirmed => row.phase == QueuePhase.queued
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

    // 液态玻璃 B: the row becomes the B-final `.qrow` — translucent card
    // wash + hairline ring, the 3px status bar inset 12px vertically (kit
    // `.qbar`). The phone band keeps the fluent-family material verbatim.
    final glass = QCopyShellScope.modeOf(context) != QCopyShellMode.none;

    // FR-3 phone layout (kit `.frame.mobile .qrow{flex-wrap:wrap;gap:10px}`
    // + `.qacts{margin-left:auto}`): the action buttons drop to their own
    // right-aligned line under the name; an action-less row stays 60px.
    final stacked = QCopyShellScope.modeOf(context) == QCopyShellMode.mobile &&
        transfer.status != QueuedTransferStatus.confirmed;
    final gap = stacked ? 10.0 : QCopySpacing.space3.toDouble();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: glass
            ? (isLight ? QCopyGlassColors.cardLight : QCopyGlassColors.cardDark)
            : scheme.surfaceContainerLow,
        shape: glass
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(QCopyRadius.lg),
                side: BorderSide(
                  color: isLight
                      ? QCopyGlassColors.hairLight
                      : QCopyGlassColors.hairDark,
                ),
              )
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(QCopyRadius.sm),
              ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            SizedBox(
              height: 60,
              child: Row(
                children: [
                  // 3px leading status bar (fluent family); on glass it is
                  // the inset rounded `.qbar`.
                  Container(
                    width: 3,
                    margin: EdgeInsets.symmetric(
                      vertical: glass ? QCopySpacing.space3 : 0,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor,
                      borderRadius:
                          glass ? BorderRadius.circular(QCopyRadius.xs) : null,
                    ),
                  ),
                  SizedBox(width: gap),
                  _TypeChip(path: transfer.path),
                  SizedBox(width: gap),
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
                  if (!stacked)
                    ..._actions(context, ref, controller, l10n, sourceMissing),
                  if (stacked) const SizedBox(width: 10),
                ],
              ),
            ),
            if (stacked)
              Padding(
                padding: const EdgeInsets.only(
                  left: QCopySpacing.space4,
                  bottom: QCopySpacing.space1,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    spacing: QCopySpacing.space1,
                    children:
                        _actions(context, ref, controller, l10n, sourceMissing),
                  ),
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
    final mobile = QCopyShellScope.modeOf(context) == QCopyShellMode.mobile;
    final body = Column(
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
    );
    return Scaffold(
      // Same glass rule as the populated queue: see the note in the page
      // build method.
      backgroundColor: mobile
          ? Colors.transparent
          : QCopyShellScope.modeOf(context) != QCopyShellMode.none
              ? Colors.transparent
              : theme.colorScheme.surface,
      // FR-3 phone layout: the page keeps its large title and the state
      // sits between the chrome zones instead of the window centre.
      body: mobile
          ? Padding(
              padding: const EdgeInsets.only(
                bottom: QCopyGlassDimens.mobileContentBottom,
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      QCopyGlassDimens.mobileQueueSide,
                      QCopyGlassDimens.mobileContentTop,
                      QCopyGlassDimens.mobileQueueSide,
                      0,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: MobileLargeTitle(l10n.shellTabQueue),
                    ),
                  ),
                  Expanded(child: Center(child: body)),
                ],
              ),
            )
          : Center(child: body),
    );
  }
}

/// Group-head placeholder (kit `.qhead`): the status dot and a short bar
/// where the label goes.
class _GroupHeadSkeleton extends StatelessWidget {
  const _GroupHeadSkeleton();

  @override
  Widget build(BuildContext context) {
    final ink = glassSkeletonInkOf(context);
    return Padding(
      key: const Key('queue_skeleton_group_head'),
      padding: const EdgeInsets.symmetric(vertical: QCopySpacing.space2),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
          ),
          const SizedBox(width: QCopySpacing.space2),
          const GlassSkeletonBlock(width: 92, height: 10),
        ],
      ),
    );
  }
}

/// Row placeholder mirroring [_QueueRow] (kit `.qrow`): the 60px card with
/// its hairline ring, the 3px status bar, the 38px type chip and the two
/// text bars — so the real rows land on an identical frame. [index] varies
/// the name width for a natural rhythm.
class _QueueRowSkeleton extends StatelessWidget {
  const _QueueRowSkeleton({required this.index});

  final int index;

  static const List<double> _nameWidths = [0.5, 0.68, 0.4];

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    final radius = BorderRadius.circular(QCopyRadius.lg);
    return Padding(
      key: ValueKey('queue_skeleton_row_$index'),
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Container(
        height: 60,
        decoration: BoxDecoration(
          borderRadius: radius,
          color: light ? QCopyGlassColors.cardLight : QCopyGlassColors.cardDark,
          border: Border.all(
            color:
                light ? QCopyGlassColors.hairLight : QCopyGlassColors.hairDark,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 3,
              margin: const EdgeInsets.symmetric(vertical: QCopySpacing.space3),
              decoration: BoxDecoration(
                color: glassSkeletonInkOf(context),
                borderRadius: BorderRadius.circular(QCopyRadius.xs),
              ),
            ),
            const SizedBox(width: QCopySpacing.space3),
            const GlassSkeletonBlock(
              width: 38,
              height: 38,
              radius: QCopyGlassColors.typeTokenRadius,
            ),
            const SizedBox(width: QCopySpacing.space3),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GlassSkeletonLine(
                    widthFactor: _nameWidths[index % _nameWidths.length],
                    height: 12,
                    radius: 4,
                  ),
                  const SizedBox(height: 6),
                  const GlassSkeletonLine(
                      widthFactor: 0.3, height: 10, radius: 4),
                ],
              ),
            ),
            const SizedBox(width: QCopySpacing.space4),
          ],
        ),
      ),
    );
  }
}
