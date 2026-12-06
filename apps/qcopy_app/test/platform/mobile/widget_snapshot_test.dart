import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_app/platform/mobile/widget_snapshot.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

/// Gated tests for the widget snapshot contract (T-1, issue #111).
///
/// Contract source of truth: docs/design/arch-client-widget-2026-12.md §3.2.
/// The composer input is already in final display order (favorites first —
/// getRecentWithFavorites semantics); the composer preserves it, caps it and
/// maps it to the JSON the Kotlin side consumes.

RecentItem _item({
  required String key,
  required ClipItemType type,
  String? payload,
  bool pinned = false,
}) => RecentItem(
  dedupHash: key,
  type: type,
  serverTs: 1000,
  clientTs: 1000,
  payload: payload,
  pinned: pinned,
);

void main() {
  group('WidgetSnapshotComposer — contract shape', () {
    test('composes a text item into the schema-1 envelope', () {
      final snapshot = WidgetSnapshotComposer.compose(
        items: [_item(key: 'a' * 64, type: ClipItemType.text, payload: 'hello')],
        paired: true,
        connection: WidgetConnection.online,
        now: DateTime.fromMillisecondsSinceEpoch(1765000000000),
      );

      expect(snapshot.schema, 1);
      expect(snapshot.paired, isTrue);
      expect(snapshot.connection, WidgetConnection.online);
      expect(snapshot.items, hasLength(1));

      final json = jsonDecode(snapshot.encode()) as Map<String, dynamic>;
      expect(json['schema'], 1);
      expect(json['generatedAt'], 1765000000000);
      expect(json['paired'], true);
      expect(json['connection'], 'online');
      final entry = (json['items'] as List).single as Map<String, dynamic>;
      expect(entry['key'], 'a' * 64);
      expect(entry['kind'], 'text');
      expect(entry['text'], 'hello');
      // Optional fields the contract marks absent stay absent.
      expect(entry.containsKey('name'), isFalse);
      expect(entry.containsKey('truncated'), isFalse);
    });

    test('encodes every connection state verbatim', () {
      String encodedOf(WidgetConnection connection) => jsonDecode(
        WidgetSnapshotComposer.compose(
          items: const [],
          paired: false,
          connection: connection,
        ).encode(),
      )['connection'] as String;

      expect(encodedOf(WidgetConnection.online), 'online');
      expect(encodedOf(WidgetConnection.reconnecting), 'reconnecting');
      expect(encodedOf(WidgetConnection.offline), 'offline');
    });

    test('accepts an empty list (empty-device state)', () {
      final snapshot = WidgetSnapshotComposer.compose(
        items: const [],
        paired: true,
        connection: WidgetConnection.offline,
      );
      expect(snapshot.items, isEmpty);
      expect((jsonDecode(snapshot.encode())['items'] as List), isEmpty);
    });
  });

  group('WidgetSnapshotComposer — text budget (AC-13)', () {
    test('keeps >5000-char text verbatim', () {
      final text = '字' * 6000;
      final entry = WidgetSnapshotComposer.compose(
        items: [_item(key: 'b' * 64, type: ClipItemType.text, payload: text)],
        paired: true,
        connection: WidgetConnection.online,
      ).items.single;

      expect(entry.text, text);
      expect(entry.truncated, isFalse);
    });

    test('keeps text at exactly the 1 MiB byte cap', () {
      final text = 'a' * WidgetSnapshot.kMaxTextBytes;
      final entry = WidgetSnapshotComposer.compose(
        items: [_item(key: 'c' * 64, type: ClipItemType.text, payload: text)],
        paired: true,
        connection: WidgetConnection.online,
      ).items.single;

      expect(entry.text, text);
      expect(entry.truncated, isFalse);
    });

    test('omits text past the 1 MiB cap and flags truncated', () {
      final text = 'a' * (WidgetSnapshot.kMaxTextBytes + 1);
      final json =
          jsonDecode(
            WidgetSnapshotComposer.compose(
              items: [
                _item(key: 'd' * 64, type: ClipItemType.text, payload: text),
              ],
              paired: true,
              connection: WidgetConnection.online,
            ).encode(),
          )['items']
              .first as Map<String, dynamic>;

      expect(json.containsKey('text'), isFalse);
      expect(json['truncated'], true);
    });
  });

  group('WidgetSnapshotComposer — item kinds', () {
    test('maps image clips to the image kind with no name', () {
      final entry = WidgetSnapshotComposer.compose(
        items: [_item(key: 'e' * 64, type: ClipItemType.image)],
        paired: true,
        connection: WidgetConnection.online,
      ).items.single;

      expect(entry.kind, 'image');
      expect(entry.name, isNull);
      expect(entry.text, isNull);
    });

    test('classifies file clips through the shared metadata', () {
      final entries = WidgetSnapshotComposer.compose(
        items: [
          _item(
            key: 'f' * 64,
            type: ClipItemType.fileSmall,
            payload: FileMetadata(
              filename: '报告.pdf',
              mime: 'application/pdf',
              size: 123,
            ).encodePayload(),
          ),
          _item(
            key: '0' * 64,
            type: ClipItemType.fileLarge,
            payload: FileMetadata(
              filename: '备份.zip',
              mime: 'application/octet-stream',
              size: 456,
            ).encodePayload(),
          ),
        ],
        paired: true,
        connection: WidgetConnection.online,
      ).items;

      expect(entries[0].kind, 'document');
      expect(entries[0].name, '报告.pdf');
      expect(entries[1].kind, 'archive');
      expect(entries[1].name, '备份.zip');
    });

    test('falls back to the bare-name path for legacy file rows', () {
      final entry = WidgetSnapshotComposer.compose(
        items: [
          _item(key: '1' * 64, type: ClipItemType.fileSmall, payload: 'notes.txt'),
        ],
        paired: true,
        connection: WidgetConnection.online,
      ).items.single;

      expect(entry.name, 'notes.txt');
      expect(entry.kind, 'document');
    });

    test('renders an image-extension file clip as the image kind', () {
      final entry = WidgetSnapshotComposer.compose(
        items: [
          _item(key: '2' * 64, type: ClipItemType.fileSmall, payload: 'pic.svg'),
        ],
        paired: true,
        connection: WidgetConnection.online,
      ).items.single;

      expect(entry.kind, 'image');
      expect(entry.name, isNull);
    });
  });

  group('WidgetSnapshotComposer — item budget', () {
    test('caps items at 12 preserving display order', () {
      final items = List.generate(
        15,
        (i) => _item(
          key: i.toRadixString(16).padLeft(64, '0'),
          type: ClipItemType.text,
          payload: 'item-$i',
        ),
      );
      final entries = WidgetSnapshotComposer.compose(
        items: items,
        paired: true,
        connection: WidgetConnection.online,
      ).items;

      expect(entries, hasLength(WidgetSnapshot.kMaxItems));
      expect(entries.first.text, 'item-0');
      expect(entries.last.text, 'item-11');
    });
  });
}
