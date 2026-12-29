/// T-31 assistant page providers (four-piece pattern).
///
/// * [assistantNotifierProvider] — the page's [AsyncNotifier] facade
///   (task interface: search / applyFilter / togglePin / deleteItem /
///   sendText + the undo / files / retry / refresh extensions).
/// * [pinChannelProvider] / [assistantResyncProvider] — the two session
///   seams the notifier needs, bound to the live [MobileSyncSession] since
///   the T-37 wiring (raw envelope send + cursor replay).
/// * [mobileDownloadServiceProvider] / [downloadStatesProvider] — the lazy
///   download seam (T-31 fake stand-in, T-35 swaps the implementation).
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qcopy_app/platform/mobile/download_cache_store.dart';
import 'package:qcopy_app/platform/mobile/kernel_mobile_download_service.dart';
import 'package:qcopy_app/core/di/debug_log.dart'
    show logPipeline, logPipelineError;
import 'package:qcopy_app/core/di/app_startup.dart' show startupAppliedProvider;
import 'package:qcopy_app/core/di/share_providers.dart';
import 'package:qcopy_app/core/di/sync_providers.dart';
import 'package:qcopy_app/domain/usecases/remove_item.dart';
import 'package:qcopy_app/core/di/platform_providers.dart';
import 'package:qcopy_app/platform/desktop/auto_paste.dart';
import 'package:qcopy_app/domain/seams/file_picker.dart';
import 'package:qcopy_app/domain/seams/mobile_download_service.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/domain/usecases/pin_item.dart';
import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/features/assistant/assistant_state.dart';
import 'package:qcopy_app/services/clip_ledger.dart' show ClipLanded;
import 'package:qcopy_app/services/sync_session.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Outbound PIN/DELETE-message transport.
///
/// T-37 binding: the session's raw envelope send (`sendEnvelope`). The
/// session throws OFFLINE while no authenticated channel exists, so an
/// offline pin toggle degrades to `channelFailed` (state unchanged).
final pinChannelProvider = Provider<PinChannel>((ref) {
  return SessionPinChannel(ref.watch(syncSessionProvider));
});

/// [PinChannel] adapter over the live session's raw envelope send.
///
/// Public so the other control-message surfaces (history popup, file list —
/// #8/#9) bind the same session seam without re-declaring it.
class SessionPinChannel implements PinChannel {
  const SessionPinChannel(this._session);

  final MobileSyncSession _session;

  @override
  Future<void> send(MessageEnvelope envelope) async {
    _session.sendEnvelope(envelope);
  }
}

/// T-13: local-first deletion over the app store.
final removeItemProvider = Provider<RemoveItem>((ref) => RemoveItem(
      localStore: ref.watch(syncLocalStoreProvider),
      ledger: ref.watch(clipLedgerProvider),
    ));

/// Hub DELETE use case (#8): sends `DELETE{record_id}` through the session
/// seam. Kept for callers outside the favorites flow; the assistant's own
/// deletes ride the outbox (T-13).
final deleteItemProvider = Provider<DeleteItem>(
    (ref) => DeleteItem(channel: ref.watch(pinChannelProvider)));

/// SYNC replay seam used by pull-to-refresh.
///
/// T-37 binding: the live session's `resync` — offline replays return an
/// unsuccessful result (never throw), so refresh degrades to reload-only
/// exactly as before the wiring.
final assistantResyncProvider =
    Provider<Future<CursorReplayResult> Function()>((ref) {
  return ref.watch(syncSessionProvider).resync;
});

/// How long a delete stays undoable (UI design §3: 3s snackbar window).
/// Injectable so tests can use a short window instead of real seconds.
final assistantUndoWindowProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 3),
);

/// This device's id (chat bubble alignment input), read from the persisted
/// session config.
///
/// `null` while unpaired / the T-37 bootstrap has not loaded the config —
/// alignment must NOT branch on it directly: the unpaired local-first arm
/// (桌面端允许未配对) keeps capturing clips, and those rows read
/// [kLocalUnpairedDeviceId] as their source. Classify through [isOwnClip].
final myDeviceIdProvider = Provider<String?>(
  (ref) => ref.watch(loadedSessionConfigProvider)?.deviceId,
);

