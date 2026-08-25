/// T-31 assistant page providers (four-piece pattern).
///
/// * [assistantNotifierProvider] — the page's [AsyncNotifier] facade
///   (task interface: search / applyFilter / togglePin / deleteItem /
///   sendText + the undo / files / retry / refresh extensions).
/// * [pinChannelProvider] / [assistantResyncProvider] — the two session
///   seams the notifier needs; production bindings land with the
///   app-startup wiring (T-37) and follow the established
///   throw-placeholder pattern until then.
/// * [mobileDownloadServiceProvider] / [downloadStatesProvider] — the lazy
///   download seam (T-31 fake stand-in, T-35 swaps the implementation).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qcopy_mobile/data/platform/download_cache_store.dart';
import 'package:qcopy_mobile/data/platform/kernel_mobile_download_service.dart';
import 'package:qcopy_mobile/di/share_providers.dart';
import 'package:qcopy_mobile/di/sync_providers.dart';
import 'package:qcopy_mobile/domain/seams/file_picker.dart';
import 'package:qcopy_mobile/domain/seams/mobile_download_service.dart';
import 'package:qcopy_mobile/domain/usecases/pin_item.dart';
import 'package:qcopy_mobile/domain/usecases/send_clip.dart';
import 'package:qcopy_mobile/presentation/pages/assistant/assistant_state.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Outbound PIN-message transport.
///
/// Placeholder: [MobileSyncSession] does not yet expose a raw envelope
/// send; the app-startup wiring (T-37) binds this to the session's control
/// channel. Read lazily (on first pin toggle) so the page renders before
/// the wiring lands; tests override with a recording fake.
final pinChannelProvider = Provider<PinChannel>((ref) {
  throw UnimplementedError(
    'T-37 app-startup wiring: bind PinChannel to the session raw send',
  );
});

/// PIN/UNPIN use case (M-F09).
final pinItemProvider = Provider<PinItem>((ref) => PinItem(
      channel: ref.watch(pinChannelProvider),
      localStore: ref.watch(syncLocalStoreProvider),
    ));

/// SYNC replay seam used by pull-to-refresh.
///
/// Placeholder: bound to `MobileSyncSession.resync` at app startup (T-37);
/// until then [AssistantNotifier.refresh] degrades to reload-only. Tests
/// override with a scripted closure.
final assistantResyncProvider =
    Provider<Future<CursorReplayResult> Function()>((ref) {
  throw UnimplementedError(
    'T-37 app-startup wiring: bind resync to MobileSyncSession.resync',
  );
});

/// How long a delete stays undoable (UI design §3: 3s snackbar window).
/// Injectable so tests can use a short window instead of real seconds.
final assistantUndoWindowProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 3),
);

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
      cache: DownloadCacheStore(
        resolveBaseDir: () async =>
            await ref.read(mobileDownloadCacheBaseDirProvider)(),
      ),
    );
    ref.onDispose(service.dispose);
    return service;
  },
);

/// Live-session collaborators for the real download engine.
///
/// Placeholder: bound to the session's live transport + device id + REST
/// base URI at app startup (T-37); read lazily (first download attempt).
final mobileDownloadDepsProvider = Provider<MobileDownloadDeps>((ref) {
  throw UnimplementedError(
    'T-37 app-startup wiring: bind download deps (live transport + '
    'device id signer + REST base URI) to the sync session',
  );
});

