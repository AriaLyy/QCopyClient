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

  group('sniffImageFormat', () {
    test('recognises common image magic headers', () {
      // PNG
      expect(
        sniffImageFormat(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        (ext: 'png', mime: 'image/png'),
      );
      // JPEG
      expect(
        sniffImageFormat(const [0xFF, 0xD8, 0xFF, 0xE0]),
        (ext: 'jpg', mime: 'image/jpeg'),
      );
      // GIF89a & GIF87a
      expect(
        sniffImageFormat('GIF89a\x01\x00'.codeUnits),
        (ext: 'gif', mime: 'image/gif'),
      );
      expect(
        sniffImageFormat('GIF87a\x01\x00'.codeUnits),
        (ext: 'gif', mime: 'image/gif'),
      );
      // WebP
      expect(
        sniffImageFormat('RIFF\x24\x00\x00\x00WEBP'.codeUnits),
        (ext: 'webp', mime: 'image/webp'),
      );
      // BMP
      expect(
        sniffImageFormat(const [0x42, 0x4D, 0x36, 0x00]),
        (ext: 'bmp', mime: 'image/bmp'),
      );
      // TIFF LE & BE
      expect(
        sniffImageFormat(const [0x49, 0x49, 0x2A, 0x00]),
        (ext: 'tiff', mime: 'image/tiff'),
      );
      expect(
        sniffImageFormat(const [0x4D, 0x4D, 0x00, 0x2A]),
        (ext: 'tiff', mime: 'image/tiff'),
      );
      // ICO
      expect(
        sniffImageFormat(const [0x00, 0x00, 0x01, 0x00]),
        (ext: 'ico', mime: 'image/x-icon'),
      );
      // HEIC / AVIF (ISO BMFF ftyp box)
      expect(
        sniffImageFormat([0, 0, 0, 0x18, ...'ftypheic'.codeUnits]),
        (ext: 'heic', mime: 'image/heic'),
      );
      expect(
        sniffImageFormat([0, 0, 0, 0x18, ...'ftypmif1'.codeUnits]),
        (ext: 'heic', mime: 'image/heic'),
      );
      expect(
        sniffImageFormat([0, 0, 0, 0x18, ...'ftypavif'.codeUnits]),
        (ext: 'avif', mime: 'image/avif'),
      );
      // Unknown / empty
      expect(sniffImageFormat(const []), isNull);
      expect(sniffImageFormat(const [0x25, 0x50, 0x44, 0x46]), isNull);
    });
  });

  group('extensionForMime', () {
    test('maps image and common document MIMEs to canonical extensions', () {
      expect(extensionForMime('image/png'), 'png');
      expect(extensionForMime('image/jpeg'), 'jpg');
      expect(extensionForMime('image/jpg'), 'jpg');
      expect(extensionForMime('image/webp'), 'webp');
      expect(extensionForMime('image/gif'), 'gif');
      expect(extensionForMime('image/heic'), 'heic');
      expect(extensionForMime('image/heif'), 'heic');
      expect(extensionForMime('image/bmp'), 'bmp');
      expect(extensionForMime('image/avif'), 'avif');
      expect(extensionForMime('image/PNG; charset=utf-8'), 'png');
      expect(extensionForMime('application/pdf'), 'pdf');
      expect(extensionForMime('application/octet-stream'), isNull);
      expect(extensionForMime(''), isNull);
    });
  });

  group('ensureFilenameExtension & clipExportFilename', () {
    const pngHeader = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    const jpegHeader = [0xFF, 0xD8, 0xFF, 0xE0];
    final webpHeader = 'RIFF\x24\x00\x00\x00WEBP'.codeUnits;

    test('appends extension to extensionless clipboard-image / shared-image',
        () {
      expect(
        ensureFilenameExtension('clipboard-image',
            mime: 'image/png', isImage: true),
        'clipboard-image.png',
      );
      // Magic bytes take precedence over a wrong MIME (e.g. JPEG tagged as PNG).
      expect(
        ensureFilenameExtension(
          'shared-image',
          mime: 'image/png',
          headerBytes: jpegHeader,
          isImage: true,
        ),
        'shared-image.jpg',
      );
      expect(
        ensureFilenameExtension(
          '1000012345',
          headerBytes: webpHeader,
          isImage: true,
        ),
        '1000012345.webp',
      );
    });

    test('does not mistake date dots in an image name for an image extension',
        () {
      expect(
        ensureFilenameExtension(
          'Screenshot_2026.12.08',
          mime: 'image/png',
          headerBytes: pngHeader,
          isImage: true,
        ),
        'Screenshot_2026.12.08.png',
      );
    });

    test('preserves valid extensions untouched', () {
      expect(
        ensureFilenameExtension('photo.JPG',
            mime: 'image/jpeg', headerBytes: jpegHeader, isImage: true),
        'photo.JPG',
      );
      expect(
        ensureFilenameExtension('report.zip', mime: 'application/zip'),
        'report.zip',
      );
      expect(
        ensureFilenameExtension('LICENSE', mime: ''),
        'LICENSE',
      );
    });

    test('clipExportFilename handles file clipboard-image and bare ClipItemType.image',
        () {
      final clipImg = _item(
        const FileMetadata(
          filename: 'clipboard-image',
          mime: 'image/png',
          size: 4096,
          storageKey: 'sk1',
        ).encodePayload(),
        type: ClipItemType.fileLarge,
      );
      expect(clipExportFilename(clipImg), 'clipboard-image.png');
      expect(
        clipExportFilename(clipImg, headerBytes: jpegHeader),
        'clipboard-image.jpg',
      );

      final bareImage = _item('a' * 64, type: ClipItemType.image, hash: 'himg');
      expect(
        clipExportFilename(bareImage, headerBytes: pngHeader),
        '${'a' * 64}.png',
      );
      expect(clipExportFilename(bareImage), '${'a' * 64}.png');

      final emptyImage = _item('', type: ClipItemType.image, hash: 'himg2');
      expect(clipExportFilename(emptyImage), 'himg2.png');

      final normalFile = _item(
        const FileMetadata(
          filename: 'report.pdf',
          mime: 'application/pdf',
          size: 100,
        ).encodePayload(),
        type: ClipItemType.fileLarge,
      );
      expect(clipExportFilename(normalFile), 'report.pdf');
    });
  });
}
