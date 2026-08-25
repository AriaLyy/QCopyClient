// T-35 (AC-T35-3): sandbox download cache store — the on-disk half of the
// lazy-download pipeline. Contract: pathFor/has/record/clearCorrupted over a
// fixed app-sandbox directory (A13), `.part` staging for interrupted
// transfers, promote-on-record only after sha256 verification.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qcopy_mobile/data/platform/download_cache_store.dart';

void main() {
  late Directory baseDir;
  late DownloadCacheStore store;

  setUp(() async {
    baseDir = await Directory.systemTemp.createTemp('qcopy_dl_cache_test');
    store = DownloadCacheStore(
      resolveBaseDir: () async => baseDir,
    );
  });

  tearDown(() async {
    if (await baseDir.exists()) {
      await baseDir.delete(recursive: true);
    }
  });

  File partFile(String key) =>
      File('${baseDir.path}/qcopy_downloads/$key.part');

  File finalFile(String key) => File('${baseDir.path}/qcopy_downloads/$key');

  group('AC-T35-3 DownloadCacheStore paths', () {
    test('pathFor nests the key under the fixed cache directory', () async {
      final path = await store.pathFor('abc123');

      expect(path, '${baseDir.path}/qcopy_downloads/abc123');
    });

    test('pathFor creates the directory on first use', () async {
      await store.pathFor('abc123');

      expect(Directory('${baseDir.path}/qcopy_downloads').existsSync(),
          isTrue);
    });
  });

  group('AC-T35-3 DownloadCacheStore has/record', () {
    test('has is false when nothing was recorded', () async {
      expect(await store.has('abc123'), isFalse);
    });

    test('has is false while only a .part staging file exists', () async {
      await store.pathFor('abc123');
      await partFile('abc123').writeAsBytes([1, 2, 3]);

      expect(await store.has('abc123'), isFalse);
    });

    test('record promotes the .part file to the final cache path',
        () async {
      await store.pathFor('abc123');
      await partFile('abc123').writeAsBytes([1, 2, 3]);

      await store.record('abc123');

      expect(await store.has('abc123'), isTrue);
      expect(await finalFile('abc123').readAsBytes(), [1, 2, 3]);
      expect(await partFile('abc123').exists(), isFalse);
    });

    test('record on a missing .part file throws StateError', () async {
      await store.pathFor('abc123');

      expect(
        () => store.record('abc123'),
        throwsStateError,
      );
    });
  });

  group('AC-T35-3 DownloadCacheStore clearCorrupted', () {
    test('removes both the final file and the .part staging file', () async {
      await store.pathFor('abc123');
      await partFile('abc123').writeAsBytes([1, 2, 3]);
      await store.record('abc123');
      await partFile('abc123').writeAsBytes([4]);

      await store.clearCorrupted('abc123');

      expect(await finalFile('abc123').exists(), isFalse);
      expect(await partFile('abc123').exists(), isFalse);
      expect(await store.has('abc123'), isFalse);
    });

    test('is a no-op for an unknown key', () async {
      await store.clearCorrupted('never-seen');

      expect(await store.has('never-seen'), isFalse);
    });
  });
}