/// Fixed app-sandbox directory holding the download cache (A13).
///
/// Placeholder: resolved to the app files directory at app startup (T-37);
/// read lazily (first download attempt).
final mobileDownloadCacheBaseDirProvider =
    Provider<Future<Directory> Function()>((ref) {
  throw UnimplementedError(
    'T-37 app-startup wiring: bind the fixed sandbox download-cache '
    'directory (A13)',
  );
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
    final store = ref.watch(syncLocalStoreProvider);
    final items = await store.getRecent(kLoadLimit);
    return AssistantState(items: _sorted(items));
  }

  // -- Query / filter (US-T05 AC1) -------------------------------------------

  /// Schedules the debounced query application (200ms, PRD US-T05).
  void search(String query) {
    _pendingQuery = query;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(kSearchDebounce, _applyPendingQuery);
  }

  void _applyPendingQuery() {
    final current = state.valueOrNull;
    if (current == null || current.activeQuery == _pendingQuery) return;
    state = AsyncData(current.copyWith(activeQuery: _pendingQuery));
  }

  /// Applies a filter chip; tapping the active non-All chip returns to All.
  void applyFilter(AssistantFilter chip) {
    final current = state.valueOrNull;
    if (current == null) return;
    final next =
        current.filter == chip && chip != AssistantFilter.all
            ? AssistantFilter.all
            : chip;
    state = AsyncData(current.copyWith(filter: next));
  }

  // -- Pin (M-F09) ------------------------------------------------------------

  /// Toggles the item's pin through the hub PIN message + local mirror.
  Future<void> togglePin(RecentItem item) async {
    final current = state.valueOrNull;
    if (current == null) return;
    RecentItem? updated;
    try {
      final result = await ref.read(pinItemProvider).toggle(item);
      if (result.outcome != PinOutcome.applied) return;
      updated = result.item;
    } on Object {
      // Seam not wired yet / channel construction failure — state unchanged.
      return;
    }
    updated ??= item.copyWith(pinned: !item.pinned);
    state = AsyncData(current.copyWith(items: _upsertIn(current.items, updated)));
  }

  // -- Delete / undo (UI design §3) -------------------------------------------

  /// Deletes locally, keeping a stash for [undoDelete] within the window.
  Future<void> deleteItem(RecentItem item) async {
    final current = state.valueOrNull;
    if (current == null) return;
    await ref.read(syncLocalStoreProvider).delete(item.dedupHash);
    _undoStash = item;
    _undoTimer?.cancel();
    _undoTimer = Timer(ref.read(assistantUndoWindowProvider), () {
      _undoStash = null;
    });
    state = AsyncData(current.copyWith(
      items: current.items
          .where((i) => i.dedupHash != item.dedupHash)
          .toList(growable: false),
    ));
  }

  /// Restores the last deleted item if its undo window is still open.
  Future<void> undoDelete() async {
    final stashed = _undoStash;
    if (stashed == null) return;
    _undoTimer?.cancel();
    _undoStash = null;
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
      results.add(await _runSend(name, () async {
        return _sendService().sendFile(file);
      }));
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
    Future<SendResult> Function() action,
  ) async {
    final id = 'send-${_entrySeq++}';
    final entry = SendQueueEntry(id: id, label: label, status: SendEntryStatus.active);
    // The registered action settles the entry itself so retries (which call
    // the action directly) go through the same terminal mapping.
    _retryActions[id] = () async {
      final result = await action();
      _settleEntry(id, result);
      return result;
    };
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(current.copyWith(sending: [...current.sending, entry]));
    }
    return _retryActions[id]!();
  }

  /// Maps a terminal [SendResult] onto the entry: success-like outcomes
  /// clear it, offline parks it, failure keeps it retryable.
  void _settleEntry(String id, SendResult result) {
    switch (result.status) {
      case SendStatus.sent:
      case SendStatus.duplicate:
      case SendStatus.deduped:
        _removeEntry(id);
      case SendStatus.queuedOffline:
        _updateEntry(id, (e) => e.toStatus(SendEntryStatus.queuedOffline));
      case SendStatus.failed:
        _updateEntry(
            id, (e) => e.toStatus(SendEntryStatus.failed, code: result.code));
    }
  }

  void _onProgress(SendProgress tick) {
    // Single-flight attribution: the first active entry owns the tick (the
    // notifier itself sends sequentially, so at most one is in flight).
    final current = state.valueOrNull;
    if (current == null) return;
    final index = current.sending
        .indexWhere((e) => e.status == SendEntryStatus.active);
    if (index < 0) return;
    _updateEntry(current.sending[index].id, (e) => e.withStage(tick.stage));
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
    final type = switch (parsed.type) {
      ClipType.text => ClipItemType.text,
      ClipType.image => ClipItemType.image,
      ClipType.fileSmall => ClipItemType.fileSmall,
      ClipType.fileLarge => ClipItemType.fileLarge,
    };
    final payload = parsed.body.text ??
        parsed.body.filename ??
        parsed.body.fullStorageKey ??
        '';
    return RecentItem(
      dedupHash: parsed.dedupHash ?? parsed.recordId,
      type: type,
      payload: payload,
      serverTs: parsed.serverTs,
      clientTs: parsed.clientTs,
      sourceDevice: parsed.sourceDevice,
      sourceApp: parsed.sourceApp,
    );
  }

  // -- Helpers ------------------------------------------------------------------

  List<RecentItem> _sorted(List<RecentItem> items) {
    final sorted = [...items]
      ..sort((a, b) => b.serverTs.compareTo(a.serverTs));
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
