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
    });

    test('over-long names keep their tail (and their extension)', () {
      final long = '${'x' * 300}.pdf';
      final sanitized = OpenClip.sanitizeFilename(long);
      expect(sanitized.length, 120);
      expect(sanitized, endsWith('.pdf'));
    });
  });
}
