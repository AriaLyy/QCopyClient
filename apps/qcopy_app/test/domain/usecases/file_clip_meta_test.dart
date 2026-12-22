/// The shared file-clip payload codec (2026-10 file-list redesign): one
/// encoder for every landing path, one tolerant reader for every surface.
///
/// The bug this locks out: the file list decoded a metadata JSON that no
/// writer ever produced, so every row rendered as "file" with no size, the
/// type filters matched nothing, and the download's independent size bound
/// stayed dead code.
library;

import 'dart:typed_data';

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

/// [capBubbleText] as defined before 2026-12-20 — it normalised and split the
/// WHOLE payload. Kept here as the oracle: the bounded scan has to be a pure
/// optimisation.
String _wholePayloadCap(String text) {
  final normalized = normalizeBubbleText(text);
  final lines = normalized.split('\n');
  final overLines = lines.length > kClipBubbleMaxLines;
  var capped =
      overLines ? lines.take(kClipBubbleMaxLines).join('\n') : normalized;
  final overChars = capped.length > kClipBubbleMaxChars;
  if (overChars) {
    capped = capped.substring(0, kClipBubbleMaxChars);
  }
  if (overLines || overChars) {
    capped = '$capped…';
  }
  return capped;
}

/// Deterministic pseudo-random texts in an alphabet dense in CR / LF — one
/// text per length, around the char cap, the scan window and far past both.
List<String> _randomCorpus() {
  const alphabet = [
    'a', 'Z', ' ', '\t', '\r', '\n', '\r\n', 'ab', '配置', '7',
  ];
  var state = 20261220;
  int next(int bound) {
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    return state % bound;
  }

  final out = <String>[];
  for (final (start, count) in const [
    (0, 48),
    (1140, 130),
    (2330, 130),
    (5000, 6),
    (9000, 4),
  ]) {
    for (var length = start; length < start + count; length++) {
      final buffer = StringBuffer();
      while (buffer.length < length) {
        buffer.write(alphabet[next(alphabet.length)]);
      }
      out.add(buffer.toString().substring(0, length));
    }
  }
  return out;
}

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
      expect(
          classifyFileClip(filename: 'a.7z', mime: ''), FileClipKind.archive);
    });

    test('an unknown type with no extension is "other"', () {
      expect(
          classifyFileClip(filename: 'LICENSE', mime: ''), FileClipKind.other);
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

  group('capBubbleText / normalizeBubbleText (bubble display form)', () {
    RecentItem text(String payload) => _item(payload, type: ClipItemType.text);

    test('a Windows copy (CRLF tail) does not leave blank lines in a bubble',
        () {
      // 2026-12-19 手机截图: rendered raw, "MusicFever\r\n" drew two empty
      // lines under the text — a one-word bubble nearly twice its height.
      expect(clipBubbleDisplayLabel(text('MusicFever\r\n')), 'MusicFever');
      expect(clipBubbleDisplayLabel(text('使用脚本\r\n\r\n')), '使用脚本');
    });

    test('a lone CR tail and plain whitespace tails are dropped too', () {
      expect(clipBubbleDisplayLabel(text('MusicFever\r')), 'MusicFever');
      expect(clipBubbleDisplayLabel(text('MusicFever  \t ')), 'MusicFever');
    });

    test('line breaks INSIDE the text survive, CRLF as a single break', () {
      expect(
        normalizeBubbleText('a\r\nb\rc\nd'),
        'a\nb\nc\nd',
      );
    });

    test('the stored payload is untouched — only the display copy changes', () {
      final item = text('MusicFever\r\n');
      expect(item.payload, 'MusicFever\r\n');
    });

    test('the line cap counts normalized lines', () {
      final crlfLines = List.generate(25, (_) => 'x').join('\r\n');
      final label = capBubbleText(crlfLines);
      expect(label, endsWith('…'));
      // 20 kept lines + the ellipsis; a raw "\r\n" file would have read as
      // 20 *pairs* and blown past the budget.
      expect('\n'.allMatches(label).length, kClipBubbleMaxLines - 1);
    });

    test('over the char cap the tail is still cut (no trim regression)', () {
      final long = '${'a' * (kClipBubbleMaxChars + 50)}\r\n';
      final label = capBubbleText(long);
      expect(label.length, kClipBubbleMaxChars + 1);
      expect(label, endsWith('…'));
    });

    test('the bounded scan is a pure optimisation of the whole-payload cap',
        () {
      // 2026-12-20: [capBubbleText] stopped normalising / splitting the whole
      // payload. The cap is a prefix, so the result must not change by a
      // byte — checked against the previous definition across every boundary
      // the window can cut (char cap, line cap, CRLF straddling the cut).
      final texts = <String>[
        // Structured shapes around both caps and the scan window.
        for (var i = 1150; i <= 1260; i++) 'a' * i,
        for (var i = 2380; i <= 2500; i++) 'b' * i,
        for (var i = 1150; i <= 1260; i++) 'x\r\n' * (i ~/ 3),
        for (var i = 0; i <= 60; i++) 'x\n' * i,
        for (var i = 0; i <= 60; i++) 'x\r' * i,
        for (var i = 0; i <= 40; i++) 'x\r\n' * i,
        for (var i = 0; i <= 40; i++) '${'y' * 61}\n' * i,
        for (var i = 0; i <= 40; i++) '${'y' * 59}\r\n' * i,
        '${'a' * kClipBubbleMaxChars}\n${'b' * 5000}',
        '${'a' * (kClipBubbleMaxChars - 1)}\r\n${'b' * 5000}',
        '${'a' * 1201}\r${'b' * 5000}',
        '\r\n' * 1221,
        '${'\r\n' * 1220}\r\n${'z' * 3000}',
        '${'line\r\n' * 20}${'tail' * 5000}',
        '${'line\n' * 19}${'q' * 1195}\n${'w' * 5000}',
        '${'line\n' * 19}${'q' * 1196}\n${'w' * 5000}',
        '${'line\n' * 19}${'q' * 1180}\r\n${'w' * 5000}',
        '${'ab' * 1250}\r${'c' * 4000}',
        '${'ab' * 1250}\r\n${'c' * 4000}',
        ' \t' * 2000,
        // Random mixes, every length around the window edge.
        ..._randomCorpus(),
      ];
      for (final text in texts) {
        expect(
          capBubbleText(text),
          _wholePayloadCap(text),
          reason: 'len=${text.length} '
              'head=${text.substring(0, text.length.clamp(0, 40))}',
        );
      }
    });

    test('the cap costs a fraction of the whole-payload split on a 400k clip',
        () {
      // The reported device stall: a 380-500k-char clip in the visible set
      // was fully split into ~10k lines on EVERY rebuild of its bubble. The
      // guard is relative (50× margin), so it does not depend on the
      // machine — and it is red against the previous whole-payload cap.
      final huge = 'mixed-port: 7890\r\nallow-lan: true\r\n# 配置\r\n' * 30000;
      expect(huge.length, greaterThan(400000));
      expect(capBubbleText(huge), _wholePayloadCap(huge));
      const reps = 60;
      final bounded = Stopwatch()..start();
      for (var i = 0; i < reps; i++) {
        capBubbleText(huge);
      }
      bounded.stop();
      final whole = Stopwatch()..start();
      for (var i = 0; i < reps; i++) {
        _wholePayloadCap(huge);
      }
      whole.stop();
      expect(
        bounded.elapsedMicroseconds * 50,
        lessThan(whole.elapsedMicroseconds),
        reason: 'the scan window, not the payload, must bound the work '
            '(bounded ${bounded.elapsed}, whole ${whole.elapsed})',
      );
    });
  });

  group('clipSearchHaystack (the cached search text of a clip)', () {
    setUp(() => debugSearchHaystackBuilds = 0);

    test('is the lowercased display label — payload for text, filename for files',
        () {
      expect(
        clipSearchHaystack(_item('Wifi PASS', type: ClipItemType.text)),
        'wifi pass',
      );
      final file = _item(
        FileMetadata.encodeClipPayload(
          ClipType.fileSmall,
          const ClipBody(filename: 'Deck.PPTX', mime: 'text/plain', size: 9),
        ),
        type: ClipItemType.fileSmall,
      );
      expect(clipSearchHaystack(file), 'deck.pptx');
      expect(clipSearchHaystack(_item(null, type: ClipItemType.text)), '');
    });

    test('is built once per item instance, whichever surface asks', () {
      final text = _item('Config FN', type: ClipItemType.text);
      final file = _item(
        FileMetadata.encodeClipPayload(
          ClipType.fileSmall,
          const ClipBody(filename: 'Deck.PPTX', mime: 'text/plain', size: 9),
        ),
        type: ClipItemType.fileSmall,
      );

      final firstText = clipSearchHaystack(text);
      clipSearchHaystack(file);
      expect(debugSearchHaystackBuilds, 2);

      // The chat transcript, the history popup and the file window all ask.
      clipSearchHaystack(text);
      clipSearchHaystack(file);
      clipSearchHaystack(text);
      expect(debugSearchHaystackBuilds, 2,
          reason: 'a later query reuses the item\'s search text');
      expect(identical(clipSearchHaystack(text), firstText), isTrue);
    });

    test('a record that lands again as a new instance gets a fresh one', () {
      final original = _item('Alpha', type: ClipItemType.text);
      clipSearchHaystack(original);

      final again = original.copyWith(payload: 'Beta');

      expect(clipSearchHaystack(again), 'beta',
          reason: 'stale text must never answer for new content');
      expect(debugSearchHaystackBuilds, 2);
    });
  });

  group('stablePreviewBytes', () {
    test('hands an already typed buffer through — no copy', () {
      final bytes = Uint8List.fromList([1, 2, 3]);

      expect(identical(stablePreviewBytes(bytes), bytes), isTrue);
    });

    test('copies an untyped buffer once per buffer, not per call', () {
      final source = <int>[4, 5, 6];

      final first = stablePreviewBytes(source);
      final second = stablePreviewBytes(source);

      expect(first, [4, 5, 6]);
      expect(identical(first, second), isTrue,
          reason: 'the same buffer must always yield the same bytes');
      final other = <int>[4, 5, 6];
      expect(identical(stablePreviewBytes(other), first), isFalse,
          reason: 'a different buffer is different bytes');
    });

    test('null and empty stay null (the caller\'s placeholder path)', () {
      expect(stablePreviewBytes(null), isNull);
      expect(stablePreviewBytes(const <int>[]), isNull);
      expect(stablePreviewBytes(Uint8List(0)), isNull);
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
        sniffImageFormat(
            const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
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

    test(
        'clipExportFilename handles file clipboard-image and bare ClipItemType.image',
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
