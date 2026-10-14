/// The shared file-clip payload codec (2026-10 file-list redesign): one
/// encoder for every landing path, one tolerant reader for every surface.
///
/// The bug this locks out: the file list decoded a metadata JSON that no
/// writer ever produced, so every row rendered as "file" with no size, the
/// type filters matched nothing, and the download's independent size bound
/// stayed dead code.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/usecases/file_clip_meta.dart';
import 'package:qcopy_sync/qcopy_sync.dart';

RecentItem _item(String? payload,
        {ClipItemType type = ClipItemType.fileLarge, String hash = 'h1'}) =>
    RecentItem(
      dedupHash: hash,
      type: type,
      payload: payload,
      serverTs: 1,
      clientTs: 1,
    );

void main() {
  group('encodeClipPayload', () {
    test('a file clip carries filename, mime, size and storage key', () {
      const body = ClipBody(
        filename: 'report.pdf',
        mime: 'application/pdf',
        size: 524288,
        storageKey: 'abc123',
      );
      final encoded = FileMetadata.encodeClipPayload(ClipType.fileLarge, body);
      final meta = FileMetadata.decodePayload(encoded)!;
      expect(meta.filename, 'report.pdf');
      expect(meta.mime, 'application/pdf');
      expect(meta.size, 524288);
      expect(meta.storageKey, 'abc123');
    });

    test('an inline file falls back to the dedup hash as its storage key', () {
      const body = ClipBody(filename: 'a.png', mime: 'image/png', size: 10);
      final meta = FileMetadata.decodePayload(
        FileMetadata.encodeClipPayload(ClipType.fileSmall, body),
      )!;
      expect(meta.storageKey, isNull);
      expect(meta.kind, FileClipKind.image);
    });

    test('text and image payloads stay plain (the chat renders them raw)', () {
      const body = ClipBody(text: 'hello');
      expect(FileMetadata.encodeClipPayload(ClipType.text, body), 'hello');
      const image = ClipBody(filename: 'shot.jpg');
      expect(
        FileMetadata.encodeClipPayload(ClipType.image, image),
        'shot.jpg',
      );
    });
  });

  group('fromItem', () {
    test('reads back what the encoder wrote', () {
      const body = ClipBody(
        filename: 'vacation.zip',
        mime: 'application/zip',
        size: 1024,
      );
      final item = _item(
        FileMetadata.encodeClipPayload(ClipType.fileLarge, body),
      );
      final meta = FileMetadata.fromItem(item);
      expect(meta.filename, 'vacation.zip');
      expect(meta.sizeLabel, '1.0 KB');
      expect(meta.kind, FileClipKind.archive);
    });

    test('a legacy bare filename still yields the name and the kind', () {
      final meta = FileMetadata.fromItem(_item('notes.txt'));
      expect(meta.filename, 'notes.txt');
      expect(meta.kind, FileClipKind.document);
      // No size was ever carried — the row must show nothing, not a lie.
      expect(meta.sizeLabel, isNull);
    });

    test('a storage-key payload is recognised as the key, not a filename', () {
      final key = 'a' * 64;
      final meta = FileMetadata.fromItem(_item(key));
      expect(meta.storageKey, key);
      expect(meta.kind, FileClipKind.other);
      expect(meta.extensionBadge, isEmpty);
    });

    test('malformed JSON degrades to the generic label, never raw braces', () {
      final meta = FileMetadata.fromItem(_item('{"broken":'));
      expect(meta.filename, 'file');
    });

    test('an empty payload still renders a row', () {
      expect(FileMetadata.fromItem(_item(null)).filename, 'file');
      expect(FileMetadata.fromItem(_item('')).filename, 'file');
    });
  });

  group('classifyFileClip', () {
    test('mime wins when it is specific', () {
      expect(classifyFileClip(filename: 'weird.bin', mime: 'image/png'),
          FileClipKind.image);
    });

    test('a generic mime falls back to the extension', () {
      expect(
        classifyFileClip(
            filename: 'photo.PNG', mime: 'application/octet-stream'),
        FileClipKind.image,
      );
      expect(classifyFileClip(filename: 'a.7z', mime: ''),
          FileClipKind.archive);
    });

    test('an unknown type with no extension is "other"', () {
      expect(classifyFileClip(filename: 'LICENSE', mime: ''),
          FileClipKind.other);
      expect(fileExtensionOf('/tmp/x/License.txt'), 'txt');
    });
  });

  group('clipDisplayLabel', () {
    test('a file clip labels itself by filename, not by its JSON', () {
      const body = ClipBody(filename: 'deck.pptx', mime: 'text/plain', size: 9);
      final item = _item(
        FileMetadata.encodeClipPayload(ClipType.fileSmall, body),
        type: ClipItemType.fileSmall,
      );
      expect(clipDisplayLabel(item), 'deck.pptx');
    });

    test('text clips pass through untouched', () {
      expect(
        clipDisplayLabel(_item('wifi password', type: ClipItemType.text)),
        'wifi password',
      );
    });
  });

  group('formatFileClipSize', () {
    test('scales units and hides unknown sizes', () {
      expect(formatFileClipSize(0), isNull);
      expect(formatFileClipSize(null), isNull);
      expect(formatFileClipSize(512), '512 B');
      expect(formatFileClipSize(2048), '2.0 KB');
      expect(formatFileClipSize(5 * 1024 * 1024), '5.0 MB');
      expect(formatFileClipSize(3 * 1024 * 1024 * 1024), '3.0 GB');
    });
  });
}
