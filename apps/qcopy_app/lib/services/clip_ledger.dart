/// Records clips that landed on THIS device (own accepted sends from the
/// desktop clipboard watcher, received broadcasts) into the local cache and a
/// live feed.
///
/// The hub never echoes a clip back to its source device (BR-M04) and the
/// receive pipelines never wrote the cache, so the assistant chat only ever
/// showed its items after a pull-to-refresh resync. The ledger is the single
/// "a clip materialized here" funnel: persist first (so a later page open
/// reads it), then broadcast to open surfaces.
library;

import 'dart:async';

import 'package:qcopy_app/services/image_preview_store.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// One landed clip as delivered to live surfaces.
class ClipLanded {
  /// Creates the event.
  const ClipLanded({required this.item, this.preview});

  /// The landed record (already persisted by the ledger).
  final RecentItem item;

  /// Preview bytes for image clips — already persisted to the
  /// [ImagePreviewStore]; live listeners may use them directly.
  final List<int>? preview;
}

/// Cache + live-feed recorder for landed clips.
class ClipLedger {
  /// Creates the ledger. [store] may be null before the startup bootstrap
  /// loads the cache — the ledger then only feeds live surfaces (nothing to
  /// persist yet; the next replay/reopen covers the gap). [previews] is the
  /// optional image-preview sink for image clips.
  ClipLedger({LocalStore? store, ImagePreviewStore? previews})
    : _store = store,
      _previews = previews;

  final LocalStore? _store;
  final ImagePreviewStore? _previews;
  final StreamController<ClipLanded> _feed =
      StreamController<ClipLanded>.broadcast();

  /// Favorite-state changes on this device (favorites iteration, T-9): a
  /// local toggle (ToggleFavorite), a hub answer applied by the outbox, or a
  /// remote change landing — every path emits the row AS IT IS NOW, so a
  /// listener can replace its copy verbatim.
  final StreamController<RecentItem> _favorites =
      StreamController<RecentItem>.broadcast();

  /// Rows that disappeared on this device (favorites iteration, T-13): a
  /// local delete (with undo), a remote BROADCAST_DELETE, a reconciliation
  /// delete. The value is the row's content key.
  final StreamController<String> _removals =
      StreamController<String>.broadcast();

  /// Live feed of landed clips (the cache writes were already attempted).
  Stream<ClipLanded> get stream => _feed.stream;

  /// Favorite-state changes; see [_favorites].
  Stream<RecentItem> get favorites => _favorites.stream;

  /// Row removals; see [_removals].
  Stream<String> get removals => _removals.stream;

  /// Announces a favorite-state change to every open surface. Called by the
  /// paths that already persisted the change — the event is notification
  /// only, it never writes.
  void emitFavorite(RecentItem item) {
    if (!_favorites.isClosed) _favorites.add(item);
  }

  /// Announces that [dedupHash] disappeared from this device.
  void emitRemoval(String dedupHash) {
    if (!_removals.isClosed) _removals.add(dedupHash);
  }

  /// Upserts [item] into the cache, caches [preview] bytes for image clips,
  /// and emits to the feed. A cache failure never suppresses the live update
  /// (the chat still shows the clip for this run; the next replay
  /// re-persists it).
  Future<void> record(RecentItem item, {List<int>? preview}) async {
    if (preview != null) {
      try {
        await _previews?.write(item.dedupHash, preview);
      } on Object {
        // Non-fatal — a missing preview degrades to the placeholder bubble.
      }
    }
    final store = _store;
    if (store != null) {
      try {
        await store.upsert(item);
        // Rule 13 / E22: re-copying content whose delete is still queued
        // withdraws it — the newest user intent is to keep this clip.
        if (store is DeleteOutboxStore) {
          await (store as DeleteOutboxStore).dequeue(item.dedupHash);
        }
      } on Object {
        // Non-fatal — see the class doc.
      }
    }
    if (!_feed.isClosed) _feed.add(ClipLanded(item: item, preview: preview));
  }