/// Chat own-side classification (2026-11 user report: 本地的消息永远在右边).
///
/// A bubble is MINE when its record was produced by THIS device — either the
/// hub-issued id recorded at pairing time, or the [kLocalUnpairedDeviceId]
/// marker the local-first arm stamps on copies captured before pairing /
/// while the hub is unreachable (the marker only ever exists in LOCAL rows:
/// the hub overwrites source_device with the authenticated id on persist, so
/// it can never collide with another device's record).
///
/// `myDeviceId` may be null (unpaired / config not loaded yet) — that is
/// exactly the state the unpaired marker exists for; null never matches a
/// hub-issued id, so rows from OTHER devices stay left-aligned.
bool isOwnClip(RecentItem item, String? myDeviceId) {
  final source = item.sourceDevice;
  if (source == null) return false;
  return source == myDeviceId || source == kLocalUnpairedDeviceId;
}

/// Locator of the item the assistant should surface (US-T06 AC2 /
/// AC-T34-2 跳文件助手并定位).
///
/// The notification-tap router writes the tapped file notification's
/// storage key / dedup hash here right before pushing `/assistant`; the
/// assistant page consumes it (scroll + pulse the matching row) and resets
/// it to `null` so a later identical tap re-triggers the focus. Merged
/// summary notifications cover several files and carry no single locator —
/// the page then just lands on the list.
final assistantFocusKeyProvider = StateProvider<String?>((ref) => null);

/// Lazy-download service behind the file badges (task interface; T-31
/// shipped the fake, T-35 binds the kernel-backed real implementation —
/// the page only knows this seam).
///
/// The heavy collaborators resolve LAZILY per attempt ([MobileDownloadDeps]
/// / sandbox directory), so this provider constructs without touching the
/// session wiring and the page renders before app startup (T-37) binds
/// them; an unwired tap settles as a retryable failed state, never a crash.
final mobileDownloadServiceProvider = Provider<MobileDownloadService>(
  (ref) {
    final service = KernelMobileDownloadService(
      resolveDeps: () => ref.read(mobileDownloadDepsProvider),
      cache: ref.watch(downloadCacheStoreProvider),
    );
    ref.onDispose(service.dispose);
    return service;
  },
);

/// Live-session collaborators for the real download engine (T-37 binding).
///
/// Resolves from the live transport + session config; while offline (no
/// live transport) it throws a [StateError], which the download service
/// maps to a retryable NETWORK_ERROR — the pre-wiring degradation, kept.
final mobileDownloadDepsProvider = Provider<MobileDownloadDeps>((ref) {
  final session = ref.watch(syncSessionProvider);
  final config = ref.watch(syncSessionConfigProvider);
  final transport = session.liveTransport;
  if (transport == null) {
    throw StateError(
      'QCopy: session offline — download deps unavailable (T-37 wiring)',
    );
  }
  return MobileDownloadDeps(
    transport: transport,
    http: ref.watch(shareFileHttpProvider),
    signer: RestSigner(deviceId: config.deviceId),
    keystore: ref.watch(keystoreProvider),
    // Range download is REST — the gateway does not bridge DOWNLOAD_FILE.
    baseRestUri: () {
      final rest = config.restEndpoint;
      return Uri(scheme: rest.scheme, host: rest.host, port: rest.port);
    }(),
  );
});

/// Fixed app-sandbox directory holding the download cache (A13).
///
/// T-37 binding (assumption, documented in the report): path_provider's
/// Android app-documents directory IS the A13 fixed sandbox root — no extra
/// platform channel was warranted for this iteration. The cache store
/// appends its own `qcopy_downloads` subdirectory under this root.
final mobileDownloadCacheBaseDirProvider =
    Provider<Future<Directory> Function()>((ref) {
  return getApplicationDocumentsDirectory;
});

/// Latest download state per item, keyed by dedup hash (folds the service
/// stream into a snapshot the rows can read synchronously).
final downloadStatesProvider =
    StreamProvider<Map<String, DownloadState>>((ref) {
  final service = ref.watch(mobileDownloadServiceProvider);
  final latest = <String, DownloadState>{};
  return service.states.map((state) {
    latest[state.key] = state;
    return Map<String, DownloadState>.unmodifiable(latest);
  });
});

/// Persisted preview bytes of one record, read straight from the
/// [ImagePreviewStore] (memory-backed after the first read).
final previewBytesProvider =
    FutureProvider.family<List<int>?, String>((ref, dedupHash) {
  return ref.watch(imagePreviewStoreProvider).read(dedupHash);
});

