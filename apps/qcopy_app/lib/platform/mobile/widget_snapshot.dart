/// The Android home-screen widget snapshot contract (widget iteration T-1).
///
/// Design source of truth: docs/design/arch-client-widget-2026-12.md §3.2.
/// The snapshot is the ONLY coupling surface between the Dart world (this
/// app's engine, alive) and the Kotlin world (AppWidget providers, woken by
/// the system or the launcher with no engine): Dart composes and encodes it,
/// Kotlin parses and renders it. Both sides must agree on the JSON shape
/// below — the `schema` field lets the reader discard shapes it does not
/// know instead of guessing.
///
/// Pure Dart on purpose (no flutter imports): the composer is exercised by
/// plain tests and knows nothing about channels, prefs or widgets. Display
/// truncation is NOT done here — the snapshot carries the full text (within
/// the byte budget) and TextView ellipsize handles the visual cut, because a
/// widget tap must copy the COMPLETE original text (PRD AC-13).
///
/// Item ordering is NOT decided here either: [WidgetSnapshotComposer.compose]
/// receives items already in final display order (favorites first — the
/// getRecentWithFavorites semantics shared with the in-app list) and
/// preserves that order verbatim.
library;

import 'dart:convert';

import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Connection state carried alongside the items — the widget header status
/// dot renders this as the LAST KNOWN state (arch §3.3: the snapshot is the
/// truth; a dead app leaves the dot frozen at its last value by design).
enum WidgetConnection { online, reconnecting, offline }

/// One landed clip as the widget renders and copies it.
class WidgetSnapshotItem {
  /// Content key (dedup hash) — the widget's copy action looks the entry up
  /// by it when the tap arrives.
  final String key;

  /// Presentation kind: `text` | `image` | `document` | `archive` | `other`.
  /// Mirrors FileClipKind for file clips (mime first, extension fallback —
  /// the same taxonomy every in-app row uses).
  final String kind;

  /// Full original text (text kind only). Null past the byte budget —
  /// [WidgetSnapshot.kMaxTextBytes] — in which case [truncated] is true and
  /// the widget falls back to opening the app on tap.
  final String? text;

  /// File name (document/archive/other kinds only).
  final String? name;

  /// True when [text] was dropped for exceeding the byte budget.
  final bool truncated;

  const WidgetSnapshotItem({
    required this.key,
    required this.kind,
    this.text,
    this.name,
    this.truncated = false,
  });

  /// Contract JSON. Optional fields stay ABSENT (not null) when empty — the
  /// Kotlin reader treats absence and null identically, and absence keeps
  /// the payload smaller.
  Map<String, dynamic> toJson() => {
    'key': key,
    'kind': kind,
    if (text != null) 'text': text,
    if (name != null) 'name': name,
    if (truncated) 'truncated': true,
  };
}

/// The schema-1 snapshot envelope.
class WidgetSnapshot {
  /// Bump when the shape changes; readers discard unknown schemas wholesale
  /// (render the empty state) instead of guessing.
  static const int kSchemaVersion = 1;

  /// Both widgets together never show more than 6 (list) + 1 + 4 (hybrid)
  /// rows; 12 leaves slack for favorites-first reordering between surfaces.
  static const int kMaxItems = 12;

  /// Soft per-item budget for riding the full original text in the snapshot.
  /// A clipboard text past this is pathological; the item still RENDERS (the
  /// widget shows the TextView-truncated preview) but a tap falls back to
  /// opening the app instead of copying (PRD §8-1).
  static const int kMaxTextBytes = 1024 * 1024;

  /// When the snapshot was composed (unix ms; diagnostics only).
  final int generatedAt;

  /// Whether any hub is paired — drives the widget's unpaired state.
  final bool paired;

  /// Last known connection state for the header dot.
  final WidgetConnection connection;

  /// Items in final display order (already favorites-first upstream).
  final List<WidgetSnapshotItem> items;

  const WidgetSnapshot({
    required this.generatedAt,
    required this.paired,
    required this.connection,
    required this.items,
  });

  /// The contract version this snapshot speaks.
  int get schema => kSchemaVersion;

  /// Encodes to the JSON string stored under the widget snapshot key.
  String encode() => jsonEncode(<String, dynamic>{
    'schema': kSchemaVersion,
    'generatedAt': generatedAt,
    'paired': paired,
    'connection': connection.name,
    'items': [for (final item in items) item.toJson()],
  });
}

/// Composes [WidgetSnapshot]s from landed clips.
abstract final class WidgetSnapshotComposer {
  /// Composes a snapshot from [items] already in final display order.
  ///
  /// The order is preserved verbatim (the favorites-first decision belongs
  /// to the query/caller, not here); composition only maps, budgets and
  /// caps. [now] is injectable so tests pin `generatedAt`.
  static WidgetSnapshot compose({
    required List<RecentItem> items,
    required bool paired,
    required WidgetConnection connection,
    DateTime? now,
  }) {
    final capped = items.length > WidgetSnapshot.kMaxItems
        ? items.sublist(0, WidgetSnapshot.kMaxItems)
        : items;
    return WidgetSnapshot(
      generatedAt:
          (now ?? DateTime.now()).millisecondsSinceEpoch,
      paired: paired,
      connection: connection,
      items: [for (final item in capped) _mapItem(item)],
    );
  }

  static WidgetSnapshotItem _mapItem(RecentItem item) {
    switch (item.type) {
      case ClipItemType.text:
        return _textItem(item);
      case ClipItemType.image:
        return WidgetSnapshotItem(key: item.dedupHash, kind: 'image');
      case ClipItemType.fileSmall:
      case ClipItemType.fileLarge:
        return _fileItem(item);
    }
  }

  static WidgetSnapshotItem _textItem(RecentItem item) {
    final text = item.payload ?? '';
    // The budget counts UTF-8 bytes — what the JSON encoding will actually
    // carry. Over budget: drop the text entirely (the tap side falls back
    // to opening the app) rather than shipping a truncated copy that would
    // silently violate AC-13.
    final over = utf8.encode(text).length > WidgetSnapshot.kMaxTextBytes;
    return WidgetSnapshotItem(
      key: item.dedupHash,
      kind: 'text',
      text: over ? null : text,
      truncated: over,
    );
  }

  static WidgetSnapshotItem _fileItem(RecentItem item) {
    // Same metadata path every in-app row uses (mime first, extension
    // fallback) so the widget badge can never disagree with the list.
    final meta = FileMetadata.fromItem(item);
    final kind = switch (meta.kind) {
      FileClipKind.document => 'document',
      FileClipKind.image => 'image',
      FileClipKind.archive => 'archive',
      FileClipKind.other => 'other',
    };
    // Image-kind file clips present as plain images (label "图片", no name —
    // UI design §5); every other kind carries its filename.
    return WidgetSnapshotItem(
      key: item.dedupHash,
      kind: kind,
      name: kind == 'image' ? null : meta.filename,
    );
  }
}
