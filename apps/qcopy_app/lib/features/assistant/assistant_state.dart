/// T-31 assistant page state (four-piece pattern: handwritten immutable).
///
/// [AssistantState] is the single snapshot the assistant page renders:
/// the LWW-ordered cache, the debounced query, the active filter chip and
/// the in-flight "sending" entries (A4). All list slicing (pinned section,
/// recent section, chip counts) is DERIVED here so the widgets stay
/// declarative and the derivation itself is unit-testable.
///
/// Pure Dart (zero Flutter dependency).
library;

import 'package:qcopy_app/domain/usecases/send_clip.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Filter chips (UI design §4): four states, one active at a time. Pinned
/// items keep their conversation position under every chip — pinning is not
/// a filter.
enum AssistantFilter {
  /// No restriction — every cached item.
  all,

  /// Text clips.
  text,

  /// Image clips.
  image,

  /// File clips (inline small + uploaded large).
  file,

  /// Favorited items only (favorites iteration, T-16).
  favorite,
}

/// Lifecycle of one "sending" section entry (A4 发送中分区).
enum SendEntryStatus {
  /// Pipeline running (hashing / uploading / pushing — see
  /// [SendQueueEntry.stage]).
  active,

  /// Transport offline; the session parked the payload and will drain it
  /// on reconnect (BR-T07).
  queuedOffline,

  /// Terminal failure; the trailing action offers retry.
  failed,
}

/// One row of the A4 sending section.
class SendQueueEntry {
  /// Creates an entry.
  const SendQueueEntry({
    required this.id,
    required this.label,
    required this.status,
    this.stage,
    this.errorCode,
    this.fraction,
    this.totalBytes,
  });

  /// Stable id (retry routing key).
  final String id;

  /// Text preview or filename shown on the row.
  final String label;

  /// Current lifecycle.
  final SendEntryStatus status;

  /// Live pipeline stage while [SendEntryStatus.active], else the last one.
  final SendStage? stage;

  /// Error code for [SendEntryStatus.failed] / queuedOffline entries.
  final String? errorCode;

  /// 0.0–1.0 upload progress while the stage is [SendStage.uploading];
  /// null = indeterminate (small inline payloads skip the upload entirely).
  final double? fraction;

  /// Payload size in bytes (the card's "filename · size" line); null when
  /// the size is unknown (text sends, pickers that report no length).
  final int? totalBytes;

  /// Returns a copy with [status] active and the error cleared.
  SendQueueEntry toActive() => SendQueueEntry(
        id: id,
        label: label,
        status: SendEntryStatus.active,
        stage: stage,
        errorCode: errorCode,
        fraction: fraction,
        totalBytes: totalBytes,
      );

  /// Returns a copy carrying a live progress tick.
  SendQueueEntry withStage(SendStage value, {double? fraction}) =>
      SendQueueEntry(
        id: id,
        label: label,
        status: status,
        stage: value,
        errorCode: errorCode,
        fraction: fraction,
        totalBytes: totalBytes,
      );

  /// Returns a copy carrying [status] and an optional [code].
  SendQueueEntry toStatus(SendEntryStatus value, {String? code}) =>
      SendQueueEntry(
        id: id,
        label: label,
        status: value,
        stage: stage,
        errorCode: code,
        fraction: fraction,
        totalBytes: totalBytes,
      );
}

/// Immutable snapshot of the assistant page.
class AssistantState {
  /// Creates a snapshot.
  AssistantState({
    this.items = const [],
    this.activeQuery = '',
    this.filter = AssistantFilter.all,
    this.sending = const [],
    this.canUndo = false,
  });

  /// Cached clips, newest (LWW serverTs) first.
  final List<RecentItem> items;

  /// Debounced search keyword (empty = no filter by content).
  final String activeQuery;

  /// Active filter chip.
  final AssistantFilter filter;

  /// In-flight / parked / failed sends, oldest first (A4).
  final List<SendQueueEntry> sending;

  /// Whether a just-deleted item is still undoable (the notifier's undo
  /// window is open). Drives the in-layout undo strip above the composer
  /// (2026-12: replaced the Scaffold snackbar that covered the input bar).
  final bool canUndo;

  /// How many items are pinned (context-menu state, no chip badge any more).
  int get pinnedCount => items.where((i) => i.pinned).length;

  /// Everything the transcript shows — items passing BOTH the content query
  /// and the type filter, in state order (newest first). Favorites keep
  /// their conversation position in this list (2026-12-07 用户决定「收藏的
  /// 条目不要置顶」): the star mark expresses the state, the order is not
  /// touched.
  List<RecentItem> get visibleItems => _visible;

  /// Favorited subset of [visibleItems] — a probe for the favorites
  /// pipeline, NOT a UI section (the transcript has no pinned section).
  List<RecentItem> get visiblePinned =>
      _visible.where((i) => i.pinned).toList(growable: false);

  /// Non-favorited subset of [visibleItems].
  List<RecentItem> get visibleRecent =>
      _visible.where((i) => !i.pinned).toList(growable: false);

  /// Whether anything survives the current query + filter (drives the
  /// empty / no-results placeholders).
  bool get hasVisibleItems => _visible.isNotEmpty;

  /// [visibleItems], resolved ONCE per snapshot, on its first read. A
  /// snapshot is immutable, so every reader (the page reads it three times
  /// per build) shares the one list — and a page that rebuilds without a
  /// new snapshot (every keyboard-inset step) resolves nothing at all.
  /// Recomputing per read was the 2026-12-20 device stall: three full
  /// passes per frame while a query was active.
  late final List<RecentItem> _visible = _matchAll();

  /// Items passing BOTH the content query and the type filter (the chips
  /// AND-stack with the search, UI design §4).
  List<RecentItem> _matchAll() {
    final q = activeQuery.toLowerCase();
    return items.where((item) {
      final contentHit = q.isEmpty ||
          clipSearchHaystack(item).contains(q) ||
          (item.sourceDevice ?? '').toLowerCase().contains(q);
      if (!contentHit) return false;
      return switch (filter) {
        AssistantFilter.all => true,
        AssistantFilter.text => item.type == ClipItemType.text,
        AssistantFilter.image => item.type == ClipItemType.image,
        AssistantFilter.file => item.type == ClipItemType.fileSmall ||
            item.type == ClipItemType.fileLarge,
        AssistantFilter.favorite => item.pinned,
      };
    }).toList(growable: false);
  }

  /// Copies the snapshot with selective overrides.
  AssistantState copyWith({
    List<RecentItem>? items,
    String? activeQuery,
    AssistantFilter? filter,
    List<SendQueueEntry>? sending,
    bool? canUndo,
  }) =>
      AssistantState(
        items: items ?? this.items,
        activeQuery: activeQuery ?? this.activeQuery,
        filter: filter ?? this.filter,
        sending: sending ?? this.sending,
        canUndo: canUndo ?? this.canUndo,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AssistantState &&
          _listEquals(items, other.items) &&
          activeQuery == other.activeQuery &&
          filter == other.filter &&
          _listEquals(sending, other.sending) &&
          canUndo == other.canUndo;

  @override
  int get hashCode => Object.hash(
        Object.hashAll(items),
        activeQuery,
        filter,
        Object.hashAll(sending),
        canUndo,
      );
}

/// Deep equality on lists (kept local: the file has no Flutter import).
bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
