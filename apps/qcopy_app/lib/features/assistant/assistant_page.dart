/// File assistant page (home) — chat-style surface (2026-10 redesign,
/// Microsoft-Edge-Drop-like).
///
/// Composition: A12 missed-files banner + the message STREAM (each history
/// item renders as a chat bubble: this device's sends right-aligned in the
/// primary container colour, other devices' items left-aligned in
/// surfaceVariant; swipe-delete with undo, long-press / right-click context
/// menu, lazy-download badges, entrance fade on fresh messages, AC-T34-2
/// notification-tap focus) + the A4 sending partition pinned above the
/// composer + the chat composer (text field + "+" send-entry sheet + send).
///
/// Search and filter moved into the AppBar (chat redesign): the search icon
/// opens the SmartDialog search popup, the filter icon opens the type-filter
/// dropdown — both keep the same notifier state, only the placement changed.
/// The M-F06 connection state no longer takes its own row; the TitleBar
/// leading slot carries the [ConnectionStatusDot].
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart' show openClipProvider;
import 'package:qcopy_app/l10n/generated/app_localizations.dart';
import 'package:qcopy_app/features/assistant/assistant_providers.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_chat_bubble.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_sending_section.dart'
    show AssistantSendingSection;
import 'package:qcopy_app/features/assistant/widgets/assistant_filter_dropdown.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_input_bar.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_placeholders.dart';
import 'package:qcopy_app/features/assistant/widgets/assistant_search_dialog.dart';
import 'package:qcopy_app/core/router/routes.dart';
import 'package:qcopy_app/presentation/shared/connection_status_strip.dart';
import 'package:qcopy_app/presentation/shared/widgets/missed_files_banner.dart';
import 'package:qcopy_app/core/theme/qcopy_style_profile.dart';
import 'package:qcopy_app/core/theme/qcopy_ui_tokens.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Home page of the app: the chat-style file assistant (route `/assistant`).
class AssistantPage extends ConsumerStatefulWidget {
  /// Constructs the page.
  const AssistantPage({super.key});

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends ConsumerState<AssistantPage> {
  // -- Entrance fade for freshly arrived messages (A10 chat equivalent) -------

  bool _streamPrimed = false;
  Set<String> _knownHashes = {};
  Set<String> _freshHashes = {};

  // -- Notification-tap focus (AC-T34-2: 跳文件助手并定位) --------------------

  /// Bubble identity (GlobalKey per dedup hash) so the located bubble can
  /// be scrolled into view; pruned against the visible items each build.
  final Map<String, GlobalKey> _rowKeys = {};

  /// The bubble currently holding the focus pulse (null = none).
  String? _activeFocusHash;

  /// How long the located bubble stays highlighted before the pulse fades
  /// and the focus key resets (the bubble's own copy pulse runs 700ms; the
  /// focus window is longer so the target is unmistakable).
  static const Duration _focusWindow = Duration(milliseconds: 1500);

  Timer? _focusResetTimer;

  /// Completers of in-flight [_downloadThenSaveAs] waits; released (false)
  /// on dispose so a never-settling download can't strand the future.
  final Set<Completer<bool>> _saveAsWaiters = {};

  @override
  void dispose() {
    _focusResetTimer?.cancel();
    // Release any save-as waiters whose download never reached a terminal
    // state — a disposed page must not keep futures suspended.
    for (final waiter in _saveAsWaiters) {
      if (!waiter.isCompleted) waiter.complete(false);
    }
    _saveAsWaiters.clear();
    _rowKeys.clear();
    super.dispose();
  }

  /// Consumes [assistantFocusKeyProvider]: matches it against the loaded
  /// items, scrolls the match into view and pulses it for [_focusWindow],
  /// then resets the provider so a later identical tap re-triggers.
  ///
  /// Reached both via build (cold path — the router set the key before the
  /// page was pushed, so no change fires after listen-registration) and via
  /// ref.listen (page already open, foreground tap). A key with no match
  /// stays pending until the data arrives or the window clears it.
  void _consumeFocus(String? key) {
    if (key == null || key.isEmpty) return;
    if (_activeFocusHash != null) return;
    final items = ref.read(assistantNotifierProvider).valueOrNull?.items;
    if (items == null) return;
    String? hash;
    for (final item in items) {
      if (item.dedupHash == key || item.payload == key) {
        hash = item.dedupHash;
        break;
      }
    }
    if (hash == null) return;
    _activeFocusHash = hash;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {}); // reveal the highlight
      final rowContext = _rowKeys[hash]?.currentContext;
      if (rowContext != null) {
        unawaited(Scrollable.ensureVisible(
          rowContext,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ));
      }
      _focusResetTimer?.cancel();
      _focusResetTimer = Timer(_focusWindow, () {
        if (!mounted) return;
        setState(() => _activeFocusHash = null);
        ref.read(assistantFocusKeyProvider.notifier).state = null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    // AC-T34-2: consume the tap router's locator (both orders — see
    // [_consumeFocus]).
    final focusKey = ref.watch(assistantFocusKeyProvider);
    ref.listen<String?>(assistantFocusKeyProvider, (_, next) {
      _consumeFocus(next);
    });

    final asyncState = ref.watch(assistantNotifierProvider);
    final assistantData = asyncState.valueOrNull;
    final downloads = ref.watch(downloadStatesProvider).value ??
        const <String, DownloadState>{};

    // Chat alignment rule input: THIS device's id; null while unpaired /
    // not loaded → every bubble degrades to "other device" (left).
    final myDeviceId = ref.watch(myDeviceIdProvider);

    _consumeFocus(focusKey);
    return QCopyStyleScope.fluent(
      child: Scaffold(
        appBar: AppBar(
          // Chat redesign: the TitleBar carries no app wordmark — the
          // connection state is the dot in the leading slot.
          leading: ConnectionStatusDot(
            onRetry: () {
              // Session-level reconnect lands with the app-startup wiring
              // (T-37); pull-to-refresh below remains the manual fallback.
            },
            onRepair: () =>
                Navigator.of(context).pushNamed(pairingEntryRoute()),
          ),
          actions: [
            Semantics(
              label: l10n.assistantSearchTooltip,
              button: true,
              child: IconButton(
                key: const Key('assistant_search_toggle'),
                icon: const Icon(Icons.search),
                tooltip: l10n.assistantSearchTooltip,
                onPressed: _openSearchDialog,
              ),
            ),
            AssistantFilterDropdown(
              filter: assistantData?.filter ?? AssistantFilter.all,
              onSelected: (next) {
                final current =
                    ref.read(assistantNotifierProvider).valueOrNull?.filter;
                if (current != null && next != current) {
                  ref
                      .read(assistantNotifierProvider.notifier)
                      .applyFilter(next);
                }
              },
            ),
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
            asyncState.when(
              loading: () => const Expanded(child: AssistantSkeleton()),
              error: (error, _) => Expanded(
                child: AssistantErrorPlaceholder(
                  onRetry: () =>
                      ref.read(assistantNotifierProvider.notifier).reload(),
                ),
              ),
              data: (state) => Expanded(
                child:
                    _buildStream(context, l10n, state, myDeviceId, downloads),
              ),
            ),
          ],
        ),
        // A4 sending partition pinned above the composer so in-flight sends
        // stay visible even with an empty cache (chat "sending…" position).
        // AnimatedSize: the partition grows/shrinks with every send — animating
        // it keeps the composer from jumping (the reported send "flash").
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              alignment: Alignment.bottomCenter,
              child: assistantData == null
                  ? const SizedBox(width: double.infinity)
                  : AssistantSendingSection(
                      entries: assistantData.sending,
                      onRetry: ref
                          .read(assistantNotifierProvider.notifier)
                          .retrySend,
                    ),
            ),
            AssistantInputBar(
              onSend: _sendText,
              onSendImages: _sendImages,
              onSendFiles: _sendFiles,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStream(
    BuildContext context,
    AppLocalizations l10n,
    AssistantState state,
    String? myDeviceId,
    Map<String, DownloadState> downloads,
  ) {
    final notifier = ref.read(assistantNotifierProvider.notifier);
    final hasQueryOrFilter =
        state.activeQuery.isNotEmpty || state.filter != AssistantFilter.all;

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

    // Entrance fade: bubbles that arrived after the initial stream load
    // (send echo / receive) fade in; the primed population never re-animates.
    final liveHashes = <String>{
      for (final item in state.visiblePinned) item.dedupHash,
      for (final item in state.visibleRecent) item.dedupHash,
    };
    if (!_streamPrimed) {
      _streamPrimed = true;
      _knownHashes = liveHashes;
      _freshHashes = const {};
    } else {
      _freshHashes = liveHashes.difference(_knownHashes);
      _knownHashes = liveHashes;
    }

    // Focus bubbles live as long as their items do (GlobalKey hygiene).
    _rowKeys.removeWhere((hash, _) => !liveHashes.contains(hash));

    // Chat order: pinned items keep their conversation position; merged
    // newest-first (state order) rendered in a REVERSE list so index 0 is
    // the bottom — the stream opens scrolled to the latest message, exactly
    // like a chat transcript.
    final merged = <RecentItem>[
      ...state.visiblePinned,
      ...state.visibleRecent,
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
        reverse: true,
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: merged.length,
        itemBuilder: (context, index) =>
            _dismissible(context, l10n, merged[index], myDeviceId, downloads),
      ),
    );
  }

  Widget _dismissible(
    BuildContext context,
    AppLocalizations l10n,
    RecentItem item,
    String? myDeviceId,
    Map<String, DownloadState> downloads,
  ) {
    final rowKey = _rowKeys.putIfAbsent(item.dedupHash, GlobalKey.new);
    // Image preview (thumbnail / inline payload / own send), null when the
    // clip has none — the bubble degrades to its glyph placeholder.
    final preview = ref.watch(previewBytesProvider(item.dedupHash)).valueOrNull;
    return Dismissible(
      key: Key('dismiss_${item.dedupHash}'),
      direction: DismissDirection.horizontal,
      dismissThresholds: const {
        DismissDirection.horizontal: QCopyCompactDimens.swipeDismissRatio,
      },
      background: Container(
        color: Theme.of(context).colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: QCopySpacing.space6),
        child: Icon(Icons.delete_outline,
            color: Theme.of(context).colorScheme.onErrorContainer),
      ),
      secondaryBackground: Container(
        color: Theme.of(context).colorScheme.errorContainer,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: QCopySpacing.space6),
        child: Icon(Icons.delete_outline,
            color: Theme.of(context).colorScheme.onErrorContainer),
      ),
      onDismissed: (_) => _delete(l10n, item),
      child: AssistantChatBubble(
        key: rowKey,
        item: item,
        isMine: myDeviceId != null && item.sourceDevice == myDeviceId,
        animateEntrance: _freshHashes.contains(item.dedupHash),
        highlighted: _activeFocusHash == item.dedupHash,
        downloadState: downloads[item.dedupHash],
        previewBytes: preview,
        onCopy: () => _copy(l10n, item),
        onOpen: () => _openItem(item, preview),
        onLongPress: () => _openMenu(l10n, item),
        onDownload: () => unawaited(_downloadThenSaveAs(item)),
        onCancelDownload: () =>
            ref.read(mobileDownloadServiceProvider).cancel(item),
        onRetryDownload: () =>
            ref.read(mobileDownloadServiceProvider).download(item),
      ),
    );
  }

  // -- Actions ------------------------------------------------------------------

  /// Opens the SmartDialog search popup above the transcript.
  ///
  /// Dismissal clears the active query: the field is gone with the dialog, so
  /// a filter nobody can see would leave the stream looking empty.
  Future<void> _openSearchDialog() {
    final notifier = ref.read(assistantNotifierProvider.notifier);
    return SmartDialog.show(
      alignment: Alignment.topCenter,
      onDismiss: () => notifier.search(''),
      builder: (context) => AssistantSearchDialog(
        onChanged: notifier.search,
      ),
    );
  }

  /// Save/open name of [item]: the real filename for file clips (whose
  /// payload is metadata JSON), the hash when nothing name-like came through.
  String _displayName(RecentItem item) {
    final label = clipDisplayLabel(item);
    return label.isEmpty ? item.dedupHash : label;
  }

  void _copy(AppLocalizations l10n, RecentItem item) {
    // Text only — image / file bubbles route to [_openItem] instead (the
    // system clipboard is text-only, A-ARCH-4).
    final payload = item.payload ?? '';
    if (item.type != ClipItemType.text || payload.isEmpty) return;
    ref.read(clipboardProvider).writeText(payload);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.copiedSnackbar)),
    );
  }

  /// 点击文件 / 图片 → 系统默认程序打开（一次点击完成，无需二次操作）。
  ///
  /// Inline content (image previews) opens straight from the local cache; a
  /// file that was never downloaded is fetched first and opens the moment it
  /// lands. Failures are reported, never faked into success.
  Future<void> _openItem(RecentItem item, List<int>? preview) async {
    final l10n = AppLocalizations.of(context)!;
    final name = _displayName(item);
    if (preview != null && preview.isNotEmpty) {
      final ok =
          await ref.read(openClipProvider).openBytes(preview, filename: name);
      if (!ok) _showOpenFailed(l10n);
      return;
    }
    final path = await ref.read(mobileDownloadServiceProvider).localPath(item);
    if (path != null) {
      // Already on disk: open it — a refused launch is reported, never
      // retried through the network.
      final ok =
          await ref.read(openClipProvider).openLocalFile(path, filename: name);
      if (!ok) _showOpenFailed(l10n);
      return;
    }
    // Not local yet: download it, then open on arrival (single tap).
    unawaited(_downloadThenOpen(item, name));
  }

  /// Streams one download to its terminal state, then opens the file.
  Future<void> _downloadThenOpen(RecentItem item, String name) async {
    final service = ref.read(mobileDownloadServiceProvider);
    final settled = Completer<bool>();
    final sub = service.states.listen((state) {
      if (state.key != item.dedupHash || settled.isCompleted) return;
      if (state.status == DownloadStatus.done) settled.complete(true);
      if (state.status == DownloadStatus.failed) settled.complete(false);
    });
    try {
      await service.download(item);
      final arrived = await settled.future.timeout(
        const Duration(minutes: 10),
        onTimeout: () => false,
      );
      final path = arrived ? await service.localPath(item) : null;
      final ok = path == null
          ? false
          : await ref
              .read(openClipProvider)
              .openLocalFile(path, filename: name);
      if (!ok && mounted) _showOpenFailed(AppLocalizations.of(context)!);
    } on Object {
      if (mounted) _showOpenFailed(AppLocalizations.of(context)!);
    } finally {
      await sub.cancel();
    }
  }

  /// Streams one download to its terminal state, then offers the verified
  /// file through the system save dialog (2026-10: 下载 = 选保存位置).
  /// A dialog cancel leaves the cache copy in place (tap-open keeps
  /// working); a failed transfer rides the card's own retry state.
  Future<void> _downloadThenSaveAs(RecentItem item) async {
    final service = ref.read(mobileDownloadServiceProvider);
    final settled = Completer<bool>();
    _saveAsWaiters.add(settled);
    final sub = service.states.listen((state) {
      if (state.key != item.dedupHash || settled.isCompleted) return;
      if (state.status == DownloadStatus.done) settled.complete(true);
      if (state.status == DownloadStatus.failed) settled.complete(false);
    });
    try {
      await service.download(item);
      final arrived = await settled.future;
      if (!arrived || !mounted) return;
      final path = await service.localPath(item);
      if (path == null || !mounted) return;
      final name = _displayName(item);
      final saved = await ref
          .read(filePickerProvider)
          .saveFileAs(fileName: name, sourcePath: path);
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.fileSavedTo(name)),
          ),
        );
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.fileSaveFailedSnackbar),
          ),
        );
      }
    } finally {
      _saveAsWaiters.remove(settled);
      await sub.cancel();
    }
  }

  void _showOpenFailed(AppLocalizations l10n) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.openFailedSnackbar)),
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
              leading:
                  Icon(item.pinned ? Icons.push_pin : Icons.push_pin_outlined),
              title:
                  Text(item.pinned ? l10n.itemUnpinAction : l10n.itemPinAction),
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
    final result =
        await ref.read(assistantNotifierProvider.notifier).sendText(text);
    if (!mounted) return;
    if (result.status == SendStatus.queuedOffline) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.sendQueuedSnackbar)),
      );
    }
  }

  /// 发送图片 flow: the composer staged the picked images; bytes go out
  /// through `ClipSendService.sendImageBytes` on the send action.
  Future<void> _sendImages(List<PickedFile> images) async {
    final l10n = AppLocalizations.of(context)!;
    final results = await ref
        .read(assistantNotifierProvider.notifier)
        .sendImageAttachments(images);
    if (!mounted) return;
    if (results.any((result) => result.status == SendStatus.queuedOffline)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.sendQueuedSnackbar)),
      );
    }
  }

  /// 发送文件 flow (the "+" sheet's file entry).
  Future<void> _sendFiles(List<PickedFile> files) async {
    final l10n = AppLocalizations.of(context)!;
    final results =
        await ref.read(assistantNotifierProvider.notifier).sendFiles(files);
    if (!mounted) return;
    if (results.any((result) => result.status == SendStatus.queuedOffline)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.sendQueuedSnackbar)),
      );
    }
  }
}
