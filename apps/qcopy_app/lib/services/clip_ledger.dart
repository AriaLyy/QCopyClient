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

  /// Live feed of landed clips (the cache writes were already attempted).
  Stream<ClipLanded> get stream => _feed.stream;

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
      } on Object {
        // Non-fatal — see the class doc.
      }
    }
    if (!_feed.isClosed) _feed.add(ClipLanded(item: item, preview: preview));
  }

  /// Releases the feed.
  Future<void> dispose() => _feed.close();
}