/// Chat-bubble preview bytes: the store hit first, then — for image-shaped
/// records only — the content already sitting in the download cache, then a
/// wait for a user-triggered download to finish.
///
/// Why the cache is consulted at all: a received image arrives as metadata
/// (the hub re-broadcasts the record, and an over-threshold image was uploaded
/// rather than inlined), so the preview store starts empty. Before this, even
/// a completed download left the bubble on the file card forever, because the
/// downloaded bytes never reached [ImagePreviewStore].
///
/// AC-T35-1 still holds: nothing here starts a transfer.
final bubblePreviewProvider =
    FutureProvider.family<List<int>?, RecentItem>((ref, item) async {
  final downloader = ref.watch(mobileDownloadServiceProvider);
  // Subscribed FIRST and kept until the end: [states] is a broadcast stream,
  // so a `done` that fires while nobody listens would be lost — and a
  // download the user starts while the two reads below are in flight still
  // has to land here.
  final settled = Completer<DownloadStatus>();
  final sub = downloader.states.listen((state) {
    if (state.key != item.dedupHash) return;
    if (state.status == DownloadStatus.done ||
        state.status == DownloadStatus.failed ||
        state.status == DownloadStatus.idle) {
      if (!settled.isCompleted) settled.complete(state.status);
    }
  });
  ref.onDispose(() {
    unawaited(sub.cancel());
    if (!settled.isCompleted) settled.complete(DownloadStatus.idle);
  });

  final previews = ref.watch(imagePreviewStoreProvider);
  final stored = await ref.watch(previewBytesProvider(item.dedupHash).future);
  if (stored != null && stored.isNotEmpty) return stored;
  if (!isImageShapedClip(item)) return null;

  final local =
      await _localImageBytes(ref.watch(downloadCacheStoreProvider), item);
  if (local != null) {
    await previews.write(item.dedupHash, local);
    return local;
  }

  // Nothing on this device yet: wait for the download the file card starts.
  if (await settled.future != DownloadStatus.done) return null;
  final path = await downloader.localPath(item);
  if (path == null) return null;
  final bytes = await File(path).readAsBytes();
  if (bytes.isEmpty) return null;
  await previews.write(item.dedupHash, bytes);
  return bytes;
});

/// The bytes of an image-shaped record already present in the download cache,
/// or null when the content is not on this device.
Future<List<int>?> _localImageBytes(
  DownloadCacheStore cache,
  RecentItem item,
) async {
  final key = downloadStorageKeyOf(item);
  try {
    if (!await cache.has(key)) return null;
    final bytes = await File(await cache.pathFor(key)).readAsBytes();
    return bytes.isEmpty ? null : bytes;
  } on Object {
    return null; // unreadable cache degrades to the placeholder / file card
  }
}

/// The picture bytes a clip can be pasted from RIGHT NOW on this device, or
/// null when the content is not local (2026-10, 「选中即自动填充」 for images).
///
/// Deliberately never waits for a transfer the way [bubblePreviewProvider]
/// does: the auto-fill path must either paste immediately or tell the user the
/// content is not here — hanging the strip on a download nobody asked for is
/// the worse failure.
Future<List<int>?> localClipImageBytes(
  WidgetRef ref,
  RecentItem item,
) async {
  if (!isImageShapedClip(item)) return null;
  final stored = await ref.read(previewBytesProvider(item.dedupHash).future);
  if (stored != null && stored.isNotEmpty) return stored;
  return _localImageBytes(ref.read(downloadCacheStoreProvider), item);
}

/// Where a 复制图片 attempt landed (issue #202).
enum ClipImageCopyStatus {
  /// The image is on the system pasteboard.
  copied,

  /// The bytes are not on this device yet (still on the hub).
  notLocal,

  /// This host has no image clipboard write arm.
  unsupported,
}

/// Puts [item]'s picture on the system clipboard — the shared 复制图片
/// handler behind the chat / files / panel context menus (2026-12-29).
///
/// Reuses the 浮窗 staging pipeline's byte source ([localClipImageBytes])
/// and the same write arm as 「选中即自动填充」 ([AutoPaste.writeImage]) so
/// the Windows CF_DIB+PNG path stays one seam.
Future<ClipImageCopyStatus> copyClipImageToPasteboard(
  WidgetRef ref,
  RecentItem item,
) async {
  final bytes = await localClipImageBytes(ref, item);
  if (bytes == null || bytes.isEmpty) return ClipImageCopyStatus.notLocal;
  final ok = await autoPaste.writeImage(Uint8List.fromList(bytes));
  return ok ? ClipImageCopyStatus.copied : ClipImageCopyStatus.unsupported;
}

