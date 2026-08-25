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

import 'package:qcopy_mobile/domain/usecases/send_clip.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Filter chips (UI design §4): five states, one active at a time.
enum AssistantFilter {
  /// No restriction — every cached item.
  all,

  /// Pinned section only (M-F09).
  pinned,

  /// Text clips.
  text,

  /// Image clips.
  image,

  /// File clips (inline small + uploaded large).
  file,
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

  /// Returns a copy with [status] active and the error cleared.
  SendQueueEntry toActive() => SendQueueEntry(
        id: id,
        label: label,
        status: SendEntryStatus.active,
        stage: stage,
      );

  /// Returns a copy carrying a live progress tick.
  SendQueueEntry withStage(SendStage value) => SendQueueEntry(
        id: id,
        label: label,
        status: status,
        stage: value,
        errorCode: errorCode,
      );

  /// Returns a copy carrying [status] and an optional [code].
  SendQueueEntry toStatus(SendEntryStatus value, {String? code}) =>
      SendQueueEntry(
        id: id,
        label: label,
        status: value,
        stage: stage,
        errorCode: code,
      );
}

/// Immutable snapshot of the assistant page.
class AssistantState {
  /// Creates a snapshot.
  const AssistantState({
    this.items = const [],
    this.activeQuery = '',
    this.filter = AssistantFilter.all,
    this.sending = const [],
  });

  /// Cached clips, newest (LWW serverTs) first.
  final List<RecentItem> items;

  /// Debounced search keyword (empty = no filter by content).
  final String activeQuery;

  /// Active filter chip.
  final AssistantFilter filter;

  /// In-flight / parked / failed sends, oldest first (A4).
  final List<SendQueueEntry> sending;

  /// Pinned count badge on the PIN chip (M-F09 AC2).
  int get pinnedCount => items.where((i) => i.pinned).length;

  /// Items shown in the pinned section under the current query + filter.
  List<RecentItem> get visiblePinned =>
      _matching.where((i) => i.pinned).toList(growable: false);

  /// Items shown in the recent section. Empty under the pinned chip — that
  /// chip promotes the pinned section to the whole list.
  List<RecentItem> get visibleRecent => filter == AssistantFilter.pinned
      ? const []
      : _matching.where((i) => !i.pinned).toList(growable: false);

  /// Whether anything survives the current query + filter (drives the
  /// empty / no-results placeholders).
  bool get hasVisibleItems =>
      visiblePinned.isNotEmpty || visibleRecent.isNotEmpty;

  /// Items passing BOTH the content query and the type filter (the chips
  /// AND-stack with the search, UI design §4).
  Iterable<RecentItem> get _matching {
    final q = activeQuery.toLowerCase();
    return items.where((item) {
      final contentHit = q.isEmpty ||
          (item.payload ?? '').toLowerCase().contains(q) ||
          (item.sourceDevice ?? '').toLowerCase().contains(q);
      if (!contentHit) return false;
      return switch (filter) {
        AssistantFilter.all || AssistantFilter.pinned => true,
        AssistantFilter.text => item.type == ClipItemType.text,
        AssistantFilter.image => item.type == ClipItemType.image,
        AssistantFilter.file =>
          item.type == ClipItemType.fileSmall ||
              item.type == ClipItemType.fileLarge,
      };
    });
  }

  /// Copies the snapshot with selective overrides.
  AssistantState copyWith({
    List<RecentItem>? items,
    String? activeQuery,
    AssistantFilter? filter,
    List<SendQueueEntry>? sending,
  }) =>
      AssistantState(
        items: items ?? this.items,
        activeQuery: activeQuery ?? this.activeQuery,
        filter: filter ?? this.filter,
        sending: sending ?? this.sending,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AssistantState &&
          _listEquals(items, other.items) &&
          activeQuery == other.activeQuery &&
          filter == other.filter &&
          _listEquals(sending, other.sending);

  @override
  int get hashCode => Object.hash(
        Object.hashAll(items),
        activeQuery,
        filter,
        Object.hashAll(sending),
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
