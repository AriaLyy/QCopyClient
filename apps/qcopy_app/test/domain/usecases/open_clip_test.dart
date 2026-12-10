// OpenClip — materialise-under-the-real-name, then hand to the system.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_app/domain/seams/file_opener.dart';
import 'package:qcopy_app/domain/usecases/open_clip.dart';

class _RecordingOpener implements FileOpener {
  final List<String> paths = [];
  bool ok = true;

  @override
  Future<bool> open(String path) async {
    paths.add(path);
    return ok;
  }
}

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('qcopy_open_test');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  OpenClip clipOver(_RecordingOpener opener) =>
      OpenClip(opener: opener, resolveBaseDir: () async => temp);

  test('inline bytes are written under the original filename and opened',
      () async {
    final opener = _RecordingOpener();

    final ok = await clipOver(opener).openBytes([1, 2, 3], filename: 'photo.png');

    expect(ok, isTrue);
    final path = opener.paths.single;
    expect(path, contains(OpenClip.dirName));
    expect(path, endsWith('photo.png')); // the OS resolves the viewer by ext
    expect(await File(path).readAsBytes(), [1, 2, 3]);
  });

  test('a downloaded blob is copied under its real name before opening',
      () async {
    final blob = File('${temp.path}/by-storage-key');
    await blob.writeAsBytes([9, 9, 9]);
    final opener = _RecordingOpener();

    final ok = await clipOver(opener)
        .openLocalFile(blob.path, filename: 'report.pdf');

    expect(ok, isTrue);
    final opened = File(opener.paths.single);
    expect(opened.path, endsWith('report.pdf'));
    expect(await opened.readAsBytes(), [9, 9, 9]);
    // The content-addressed cache entry stays untouched.
    expect(await blob.exists(), isTrue);
  });

  test('a missing source never reaches the platform', () async {
    final opener = _RecordingOpener();

    final ok = await clipOver(opener)
        .openLocalFile('${temp.path}/nope', filename: 'ghost.zip');

    expect(ok, isFalse);
    expect(opener.paths, isEmpty);
  });

  group('materialise (the named copy a near-field share hands over)', () {
    test('copies the cache blob under the real name and launches nothing',
        () async {
      final blob = File('${temp.path}/by-storage-key');
      await blob.writeAsBytes([1, 2]);
      final opener = _RecordingOpener();

      final path =
          await clipOver(opener).materialise(blob.path, filename: 'deck.pptx');

      // Quick Share / AirDrop type and name the file by that extension.
      expect(path, endsWith('deck.pptx'));
      expect(await File(path!).readAsBytes(), [1, 2]);
      expect(opener.paths, isEmpty); // materialising is not launching
    });

    test('a vanished source yields null', () async {
      final opener = _RecordingOpener();

      expect(
        await clipOver(
            opener).materialise('${temp.path}/nope', filename: 'g.zip'),
        isNull,
      );
      expect(opener.paths, isEmpty);
    });

    test('folder keeps two same-named clips from overwriting each other',
        () async {
      final a = File('${temp.path}/blob-a')..createSync();
      await a.writeAsBytes([1, 1]);
      final b = File('${temp.path}/blob-b');
      await b.writeAsBytes([2, 2]);
      final clip = clipOver(_RecordingOpener());

      final pathA =
          await clip.materialise(a.path, filename: 'report.zip', folder: 'h1');
      final pathB =
          await clip.materialise(b.path, filename: 'report.zip', folder: 'h2');

      expect(pathA, isNot(pathB));
      expect(File(pathA!).readAsBytesSync(), [1, 1]);
      expect(File(pathB!).readAsBytesSync(), [2, 2]);
      // Only the basename reaches the receiver, so the name stays clean.
      expect(pathA, endsWith('report.zip'));
    });

    test(
        'extensionless image blob gets the real extension from magic bytes '
        '(WeChat / Quick Share refuse extension-less images)', () async {
      final pngBlob = File('${temp.path}/blob-png');
      await pngBlob.writeAsBytes(
          const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00]);
      final jpgBlob = File('${temp.path}/blob-jpg');
      await jpgBlob.writeAsBytes(const [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
      final clip = clipOver(_RecordingOpener());

      final pngPath = await clip.materialise(
        pngBlob.path,
        filename: 'clipboard-image',
        folder: 'h-png',
      );
      final jpgPath = await clip.materialise(
        jpgBlob.path,
        filename: 'shared-image',
        folder: 'h-jpg',
      );

      expect(pngPath, endsWith('clipboard-image.png'));
      expect(jpgPath, endsWith('shared-image.jpg'));
    });

    test('materialiseBytes appends sniffed image extension when missing',
        () async {
      final clip = clipOver(_RecordingOpener());
      final webpBytes = 'RIFF\x24\x00\x00\x00WEBP\x00\x00'.codeUnits;

      final path = await clip.materialiseBytes(
        webpBytes,
        filename: 'clipboard-image',
        folder: 'h-webp',
      );

      expect(path, endsWith('clipboard-image.webp'));
      expect(await File(path).readAsBytes(), webpBytes);
    });
  });

  test('a refused launch is reported as a failure', () async {
    final opener = _RecordingOpener()..ok = false;

    final ok = await clipOver(opener).openBytes([1], filename: 'x.bin');

    expect(ok, isFalse);
  });

  test('the flow logs what it handed to the system (pipeline visibility)',
      () async {
    final messages = <String>[];
    final opener = _RecordingOpener();
    final clip = OpenClip(
      opener: opener,
      resolveBaseDir: () async => temp,
      onLog: messages.add,
    );

    await clip.openBytes([1, 2, 3], filename: 'shot.png');
    await clip.openLocalFile('${temp.path}/ghost', filename: 'gone.zip');

    expect(messages.first, contains('opened shot.png (3 B)'));
    expect(messages.last, contains('source not on disk'));
  });

  test('empty bytes open nothing', () async {
    final opener = _RecordingOpener();

    expect(await clipOver(opener).openBytes(const [], filename: 'x.png'), isFalse);
    expect(opener.paths, isEmpty);
  });

  group('filename sanitisation', () {
    test('paths are stripped, the extension survives, junk names fall back',
        () {
      expect(OpenClip.sanitizeFilename(r'C:\evil\..\report.pdf'), 'report.pdf');
      expect(OpenClip.sanitizeFilename('../../etc/passwd'), 'passwd');
      expect(OpenClip.sanitizeFilename('a:b*c?.txt'), 'a_b_c_.txt');
      expect(OpenClip.sanitizeFilename('   '), 'file');
      expect(OpenClip.sanitizeFilename(''), 'file');
      // A bare "." / ".." would resolve to a DIRECTORY and the copy would
      // throw; the payload name comes from the hub, so it is not trusted.
      expect(OpenClip.sanitizeFilename('.'), 'file');
      expect(OpenClip.sanitizeFilename('..'), 'file');
      expect(OpenClip.sanitizeFilename('a\u0000b.txt'), 'a_b.txt');
    });

    test('over-long names keep their tail (and their extension)', () {
      final long = '${'x' * 300}.pdf';
      final sanitized = OpenClip.sanitizeFilename(long);
      expect(sanitized.length, 120);
      expect(sanitized, endsWith('.pdf'));
    });
  });
}