/// Shared on-disk download cache. The open-on-tap flow resolves a completed
/// download's path here too (content-addressed, one source of truth).
final downloadCacheStoreProvider = Provider<DownloadCacheStore>((ref) {
  return DownloadCacheStore(
    resolveBaseDir: () async =>
        await ref.read(mobileDownloadCacheBaseDirProvider)(),
  );
});

/// The assistant page's LocalStore, tolerant of the startup race (the file
/// list's B1 root fix, mirrored here).
///
/// Watches the T-37 slots instead of the throwing [syncLocalStoreProvider]:
/// while the bootstrap is in flight the build PENDS (AsyncLoading skeleton —
/// the slot watch re-runs this build when the store fills), and only an
/// applied-but-storeless graph (unpaired / opener failure) errors — honestly,
/// with the cause on the pipeline log instead of a bare StateError.
final assistantStoreReadyProvider = FutureProvider<LocalStore>((ref) async {
  try {
    return ref.watch(syncLocalStoreProvider);
  } on Object {
    // Store seam not loaded yet (T-37 bootstrap in flight) — wait below.
  }
  final slot = ref.watch(loadedLocalStoreProvider);
  final applied = ref.watch(startupAppliedProvider);
  if (slot != null) return slot;
  if (applied) {
    // 桌面端允许未配对: the UI branches on [StoreUnavailableError.unpaired]
    // and shows the pairing CTA instead of a fake cache error.
    throw StoreUnavailableError(
      'QCopy: local store unavailable (unpaired or bootstrap open failed)',
      unpaired: true,
    );
  }
  // Bootstrap still running: pend. The watches above re-run this build when
  // the slot fills, so this future only ever ends via a rebuild — abandoned,
  // never errored, keeping the awaiter in AsyncLoading.
  await Completer<void>().future;
  throw StateError('assistantStoreReadyProvider: rebuild dropped the await');
});

/// The assistant page facade.
final assistantNotifierProvider =
    AsyncNotifierProvider<AssistantNotifier, AssistantState>(
  AssistantNotifier.new,
);

/// Orchestrates the assistant page state (tech spec T-31).
///
/// Data source: the kernel [LocalStore] cache, refreshed from the SYNC
/// replay on pull-to-refresh. All mutations (pin / delete / send) write
/// through the cache first, then mirror into [state] — the hub echoes are
/// handled by the broadcast pipeline, not this notifier.
class AssistantNotifier extends AsyncNotifier<AssistantState> {
  /// Search debounce (PRD US-T05: 200ms).
  static const Duration kSearchDebounce = Duration(milliseconds: 200);

  /// How many cached records one load reads (bounded, mirrors the pin
  /// mirror lookup cap).
  static const int kLoadLimit = 200;

  Timer? _debounceTimer;
  String _pendingQuery = '';
  Timer? _undoTimer;
  RecentItem? _undoStash;
  StreamSubscription<SendProgress>? _progressSub;
  final Map<String, Future<SendResult> Function()> _retryActions = {};
  int _entrySeq = 0;

  @override
  Future<AssistantState> build() async {
    ref.onDispose(_disposeTimers);
    // Live updates: clips that land on this device while the page is open
    // (accepted watcher sends, received broadcasts) merge in place — the
    // ledger has already persisted them, so no resync is needed.
    final ledger = ref.watch(clipLedgerProvider);
    final ledgerSub = ledger.stream.listen(_onLedgerClip);
    final favSub = ledger.favorites.listen(_onFavoriteChanged);
    final rmSub = ledger.removals.listen(_onFavoriteRemoved);
    ref.onDispose(() {
      unawaited(ledgerSub.cancel());
      unawaited(favSub.cancel());
      unawaited(rmSub.cancel());
    });
    try {
      // B1 root fix (assistant arm): AWAIT the store (watch, not read) so a
      // bootstrap in flight keeps the page in AsyncLoading instead of
      // pinning the fixed 「本地数据读取失败」 copy on a first-read race.
      final store = await ref.watch(assistantStoreReadyProvider.future);
      // T-14 / P0-5: 全部收藏 + 最近未收藏 —— 收藏不再被挤出窗口。Stores
      // without the capability keep the old window (test fakes).
      final List<RecentItem> items;
      if (store is FavoriteStore) {
        items = await (store as FavoriteStore)
            .getRecentWithFavorites(unpinnedLimit: kLoadLimit);
      } else {
        items = await store.getRecent(kLoadLimit);
      }
      return AssistantState(items: _sorted(items));
    } on Object catch (e, st) {
      // The UI only ever shows the fixed error copy; without this line the
      // real cause (unpaired graph, db failure, …) reaches no surface.
      logPipelineError('assistant.load', e, st);
      rethrow;
    }
  }