  /// Whether a clip with [dedupHash] already landed on this device.
  ///
  /// Consulted by the receive pipelines before materializing a broadcast
  /// (contract §2.6: the hub's offline catch-up replays missed records as
  /// plain BROADCAST_CLIP frames — at-least-once, so already-landed records
  /// must be suppressed). False when the store is absent or lacks the point
  /// lookup capability; the pipelines then keep their pre-lookup behaviour.
  Future<bool> hasLanded(String dedupHash) async {
    // RecentLookupStore is a sibling interface, not a subtype — the
    // capability probe needs an explicit cast (same as QueueSnapshotStore).
    final lookup =
        _store is RecentLookupStore ? _store as RecentLookupStore : null;
    if (lookup == null) return false;
    try {
      return await lookup.hasRecent(dedupHash);
    } on Object {
      // A failed lookup must not block the receive loop — treat as unseen
      // (the store upsert still collapses the row itself).
      return false;
    }
  }

  /// The `client_ts` of the landed row keyed [dedupHash], or null when
  /// absent / the store lacks the point lookup. 2026-12: the receive
  /// pipelines compare it against a broadcast's payload clientTs to tell a
  /// LIVE re-send (fresh → a new message that must re-materialize) from a
  /// §2.6 catch-up replay (same timestamp → stays silent).
  Future<int?> landedClientTs(String dedupHash) async {
    final lookup =
        _store is RecentLookupStore ? _store as RecentLookupStore : null;
    if (lookup == null) return null;
    try {
      return await lookup.recentClientTs(dedupHash);
    } on Object {
      // A failed lookup must not block the receive loop — no timestamp means
      // the caller keeps the conservative (silent) behaviour.
      return null;
    }
  }

  /// The landed TEXT row carrying exactly [text], or null.
  ///
  /// 2026-12 hub 异 key 落地免疫: hub 的 dedup_hash 是组合摘要
  /// sha256(device|client_ts|content),与客户端内容 hash sha256(content)
  /// 不同命名空间 —— 入站行落地后,捕获管线按内容 hash 的 hasLanded 点查
  /// 永远落空,剪贴板回显被当作新复制重推(2026-12-06 19:37 双气泡实证)。
  /// 内容原文是唯一跨命名空间稳定的落地证据。Null when the store is absent
  /// or lacks the capability; the caller then keeps its hash-path behaviour.
  Future<RecentItem?> findLandedText(String text) async {
    final lookup = _store is RecentTextLookupStore
        ? _store as RecentTextLookupStore
        : null;
    if (lookup == null) return null;
    try {
      return await lookup.findRecentByText(text);
    } on Object {
      // A failed lookup must not break the capture loop — fall through to
      // the hash-path checks (pre-2026-12 behaviour).
      return null;
    }
  }

  /// 2026-12 同文再复制提到最新: bumps the row's `client_ts` (server_ts
  /// stays hub-authoritative) and re-emits the fresh row so open surfaces
  /// reorder live. No-op when the store is absent or lacks the touch
  /// capability (store-less ledgers / older fakes).
  Future<void> touch(String dedupHash, int clientTs) async {
    // RecentTouchStore is a sibling interface, not a subtype — the capability
    // probe needs an explicit cast (same as hasLanded below).
    final touch =
        _store is RecentTouchStore ? _store as RecentTouchStore : null;
    if (touch == null) return;
    try {
      final row = await touch.touchRecent(dedupHash, clientTs);
      if (row != null && !_feed.isClosed) _feed.add(ClipLanded(item: row));
    } on Object {
      // A failed touch must not break the capture loop — the row simply
      // keeps its old position (pre-2026-12 behaviour).
    }
  }

  /// Releases the feed and the change streams.
  Future<void> dispose() async {
    await _feed.close();
    await _favorites.close();
    await _removals.close();
  }
}
