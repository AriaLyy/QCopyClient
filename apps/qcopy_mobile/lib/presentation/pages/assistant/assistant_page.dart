/// File assistant page (home) — T-31 full surface (UI design §3).
///
/// Composition: A12 missed-files banner + M-F06 connection strip + search
/// + filter chips + history list (pinned/recent sections, swipe-delete with
/// undo, long-press context menu, lazy-download badges, A10 staggered
/// entrance) + A4 sending partition + input bar (📎 multi-select + send).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/di/instant_read_providers.dart';
import 'package:qcopy_mobile/di/platform_providers.dart';
import 'package:qcopy_mobile/l10n/generated/app_localizations.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_providers.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_state.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/widgets/assistant_filter_chips.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/widgets/assistant_input_bar.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/widgets/assistant_item_tile.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/widgets/assistant_placeholders.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/widgets/assistant_search_bar.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/widgets/assistant_sending_section.dart';
import 'package:qcopy_mobile/presentation/routes.dart';
import 'package:qcopy_mobile/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_mobile/presentation/widgets/missed_files_banner.dart';
import 'package:qcopy_mobile/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_mobile/domain/seams/mobile_download_service.dart';
import 'package:qcopy_mobile/domain/usecases/send_clip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Home page of the app: the file assistant (route `/assistant`).
class AssistantPage extends ConsumerStatefulWidget {
  /// Constructs the page.
  const AssistantPage({super.key});

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends ConsumerState<AssistantPage> {
  final Set<String> _entranceHashes = {};
  int _lastHintSequence = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    // A10: watch the entrance hint and mark the hinted row for the
    // staggered animation (sequence-based, fires once per hint).
    ref.listen<InstantReadHint?>(instantReadHintProvider, (previous, next) {
      if (next == null || next.sequence == _lastHintSequence) return;
      _lastHintSequence = next.sequence;
      _entranceHashes.clear();
      _entranceHashes.add(next.item.dedupHash);
    });

    final asyncState = ref.watch(assistantNotifierProvider);
    final downloads =
        ref.watch(downloadStatesProvider).value ?? const <String, DownloadState>{};

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.assistantTitle),
        actions: [
          Semantics(
            label: l10n.assistantSettingsTooltip,
            button: true,
            child: IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: l10n.assistantSettingsTooltip,
              onPressed: () =>
                  Navigator.of(context).pushNamed(Routes.settings),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const MissedFilesBanner(),
          ConnectionStatusStrip(
            onRetry: () {
              // Session-level reconnect lands with the app-startup wiring
              // (T-37); pull-to-refresh below remains the manual fallback.
            },
            onRepair: () =>
                Navigator.of(context).pushNamed(Routes.pairing),
          ),
          const SizedBox(height: QCopySpacing.space2),
          AssistantSearchBar(
            onChanged: (q) =>
                ref.read(assistantNotifierProvider.notifier).search(q),
          ),
          const SizedBox(height: QCopySpacing.space2),
          asyncState.when(
            loading: () => const Expanded(child: AssistantSkeleton()),
            error: (error, _) => Expanded(
              child: AssistantErrorPlaceholder(
                onRetry: () => ref
                    .read(assistantNotifierProvider.notifier)
                    .reload(),
              ),
            ),
            data: (state) => Expanded(
              child: Column(
                children: [
                  AssistantFilterChips(
                    filter: state.filter,
                    pinnedCount: state.pinnedCount,
                    onSelected: (chip) => ref
                        .read(assistantNotifierProvider.notifier)
                        .applyFilter(chip),
                  ),
                  // A4 sending partition lives above the history sections so
                  // in-flight sends stay visible even with an empty cache.
                  AssistantSendingSection(
                    entries: state.sending,
                    onRetry: ref
                        .read(assistantNotifierProvider.notifier)
                        .retrySend,
                  ),
                  Expanded(child: _buildList(context, l10n, state, downloads)),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: AssistantInputBar(
        onSend: _sendText,
        onAttach: _attach,
      ),
    );
  }

  Widget _buildList(
    BuildContext context,
    AppLocalizations l10n,
    AssistantState state,
    Map<String, DownloadState> downloads,
  ) {
    final notifier = ref.read(assistantNotifierProvider.notifier);
    final hasQueryOrFilter = state.activeQuery.isNotEmpty ||
        state.filter != AssistantFilter.all;

    if (!state.hasVisibleItems) {
      if (hasQueryOrFilter) {
        return AssistantNoResultsPlaceholder(
          onClear: () {
            notifier.search('');
            notifier.applyFilter(AssistantFilter.all);
          },
        );
      }
      return const AssistantEmptyPlaceholder();
    }

    final children = <Widget>[
      if (state.visiblePinned.isNotEmpty)
        _sectionHeader(l10n.sectionPinned(state.visiblePinned.length)),
      for (final item in state.visiblePinned)
        _dismissible(context, l10n, item, downloads),
      if (state.visibleRecent.isNotEmpty)
        _sectionHeader(l10n.sectionRecent),
      for (final item in state.visibleRecent)
        _dismissible(context, l10n, item, downloads),
    ];

    return RefreshIndicator(
      onRefresh: () async {
        final messenger = ScaffoldMessenger.maybeOf(context);
        await notifier.refresh();
        if (!mounted) return;
        messenger?.showSnackBar(
          SnackBar(content: Text(l10n.syncedSnackbar)),
        );
      },
      child: ListView.builder(
        key: const Key('assistant_history_list'),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: children.length,
        itemBuilder: (context, index) => children[index],
      ),
    );
  }

  Widget _sectionHeader(String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QCopySpacing.space4,
        QCopySpacing.space2,
        QCopySpacing.space4,
        QCopySpacing.space1,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: QCopyTypographyMobile.titleSm,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _dismissible(
    BuildContext context,
    AppLocalizations l10n,
    RecentItem item,
    Map<String, DownloadState> downloads,
  ) {
    return Dismissible(
      key: Key('dismiss_${item.dedupHash}'),
      direction: DismissDirection.horizontal,
      dismissThresholds: const {
        DismissDirection.horizontal: QCopyMobileDimens.swipeDismissRatio,
      },
      background: Container(
        color: Theme.of(context).colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: QCopySpacing.space6),
        child: Icon(Icons.delete_outline,
            color: Theme.of(context).colorScheme.onErrorContainer),
      ),
      onDismissed: (_) => _delete(l10n, item),
      child: AssistantItemTile(
        item: item,
        animateEntrance: _entranceHashes.contains(item.dedupHash),
        entranceIndex: 0,
        downloadState: downloads[item.dedupHash],
        onCopy: () => _copy(l10n, item),
        onLongPress: () => _openMenu(l10n, item),
        onDownload: () => ref
            .read(mobileDownloadServiceProvider)
            .download(item),
        onCancelDownload: () => ref
            .read(mobileDownloadServiceProvider)
            .cancel(item),
        onRetryDownload: () => ref
            .read(mobileDownloadServiceProvider)
            .download(item),
      ),
    );
  }

  // -- Actions ------------------------------------------------------------------

  void _copy(AppLocalizations l10n, RecentItem item) {
    if (item.type != ClipItemType.text) return; // files: download badge only
    final payload = item.payload ?? '';
    if (payload.isEmpty) return;
    ref.read(clipboardProvider).writeText(payload);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.copiedSnackbar)),
    );
  }

  void _delete(AppLocalizations l10n, RecentItem item) {
    final notifier = ref.read(assistantNotifierProvider.notifier);
    unawaited(notifier.deleteItem(item));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.deletedSnackbar),
        duration: ref.read(assistantUndoWindowProvider),
        action: SnackBarAction(
          label: l10n.undoAction,
          onPressed: () => unawaited(notifier.undoDelete()),
        ),
      ),
    );
  }

  Future<void> _openMenu(AppLocalizations l10n, RecentItem item) {
    final notifier = ref.read(assistantNotifierProvider.notifier);
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: Icon(item.pinned ? Icons.push_pin : Icons.push_pin_outlined),
              title: Text(item.pinned ? l10n.itemUnpinAction : l10n.itemPinAction),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(notifier.togglePin(item));
              },
            ),
            if (item.type == ClipItemType.text)
              ListTile(
                leading: const Icon(Icons.content_copy),
                title: Text(l10n.itemCopyAction),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _copy(l10n, item);
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(l10n.itemDeleteAction),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _delete(l10n, item);
              },
            ),
            ListTile(
              leading: const Icon(Icons.close),
              title: Text(l10n.menuCancel),
              onTap: () => Navigator.of(sheetContext).pop(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendText(String text) async {
    final l10n = AppLocalizations.of(context)!;
    final result = await ref
        .read(assistantNotifierProvider.notifier)
        .sendText(text);
    if (!mounted) return;
    if (result.status == SendStatus.queuedOffline) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.sendQueuedSnackbar)),
      );
    }
  }

  Future<void> _attach() async {
    final files = await ref.read(filePickerProvider).pickMultiple();
    if (files.isEmpty || !mounted) return;
    unawaited(
        ref.read(assistantNotifierProvider.notifier).sendFiles(files));
  }
}