  /// T-14: a favorite changed anywhere (local toggle, hub answer, remote
  /// change) — replace or insert the row in place.
  void _onFavoriteChanged(RecentItem updated) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(items: _upsertIn(current.items, updated)),
    );
  }

  /// T-14: the row disappeared (local delete, remote delete, reconcile).
  void _onFavoriteRemoved(String dedupHash) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        items: current.items.where((i) => i.dedupHash != dedupHash).toList(),
      ),
    );
  }

  // -- Query / filter (US-T05 AC1) -------------------------------------------

  /// Schedules the debounced query application (200ms, PRD US-T05).
  void search(String query) {
    _pendingQuery = query;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(kSearchDebounce, _applyPendingQuery);
  }

  /// The query the stream filters by — or is about to, while the debounce
  /// of the last keystroke is still running. What a reopened search panel
  /// shows in its field: the applied [AssistantState.activeQuery] alone can
  /// lag one keystroke behind what the stream is about to filter by.
  String get searchInForce => _debounceTimer?.isActive == true
      ? _pendingQuery
      : (state.valueOrNull?.activeQuery ?? '');

  void _applyPendingQuery() {
    final current = state.valueOrNull;
    if (current == null || current.activeQuery == _pendingQuery) return;
    state = AsyncData(current.copyWith(activeQuery: _pendingQuery));
  }

  /// Applies a filter chip; tapping the active non-All chip returns to All.
  void applyFilter(AssistantFilter chip) {
    final current = state.valueOrNull;
    if (current == null) return;
    final next = current.filter == chip && chip != AssistantFilter.all
        ? AssistantFilter.all
        : chip;
    state = AsyncData(current.copyWith(filter: next));
  }

  // -- Favorite (T-14) ---------------------------------------------------------

  /// T-14: favorites are local-first — ToggleFavorite persists
  /// pinned + pending in one row write (offline-safe), every surface follows
  /// through the ledger stream, and the outbox flush carries the frame when
  /// a session is up (E9: content backlog drains first).
  Future<void> togglePin(RecentItem item) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final updated = await ref.read(toggleFavoriteProvider).toggle(item);
    if (updated == null) return;
    state =
        AsyncData(current.copyWith(items: _upsertIn(current.items, updated)));
    unawaited(_flushOutbox());
  }

  /// Fire-and-forget flush; a graph without the outbox (bare tests,
  /// unpaired startup) must not crash the toggle.
  Future<void> _flushOutbox() async {
    try {
      await ref.read(outboxSyncProvider).flush();
    } on Object {
      // Outbox not wired — the pending row waits for the next flush.
    }
  }

  // -- Delete / undo (UI design §3, T-13) ---------------------------------------

  /// Deletes locally, keeping a stash for [undoDelete] within the window.
  ///
  /// T-13: the row AND its pending-delete enter the outbox in ONE
  /// transaction ([RemoveItem.deleteLocally]) — a kill between the two
  /// leaves neither (E24). The hub DELETE no longer goes out directly:
  /// when the undo window EXPIRES the outbox flush carries the queued key
  /// (an undo cancels the timer and withdraws the queued delete, E23), so
  /// an undone delete never reaches the hub.
  Future<void> deleteItem(RecentItem item) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final queued = await ref.read(removeItemProvider).deleteLocally(item);
    if (!queued) {
      // Store without the outbox capability (bare fakes): the old
      // immediate delete stands — no queue, no undo of the queue.
      await ref.read(syncLocalStoreProvider).delete(item.dedupHash);
    }
    _undoTimer?.cancel();
    _undoStash = item;
    _undoTimer = Timer(ref.read(assistantUndoWindowProvider), () {
      _undoStash = null;
      // The strip reacts to the state flag, not to the timer itself.
      final settled = state.valueOrNull;
      if (settled != null) {
        state = AsyncData(settled.copyWith(canUndo: false));
      }
      // Window closed — the local delete is final; flush the outbox (the
      // queued delete rides the same serial channel as favorites, E9).
      unawaited(_flushOutbox());
    });
    state = AsyncData(current.copyWith(
      items: current.items
          .where((i) => i.dedupHash != item.dedupHash)
          .toList(growable: false),
      canUndo: true,
    ));
  }

  /// Restores the last deleted item if its undo window is still open.
  Future<void> undoDelete() async {
    final stashed = _undoStash;
    if (stashed == null) return;
    _undoTimer?.cancel();
    _undoStash = null;
    // Retract the affordance immediately (the restore below may no-op when
    // the store lacks the outbox capability — the delete already happened
    // either way, so the strip must not linger).
    final opened = state.valueOrNull;
    if (opened != null) {
      state = AsyncData(opened.copyWith(canUndo: false));
    }
    final restored = await ref.read(removeItemProvider).undo(stashed);
    if (restored) return;
    // Store without the outbox capability (bare fakes): the plain upsert.
    await ref.read(syncLocalStoreProvider).upsert(stashed);
    final current = state.valueOrNull;
    if (current == null) return;
    state =
        AsyncData(current.copyWith(items: _upsertIn(current.items, stashed)));
  }

  // -- Send pipeline (A4 / US-T06) ---------------------------------------------

  /// Sends input-bar text through [ClipSendService].
  Future<SendResult> sendText(String text) =>
      _runSend(text, () => _sendService().sendText(text));

  /// Sends picked files sequentially; each file gets its own entry.
  Future<List<SendResult>> sendFiles(List<PickedFile> files) async {
    final results = <SendResult>[];
    for (final file in files) {
      final name = file.name ?? file.path.split('/').last;
      results.add(await _runSend(
        name,
        () async {
          return _sendService().sendFile(file);
        },
        totalBytes: file.size,
      ));
    }
    return results;
  }

  /// Sends the composer's picked images as raw image bytes through
  /// [ClipSendService.sendImageBytes] (chat composer 发送图片 — the same
  /// byte-shaped path the desktop clipboard-image flow uses); each image
  /// gets its own sending entry, and the bytes double as the echo bubble's
  /// preview. Images without loaded bytes are skipped (defensive: the
  /// image-only pick always loads bytes).
  Future<List<SendResult>> sendImageAttachments(
    List<PickedFile> images,
  ) async {
    final results = <SendResult>[];
    for (final image in images) {
      final bytes = image.bytes;
      if (bytes == null || bytes.isEmpty) continue;
      final name = image.name ?? ClipSendService.kSharedImageFilename;
      results.add(
        await _runSend(
          name,
          () => _sendService().sendImageBytes(bytes, filename: name),
          totalBytes: bytes.length,
        ),
      );
    }
    return results;
  }

  /// Re-runs a failed / queued entry's send.
  Future<void> retrySend(String entryId) async {
    final action = _retryActions[entryId];
    final current = state.valueOrNull;
    if (action == null || current == null) return;
    final hasEntry = current.sending.any((e) => e.id == entryId);
    if (!hasEntry) return;
    state = AsyncData(current.copyWith(sending: [
      for (final e in current.sending)
        if (e.id == entryId) e.toActive() else e,
    ]));
    await action();
  }

  ClipSendService _sendService() {
    final service = ref.read(clipSendServiceProvider);
    _progressSub ??= service.progress.listen(_onProgress);
    return service;
  }

  Future<SendResult> _runSend(
    String label,
    Future<SendResult> Function() action, {
    int? totalBytes,
  }) async {
    final id = 'send-${_entrySeq++}';
    final entry = SendQueueEntry(
      id: id,
      label: label,
      status: SendEntryStatus.active,
      totalBytes: totalBytes,
    );
    // The registered action settles the entry itself so retries (which call
    // the action directly) go through the same terminal mapping.
    _retryActions[id] = () async {
      SendResult result;
      try {
        result = await action();
      } on Object catch (error, stackTrace) {
        // A thrown send (upload refused / TLS / timeout) must still settle
        // the entry — an unsettled entry spins in the composer forever with
        // no surface for the error (the 2026-10-11 >512KB send hang).
        logPipeline('assistant.send', 'send "$label" threw: $error');
        logPipelineError('assistant.send', error, stackTrace);
        result = SendResult(status: SendStatus.failed, code: 'SEND_ERROR');
      }
      await _settleEntry(id, result);
      return result;
    };
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(sending: [...current.sending, entry]));
    }
    return _retryActions[id]!();
  }

  /// Maps a terminal [SendResult] onto the entry: success-like outcomes
  /// clear it (and mirror locally), offline parks it, failure keeps it
  /// retryable.
  Future<void> _settleEntry(String id, SendResult result) async {
    switch (result.status) {
      case SendStatus.sent:
      case SendStatus.duplicate:
        _removeEntry(id);
        await _mirrorSend(result);
      case SendStatus.deduped:
        _removeEntry(id);
      case SendStatus.queuedOffline:
        _updateEntry(id, (e) => e.toStatus(SendEntryStatus.queuedOffline));
      case SendStatus.failed:
        _updateEntry(
            id, (e) => e.toStatus(SendEntryStatus.failed, code: result.code));
    }
  }

  /// Local echo of an accepted send ([_settleEntry] calls it).
  ///
  /// The hub deliberately does not broadcast a clip back to the device that
  /// sent it (BR-M04), so without this mirror the chat stream only ever shows
  /// the OTHER devices' messages. The record is written to the cache too, so
  /// the bubble survives a restart and a later SYNC replay upserts the same
  /// dedup hash instead of duplicating it. Image bytes are already in the
  /// content cache — [ClipSendService] persisted them before the push.
  Future<void> _mirrorSend(SendResult result) async {
    final pushed = result.pushed;
    final dedupHash = pushed?.dedupHash;
    if (pushed == null || dedupHash == null || dedupHash.isEmpty) return;
    final item = RecentItem(
      dedupHash: dedupHash,
      type: _itemType(pushed.type),
      payload: FileMetadata.encodeClipPayload(pushed.type, pushed.body),
      serverTs: result.serverTs ?? pushed.clientTs,
      clientTs: pushed.clientTs,
      sourceDevice: pushed.sourceDevice,
      sourceApp: pushed.sourceApp,
    );
    try {
      await ref.read(syncLocalStoreProvider).upsert(item);
    } on Object catch (error) {
      // Cache write failed — the in-memory bubble still shows the send.
      logPipeline('assistant.echo', 'local mirror not persisted: $error');
    }
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(items: _sorted(_upsertIn(current.items, item))),
    );
    logPipeline(
        'assistant.echo',
        'mirrored own send type=${pushed.type.wireName} hash=$dedupHash '
            'serverTs=${item.serverTs}');
  }

  void _onProgress(SendProgress tick) {
    // Single-flight attribution: the first active entry owns the tick (the
    // notifier itself sends sequentially, so at most one is in flight).
    final current = state.valueOrNull;
    if (current == null) return;
    final index =
        current.sending.indexWhere((e) => e.status == SendEntryStatus.active);
    if (index < 0) return;
    final entry = current.sending[index];
    final next = entry.withStage(tick.stage, fraction: tick.fraction);
    // A tick that changes nothing visible must not rebuild the page (the
    // upload streams progress per chunk).
    if (next.stage == entry.stage && next.fraction == entry.fraction) return;
    _updateEntry(entry.id, (_) => next);
  }

  void _updateEntry(String id, SendQueueEntry Function(SendQueueEntry) f) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(sending: [
      for (final e in current.sending)
        if (e.id == id) f(e) else e,
    ]));
  }

  void _removeEntry(String id) {
    _retryActions.remove(id);
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(
      sending: current.sending.where((e) => e.id != id).toList(growable: false),
    ));
  }

  // -- Refresh / reload (pull-to-refresh, M-F06) ------------------------------

  /// Merges one ledger clip into the live list (see [build]); the ledger has
  /// already persisted the record and any preview bytes.
  void _onLedgerClip(ClipLanded landed) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(items: _sorted(_upsertIn(current.items, landed.item))),
    );
    logPipeline(
        'assistant.ledger',
        'landed clip type=${landed.item.type.name} '
            'hash=${landed.item.dedupHash} '
            'mine=${isOwnClip(landed.item, ref.read(myDeviceIdProvider))}');
  }

  /// Pull-to-refresh: replays missed SYNC records into the cache, then
  /// reloads. A resync seam failure degrades to reload-only.
  Future<void> refresh() async {
    try {
      final replay = await ref.read(assistantResyncProvider)();
      await _absorbReplay(replay);
    } on Object {
      // Offline / seam not wired: fall through to a cache reload.
    }
    await reload();
  }

  /// Re-reads the cache into a fresh snapshot (error-retry path too).
  Future<void> reload() async {
    try {
      final items =
          await ref.read(syncLocalStoreProvider).getRecent(kLoadLimit);
      // `AsyncValue.value` rethrows when the provider errored without ever
      // holding data (initial-build failure); valueOrNull never throws.
      final current = state.valueOrNull;
      state = AsyncData(AssistantState(
        items: _sorted(items),
        activeQuery: current?.activeQuery ?? '',
        filter: current?.filter ?? AssistantFilter.all,
        sending: current?.sending ?? const [],
      ));
    } on Object catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
    }
  }

  /// Upserts replayed records, preserving locally pinned flags (pin state
  /// is owned locally + via the PIN message, never by the clip replay).
  Future<void> _absorbReplay(CursorReplayResult replay) async {
    if (replay.records.isEmpty) return;
    final store = ref.read(syncLocalStoreProvider);
    final pinnedByHash = <String, bool>{
      for (final item in state.valueOrNull?.items ?? const <RecentItem>[])
        item.dedupHash: item.pinned,
    };
    for (final record in replay.records) {
      final decoded = _decodeRecord(record);
      if (decoded == null) continue;
      final merged = pinnedByHash[decoded.dedupHash] == true
          ? decoded.copyWith(pinned: true)
          : decoded;
      await store.upsert(merged);
    }
  }

  /// Decodes one replay record into a [RecentItem] (same mapping as the
  /// broadcast pipeline: text / filename / full storage key as payload).
  RecentItem? _decodeRecord(Map<String, dynamic> record) {
    final BroadcastClipPayload parsed;
    try {
      parsed = BroadcastClipPayload.fromJson(record);
    } on Object {
      return null; // Non-clip or malformed record — ignored (T-34 pattern).
    }
    return RecentItem(
      dedupHash: parsed.dedupHash ?? parsed.recordId,
      type: _itemType(parsed.type),
      payload: FileMetadata.encodeClipPayload(parsed.type, parsed.body),
      serverTs: parsed.serverTs,
      clientTs: parsed.clientTs,
      sourceDevice: parsed.sourceDevice,
      sourceApp: parsed.sourceApp,
    );
  }

  ClipItemType _itemType(ClipType type) => switch (type) {
        ClipType.text => ClipItemType.text,
        ClipType.image => ClipItemType.image,
        ClipType.fileSmall => ClipItemType.fileSmall,
        ClipType.fileLarge => ClipItemType.fileLarge,
      };

  // -- Helpers ------------------------------------------------------------------

  List<RecentItem> _sorted(List<RecentItem> items) {
    // 2026-12 同文再复制提到最新: the store orders by
    // MAX(server_ts, client_ts) (a touched re-copy floats via client_ts) —
    // the in-memory mirror MUST use the same key, or every live update
    // re-sorts the touched row back to its old slot (用户报告「提示已经
    // 存在,但是消息页面的最新还不是它」).
    int recency(RecentItem i) =>
        i.serverTs >= i.clientTs ? i.serverTs : i.clientTs;
    final sorted = [...items]..sort((a, b) => recency(b).compareTo(recency(a)));
    return sorted;
  }

  /// In-place-list mirror of LocalStore.upsert: replace by hash, else
  /// prepend (callers pass LWW-ordered lists).
  List<RecentItem> _upsertIn(List<RecentItem> items, RecentItem item) {
    final index = items.indexWhere((i) => i.dedupHash == item.dedupHash);
    if (index < 0) return [item, ...items];
    return [
      for (var i = 0; i < items.length; i++) i == index ? item : items[i],
    ];
  }

  void _disposeTimers() {
    _debounceTimer?.cancel();
    _undoTimer?.cancel();
    unawaited(_progressSub?.cancel());
    _progressSub = null;
  }
}
